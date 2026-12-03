---
layout: default
title: "Build this VirtualBox fork"
description: "How to build and run this unofficial VirtualBox fork, and what does not work without the kernel drivers"
---

# Build and run it yourself

Everything here can be built from this repository and run on your own machine. It is an unofficial build: it is not signed
by Oracle, and the way it was run for the measurements leaves out the VirtualBox kernel drivers. Read the limits below before
you move VMs you care about to it.

## Build

The tree builds with VirtualBox's own build system, kBuild (`kmk`). The official instructions apply:
[Building VirtualBox from the source code](https://www.virtualbox.org/wiki/Build_instructions). In short:

1. Run `configure.py` to check the tools and create the environment, then build with `kmk` (or `kmk -C <subdirectory>` for
   one part).
2. Put machine-specific settings in `LocalConfig.kmk`; do not commit it.
3. The Qt GUI is built only with `VBOX_WITH_QTGUI` (without it the GUI front end is reported as "Invalid frontend name").
4. `KBUILD_TYPE=release` or `debug` selects the build type; the numbers on this site come from a release build.

The Windows build used Visual Studio, the Linux build GCC 15 under WSL2 and GCC 16 on a Fedora 45 host ([below](#building-on-a-linux-host)). The branches on the
[list of changes](changes.html) each build on their own only if they do not depend on another one (the table says which are
stacked); the safest source is the integration branch, which has them all.

## Running without the kernel drivers

The measurements on this site were taken with the build running **driverless**, which is what you get with
`VBOX_WITH_DRIVERLESS_FORCED := 1` and `VBOX_WITHOUT_HARDENING := 1` in `LocalConfig.kmk`. It is also what a build you make
yourself does on a PC that has the official VirtualBox installed: the official kernel driver (`VBoxSup.sys`) is for one
exact build and refuses to work with a different one (it reports a driver version mismatch). Installing your own driver
means signing it, which on Windows means test signing and turning off Secure Boot; this fork does not do that.

### What does not work in a driverless build

| Feature | Why |
|---|---|
| **Bridged networking** | needs the host network filter driver and the internal network switch in the kernel driver |
| Host-only networking | same |
| Internal networks and NAT Networks | same (the switch lives in the driver) |
| **USB passthrough** | needs the USB driver |
| Anything that relies on hardware virtualization directly | the VM runs on the operating system's hypervisor instead (Hyper-V on Windows, KVM on Linux) |

**Plain NAT works**, including port forwarding, and so does everything that does not touch the host network or USB: disks,
audio, shared folders, clipboard, the graphics controllers and the new virtio-gpu device. If a VM was set up with a bridged
adapter, switch it to NAT first or it will not start; the log says "Cannot attach ... in driverless mode".

### What differs in the numbers

Without the driver, a halted virtual CPU waits in user space at the operating system's timer resolution instead of in the
kernel, and nothing raises the system timer to 1 ms. So the halt, wake-up and timer results on the [speed page](speed.html)
(halt polling, high resolution waits, timer lateness) can differ on an official build with the driver, while per-exit costs
and fixes in the emulator carry over. Where the stock 7.2.20 release was measured too, the speed page says so.

## Building on a Linux host

A release build with the Qt GUI was made and run on Fedora 45 (GCC 16, Python 3.15), driverless, so VMs run on KVM. Besides
the packages the build instructions name, the iPXE ROM step needs the Perl module `FindBin` (`perl-FindBin` on Fedora).
These settings in `LocalConfig.kmk` were needed on that system:

| Setting | Why |
|---|---|
| `VBOX_WITH_DRIVERLESS_FORCED := 1`, `VBOX_WITHOUT_HARDENING := 1` | run on KVM without the kernel modules |
| `VBOX_WITHOUT_LINUX_TEST_BUILDS := 1` | the kernel module test build needs headers for the running kernel |
| `VBOX_SVN_REV := <number>` | a git checkout does not give the build a revision; take the latest `svn:sync-xref-src-repo-rev` in the history |
| `VBOX_WITH_WARNINGS_AS_ERRORS :=` | GCC 16 warns about code that older compilers accept |
| `PATH_SDK_QT6_INC := /usr/include/qt6` | `configure.py` writes the `QtCore` subdirectory here |
| `VBOX_WITH_WEBSERVICES :=` | the generated web service code does not compile with Fedora's gSOAP |
| `<target>_LDFLAGS.linux += -Wl,-z,notext` for `VMMR0`, `VBoxDTraceR0`, `tstLdrObjR0`, `tstRTR0Timer`, `tstRTR0ThreadPreemption` | the linker refuses the ring-0 modules otherwise; they are not loaded when driverless |

Fedora's `kBuild` package also works, through a directory that has the layout `configure.py` expects (its `bin/linux.amd64`
pointing at `/usr/bin/kmk*` and the rest at `/usr/share/kBuild`), passed with `--with-kbuild-path`.

What works driverless on a Linux host is the same list as above: no bridged, host-only or internal networking and no USB
passthrough, plain NAT works. Saving, restoring and resetting VMs need the two KVM fixes on the
[list of changes](changes.html#correctness-fixes).

**Windows guests** need a third fix, `nem-linux-timer-wakeup`. Their clock interrupt comes from the emulated RTC, and the
thread that runs VirtualBox's timers was only woken from KVM by chance: a Windows 10 guest's clock ran at about 6 % of real
time, Setup stopped at "Copying Windows files (0%)" and a reset ended in a crawling BIOS. With the fix the guest keeps real
time (62.75 s in 62.88 s), boots to the desktop in about 20 s and survives saving, restoring and resets with all CPUs busy.
Linux guests did not need it (their clock interrupt is the APIC timer inside KVM) and are unchanged.

**Windows on an NVMe disk** needs a fourth, `nem-linux-lowprio-rr`. KVM sent every interrupt of the NVMe pin to the same CPU
(it picks the target of a lowest priority interrupt by hashing the vector), where Windows' NVMe driver still had its deferred
work to do: the pin stayed asserted, that CPU took about 180,000 interrupts a second and the boot stopped at the logo. The
APIC now picks the CPU in turn; Windows boots from NVMe in 16 to 31 s and reads and writes 256 MB in about 0.8 s.
After a VM reset or a reboot from within Windows the storm came back, because the APIC kept the interrupt routes of the
previous boot and so never learned the CPUs' logical IDs again: `nem-linux-reset-apic-routes` clears the routes on reset,
and Windows now comes back from resets and reboots in about 15 s.

**A reset after a restore** needed `717-pgm-rom-write-offset`: after a saved state was restored, the next VM reset stopped
the BIOS with the network boot ROM banner on the screen. A write to the RAM copy of a shadowed ROM added the offset into
the page twice, so the iPXE ROM overwrote itself during start-up. The bug is in code that every host uses; it was seen on
KVM. Windows and Fedora now come back from repeated restores and resets.

**Guests could write to their ROMs** until `nem-linux-rom-readonly`: the KVM backend mapped ROMs as ordinary writable
memory, so root in a guest could overwrite the video BIOS or ACPI table ROMs, and the change survived VM resets. ROMs are
now mapped read-only, and writes go to the ROM write handler, which ignores them or puts them in the RAM copy of a shadowed
ROM.

**Network boot** needed `nem-linux-halted-extint`: every BIOS VM booting from the network stopped at iPXE's "Press
Ctrl-B" prompt, also with unmodified VirtualBox. A timer interrupt delivered through VirtualBox's emulation was handed to
KVM in a way that does not wake a halted CPU, so no further interrupts came. A VM now gets its address by DHCP, loads a
boot program over TFTP and runs it.

**Memory ballooning** is not available when VirtualBox runs on KVM. Without `863-pgm-nem-no-balloon` the request was
accepted anyway, and deflating the balloon ended in a guru meditation; it is now refused and the guest keeps its memory.

**Linux Guest Additions** were tried with a Fedora 45 guest and Fedora's own `virtualbox-guest-additions` 7.2.22: version
and IP address reach the host, shared folders work in both directions (200 MB written in about 2 s and read in 1.6 s),
the clock agrees with the host after a restore, and the ACPI power button shuts the guest down. `VBoxManage guestcontrol`
needs a change in the guest: Fedora's SELinux policy stops `VBoxService` from starting programs; with SELinux permissive
it works. Not tried: clipboard, drag and drop and display resizing (they need a desktop session), Windows Guest
Additions.

**`VBoxManage debugvm <vm> info clocks`** could hang a running VM, or took seconds: it read each virtual CPU's clock
from one thread, which waited for a CPU halted inside KVM to wake up. With `nem-linux-tsc-query-nowait` it takes as long
as any other `debugvm info` command.

**Resuming a saved VM after updating** needed `nem-linux-ssm-load-done`. Builds from `nem-linux-tsc-deadline` on, before
this fix, could not resume a state saved by an earlier build: only the first virtual CPU was started again and the guest
froze (Linux and Windows). Update before resuming such a VM. With the fix, states saved before, by those builds and by the
current one all resume. A guest resumed from an older state keeps its old devices and CPU features until it is restarted.

Still open on a Linux host:

* **A failed network boot** (no boot server or file) leaves a BIOS VM spinning instead of trying the next boot device:
  the iPXE boot ROM returns without preserving a register the BIOS relies on. Fixing it needs a rebuilt BIOS image.
  Power the VM off and boot from another device.
* **Moving a saved VM off KVM:** a state saved on a KVM host holds KVM-only data. The branch `nem-kvm-state-load-elsewhere`
  skips it on other x86 hosts. A guest using the TSC-deadline timer (the default here for Linux guests) cannot continue
  there, so its state is refused with a message; set `VBoxInternal/NEM/TscDeadline` to 0 on the Linux host before saving,
  or shut the VM down before moving it. Tried once in each direction of that setting, with a Linux test guest moved to a
  Windows host. Not tried: other guests, and a host running VirtualBox's own kernel driver.
* **A saved Windows BIOS VM on the ICH9 chipset with an NVMe data disk,** saved before `nvme-windows-no-msix`: the disk
  controller now offers one memory region less than the saved state has. Not tested; shut such a VM down before updating.
* **Not tried:** AMD hosts. Windows hosts were checked, see [below](#checked-on-a-windows-host).
* VirtualBox's own Hyper-V emulation (and so the synthetic timer change for Hyper-V hosts) is not used on the KVM backend.
  Since `nem-linux-kvm-hyperv` Windows guests get the Hyper-V interface that KVM implements instead (see the
  [speed page](speed.html#18-linux-hosts-kvm-windows-guests-get-the-hyper-v-interface-again)).

## Checked on a Windows host

A release build of the integration branch, driverless, on Windows 11 with an Intel processor:

* **Windows 10 on SATA and on NVMe** (default PIIX3 chipset, installed from scratch): boot, resets, repeated save and
  restore, and clean disk checks. Memory ballooning is refused.
* **Installed build, started with `VBoxManage`:** a Linux guest with 8 virtual CPUs saved and restored in the middle of its
  CPU test (all 93 checks pass); Windows 10 on NVMe with and without MSI through two rounds of save, restore and reset
  with no storage driver errors; and a copy of an existing Windows 10 VM through boot, reset, save, restore and shutdown.
  The manager window opens. Once, that copy ignored the first press of the power button after a restore and shut down on
  the second; a test VM did not do this, and the cause is not known.

The checks found three problems, all fixed: a state saved by an earlier build of this fork on the PIIX3 chipset lost the
disk at the next reset ([storage page](storage.html#5-message-signalled-interrupts-with-the-default-chipset)), a state
from a Linux host could load and then hang (above), and the Windows NVMe driver kept resetting a controller on a line
interrupt (also seen with unmodified VirtualBox).

Not checked: AMD processors, saved states of the official release, and a build with the kernel driver.

## Other limits of an unofficial build

* **Saved settings are newer than the release can read.** This tree writes VM settings files that official VirtualBox 7.2.20
  does not accept (the format moved on). Back up your `.vbox` files and `VirtualBox.xml` before opening VMs with this
  build, and do not expect to open them again with the release without restoring the backup.
* **Do not run it next to the official install in the same session.** The two share the background service
  (`VBoxSDS`/`VBoxSVC`), which accepts only the one registered from its own folder. Switch between them rather than running
  both.
* **Guest Additions** come from the matching release; they are not rebuilt unless you build them.
* **Not tested in an unofficial build:** the Extension Pack (USB 2/3, RDP, disk encryption, PXE boot), the VirtualBox web
  service, hardening and the installer packages. Treat them as unavailable unless you try them.
* **Cross-platform:** the measurements are from one Windows 11 host. A Linux release build runs on a Fedora 45 host (see
  below); macOS hosts and Arm hosts were not run.
* This is a development tree, and no change here has been through Oracle's own test and release process.
