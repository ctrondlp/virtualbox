---
layout: default
title: "Test on a Windows host"
description: "Step by step: build the integration branch on Windows and check that the Linux-host changes did not break anything there"
---

# Build and test on a Windows host

The changes made for Linux (KVM) hosts were built and run only on Fedora 45. Some of them are in code shared with Windows
hosts. This page is a checklist to find out whether they broke anything on Windows. Do the parts in order and write down
which step fails, with the log.

**What is in shared code and so could affect Windows:**

| Branch | Shared code touched | What to watch for |
|---|---|---|
| `pci-piix3-msi` | PIIX3 PCI bus (`DevPCI.cpp`): adds MSI/MSI-X, on by default | Windows guests on the default chipset: boot, device manager errors, saved states |
| `nvme-cq-phase-tag`, `nvme-windows-no-msix` | NVMe device and its VM configuration, saved state version 4 | Windows guest on an NVMe disk; states saved before |
| `pgm-rom-write-offset` | ROM write handler (all hosts) | VM reset after a restore |
| `nem-kvm-state-load-elsewhere` | NEM start-up on non-Linux x86 hosts | VM start with Hyper-V (NEM) and with the driver; loading a saved state |
| `pgm-nem-no-balloon` | Memory ballooning refused in NEM mode | Only with ballooning configured |
| `nem-linux-*` | Linux-only code, compiled out on Windows | The build compiles |

## 0. Before you start

* Use a **separate settings folder** so your real VMs are never touched, in every shell you use for the test:

  ```bat
  set VBOX_USER_HOME=C:\vbtest\home
  mkdir C:\vbtest\home
  ```
* Use a **throwaway guest**: a fresh Windows 10 install or a copy of a disk you can lose. Take a copy of any disk you did
  not create just for this.
* Do not install this build over an official VirtualBox. Run it from its output folder.
* Decide the mode. With official VirtualBox installed, your own build runs **driverless** (the official driver refuses a
  different build), so VMs run on Hyper-V (NEM). That is the mode this fork was measured in on Windows. Bridged networking
  and USB do not work in it; use NAT.

## 1. Get the source

```bat
git clone https://github.com/ctrondlp/virtualbox.git C:\vbtest\src
cd C:\vbtest\src
git checkout integration
git log --oneline -1
```

Expected: `integration` ends at (or after) `011d4523bb0 Merge branch 'nem-kvm-state-load-elsewhere' into integration`. Always
use the fork, never `VirtualBox/virtualbox`.

## 2. Build

Follow the official [Windows build instructions](https://www.virtualbox.org/wiki/Build_instructions) for the tools (Visual
Studio, Windows SDK and WDK, and the other packages they list). Then:

1. Create `LocalConfig.kmk` in the source root (do not commit it):

   ```make
   VBOX_WITH_DRIVERLESS_FORCED := 1
   VBOX_WITHOUT_HARDENING := 1
   # optional, for the manager window:
   # VBOX_WITH_QTGUI := 1
   ```
2. In a Visual Studio command prompt in the source folder:

   ```bat
   cscript configure.vbs --with-VC="C:\Program Files\Microsoft Visual Studio\...\VC" --with-WDK=... --with-SDK=...
   env.bat
   kmk KBUILD_TYPE=release 2>&1 | tee build.log
   ```
   (Adjust the paths. `configure.vbs` tells you what it is missing. The exact flags depend on your install; the official page
   is authoritative. If your earlier Windows build used different flags, use those.)
3. The build output is in `out\win.amd64\release\bin`. Check:

   ```bat
   out\win.amd64\release\bin\VBoxManage.exe --version
   ```

**Pass:** the build ends without errors and the version prints. **Report:** the first `error` line in `build.log`. A compile
error in `NEMR3.cpp`, `DevPCI.cpp`, `DevNVMe.cpp`, `PGMAllPhys.cpp`, `PGMR3Phys.cpp` or `CPUMR3CpuId-x86.cpp` is the most
likely kind, since those are the shared files.

Set a short name for the rest:

```bat
set VB=C:\vbtest\src\out\win.amd64\release\bin
```

## 3. Start the services and make a test VM

```bat
cd %VB%
start VBoxSVC.exe --pipe
VBoxManage list vms
VBoxManage createvm --name win10 --ostype Windows10_64 --register
VBoxManage modifyvm win10 --memory 4096 --cpus 2 --nic1 nat --graphicscontroller vboxsvga --vram 64
VBoxManage storagectl win10 --name SATA --add sata
VBoxManage createmedium disk --filename C:\vbtest\win10.vdi --size 40960
VBoxManage storageattach win10 --storagectl SATA --port 0 --device 0 --type hdd --medium C:\vbtest\win10.vdi
VBoxManage storageattach win10 --storagectl SATA --port 1 --device 0 --type dvddrive --medium C:\path\to\Windows10.iso
VBoxManage modifyvm win10 --natpf1 "ssh,tcp,,2223,,22"
```

`VBoxManage list vms` must show only `win10` (that proves the separate settings folder works). If a command says it cannot
reach VBoxSVC, wait a few seconds and retry; a start-up race is normal.

Install Windows (headless is fine; screenshots show progress):

```bat
VBoxManage startvm win10 --type headless
VBoxManage controlvm win10 screenshotpng C:\vbtest\shot.png
```

**Pass:** Windows installs and reaches the desktop. This is test A, the baseline on the default chipset (PIIX3) with SATA.
Because `pci-piix3-msi` is on by default, this also checks the new MSI support under a real Windows. Look in Device
Manager for devices with a yellow mark (none expected).

If Windows does not boot or a device fails, **retry once with MSI off** to see if the new code is the cause:

```bat
VBoxManage setextradata win10 "VBoxInternal/Devices/pci/0/Config/MsiSupported" 0
```

Report whether MSI off fixes it. Remove the setting again (`VBoxManage setextradata win10 "VBoxInternal/Devices/pci/0/Config/MsiSupported"` with no value) before the next test.

## 4. The checks

Record pass or fail and the VM log (`%VBOX_USER_HOME%\win10\Logs\VBox.log`) for each.

**B. Windows on NVMe** (shared NVMe and PCI changes). Move or reinstall the system disk onto an NVMe controller:

```bat
VBoxManage storagectl win10 --name NVMe --add pcie --controller NVMe --portcount 1
VBoxManage storageattach win10 --storagectl NVMe --port 0 --device 0 --type hdd --medium C:\vbtest\win10.vdi
```

Detach it from SATA first. Pass: boots, no storm of interrupts (host CPU for the VM stays low at idle), Windows Event
Viewer shows no storage errors. Then reboot the guest and reset the VM (`VBoxManage controlvm win10 reset`) three times;
each must come back (a "Recovery" screen after a hard reset is normal Windows behaviour; choose Restart).

**C. Save and restore** (shared PCI/NVMe state, PGM):

```bat
VBoxManage controlvm win10 savestate
VBoxManage startvm win10 --type headless
```

Pass: resumes where it was, clock is correct, then `controlvm reset` works and the guest boots (this is what
`pgm-rom-write-offset` fixed). Repeat twice.

**D. A state saved by the old build still loads** (important: the PCI and NVMe saved state layouts changed). Build the
**previous** state first: check out commit `9e16b2b3586` in a second folder, build it, start the VM with that build, run it
a minute, `savestate`, then start the same VM with the `integration` build.

Pass: it resumes and the guest keeps running. **Fail** (guest frozen, "unit not found", "unsupported version"): report the
exact log lines. If it only fails on the NVMe disk or the default-chipset VM, say which; the options are to document
"shut down before updating" or to add compatibility code.

**E. Run it on Hyper-V (NEM) and read the log:**

Search `VBox.log` for `NEM:` lines. Expected: NEM is active ("Snail execution mode"), no `Guru Meditation`, no
`Ignoring the KVM data` line (that only appears when loading a state made on Linux).

**F. A state from a Linux host (optional, exercises `nem-kvm-state-load-elsewhere`).** On the Linux box, save a small VM
(for example the Fedora test VM), copy its `.sav` and `.vbox` over, register it here and start it.

Expected: either it loads and the log says `NEM: Ignoring the KVM data (version N) of a saved state made on a Linux host`, or
it fails on a **different** unit (for example the interrupt controller). Both are useful results; send the log line. It
should not fail with "unit not found: nem-lnx" any more.

**G. Ballooning** (only if you use it): `VBoxManage controlvm win10 guestmemoryballoon 128` with NEM on. Expected: refused
(`VERR_NOT_SUPPORTED`), no `Guru Meditation`.

**H. Quick speed check** (optional). In the guest, run the same benchmark you used for the earlier Windows numbers, once on
`integration` and once on the build you measured before, and compare. Nothing here should slow Windows down; a drop in the
disk or timer numbers would be a finding.

## 5. What to send back

For each of A to H: pass or fail, and for any fail the last 100 lines of `VBox.log` and the first error line of the build.
Also the output of `git log --oneline -1` from the source folder, so the result is tied to a commit.

## 6. Clean up

```bat
VBoxManage unregistervm win10 --delete
taskkill /im VBoxSVC.exe /f
rmdir /s /q C:\vbtest\home
```

Nothing from this procedure touches your real VirtualBox settings as long as `VBOX_USER_HOME` was set in every shell.
