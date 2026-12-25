---
layout: default
title: "A faster VirtualBox fork: Hyper-V and KVM hosts, faster disks, Vulkan and macOS guests"
description: "VirtualBox fork: faster on Windows hosts running Hyper-V and on Linux hosts running on KVM, faster disk I/O (NVMe, virtio-SCSI, host I/O cache), Vulkan for Linux guests through virtio-gpu, SteamOS in a virtual machine and macOS guests"
image: /assets/img/steamos-tf2.jpg
---

# What this fork adds

This is a fork of VirtualBox (Oracle's open source repository) with these kinds of work:

1. **Speed.** VirtualBox on a Windows host that runs it on top of Hyper-V (the "NEM" path, which is what you get when
   Hyper-V, WSL2 or Windows Sandbox is on) was slow in specific, measurable ways. Most of the changes below fix that.
2. **Linux hosts.** Without its kernel driver VirtualBox runs guests on KVM. There it had crashes and hangs, and was well
   behind QEMU in places; see [Linux hosts](#linux-hosts-kvm).
3. **A virtio-gpu device.** Linux guests get Vulkan on the host's graphics card, so a guest can run an LLM or other
   GPU compute on it.
4. **macOS guests.** Support for macOS 10.14 to 26 guests on a PC, and a setting that cut a macOS Sequoia boot from
   more than 200 seconds to about 40.
5. **Guest CPU features:** newer instruction set extensions that guests could not see before.
6. **Storage and networking.** Disk I/O is faster, up to 5 times for random reads (see [Disk speed](#disk-speed)). The
   legacy PC BIOS can boot from an NVMe disk, Windows can use an NVMe disk, running virtio-SCSI VMs can be saved and
   restored again, and guest to host uploads through NAT are faster.
7. **Correctness fixes** in the instruction emulator, the guest CPU model, the Hyper-V back end and the settings API,
   found along the way.

**Where the code is:** all of the work described here has landed on the
[`integration`](https://github.com/ctrondlp/virtualbox/tree/integration) branch of this fork, which is the branch to build
and try (see [Build it yourself](building.html)). The branch names on the other pages are the individual feature branches
that were merged into it (they are not all published separately, but their commits are in `integration`); the stand-alone ones are being prepared for upstream one by one. `main` is VirtualBox's own code
as of the last sync, and `showcase` is `integration` plus this site.

These changes are meant to go back into VirtualBox, see [Upstream](#upstream-we-want-these-changes-in-virtualbox).
The Windows-host results were measured on one machine and the Linux-host results on another, and the pages say how.
Nothing here is endorsed by or affiliated
with Oracle; VirtualBox is Oracle's trademark and the code stays under its original license.

## Speed on Windows hosts, the headline numbers

All of these compare the same guest and the same host with the change off and on, on a Windows 11 host with 8 virtual
CPUs per guest. "Ping-pong" is how many times per second two threads can wake each other up, which is dominated by the
cost of interrupts and halts. The details, the caveats and the things that did **not** help are on the
[speed page](speed.html).

| Change | Guest | Result |
|---|---|---|
| Keep the x2APIC, let Hyper-V deliver interrupts, reliable timer kick | Linux | thread wake-ups **3.1k → 178k per second (57×)**, timers fire 17k → 68k per second and **416 → 68 µs late** |
| The same | Windows 10 | ping-pong **+32%** (26k → 35k per second) |
| Halt polling (spin briefly before sleeping) | Linux | ping-pong **+45%** more on top (median 173k → 256k per second) |
| The same | Windows 10 | ping-pong **+15–25%** |
| Cheaper MSR exits | any | an exit-causing RDMSR **16.8 → 8.5 µs**; Windows 10 ping-pong 35.6–44.3k → **47.4–49.8k** per second |
| Paravirtual EOI | Linux | 93% of end-of-interrupt writes skip the exit; memory exits 294–302k → **197–206k** per run |
| Stop Windows throttling minimized VMs | Windows 10, VM window minimized | ping-pong **+30%**, barrier **+55%**, timers **2.4k → 5.7k per second**, boot 94–97 s → **86–87 s** |
| High resolution waits | any | idle host CPU **1.1 → 0.5 cores** |
| xAPIC accesses without the PGM lock | macOS Tahoe, 8 CPUs, xAPIC | login screen **never in 190 s → 60–70 s**, lock contentions **42M → 0.15M** |
| The same | Linux, 8 CPUs, xAPIC | ping-pong **3–5k → 84–140k per second** (noisy baseline), TLB-shootdown storm +15% |
| Don't read an unused Hyper-V register on every register fetch; plain MMIO `mov` without the emulator | any | a device register access (MMIO exit) **10.4 → 5.6 µs**; the first part alone on trunk 15 → 10.7 µs |
| No lock convoy: spin as long in ring-3 critical sections as in ring-0 | Linux, virtio-scsi disk | random reads at queue depth 32 **19k → 97k per second (5×)** with 4 CPUs; 8-CPU timers **80 → 21 µs late** |
| Hyper-V synthetic timers on multi-CPU VMs (opt-in) | Windows 10 | timers **5.8k → 8.1k per second**, **870 → 480 µs late**, idle host CPU **0.27 → 0.17 cores** |

A real check: the long-running Fedora 45 VM (15 virtual CPUs) felt "so much faster" in daily use after these changes.
That is anecdotal, the numbers above are the measured part.

## Disk speed

Measured on the same Windows 11 host with the Hyper-V (NEM) back end, with `fio` in the guest (direct I/O on a 1 GiB file),
so the numbers show the cost of the virtual controller and of the host, not the speed of one drive. The first two rows are
settings, not code changes. Details, the cost of the host cache and the set-up are on the [storage page](storage.html).

| Change | Guest | Result |
|---|---|---|
| [NVMe or virtio-SCSI instead of SATA](storage.html#2-controller-type-and-the-host-io-cache) (a setting) | Linux | 4 KiB random reads, queue of 32: SATA **15.0k**, virtio-SCSI **39.5k**, NVMe **48.2k per second** (2.6-3.2 times) |
| [Host I/O cache on](storage.html#2-controller-type-and-the-host-io-cache) (a setting, `--hostiocache on`) | Linux | 4 KiB random reads, queue of 1: virtio-SCSI **7.5k → 17.1k per second** (2.3 times), NVMe 9.1k → 15.1k, SATA 5.3k → 8.7k; sequential 128 KiB reads about 2 times. A host crash can lose writes the guest thought were done |
| [No lock convoy](speed.html#11-disk-and-device-io-with-several-virtual-cpus-no-more-lock-convoy) in ring-3 critical sections | Linux, virtio-SCSI | random reads at queue depth 32 **19k → 97k per second (5 times)** with 4 CPUs |
| [The BIOS boots from NVMe](storage.html#1-booting-from-nvme-with-the-bios-firmware) | any BIOS VM | the fast controller can now be the boot disk (before: "Could not read from the boot medium"); boot loader phase 0.4-0.6 s shorter than from SATA |
| [Windows can use the NVMe controller of a BIOS VM](storage.html#4-windows-guests-on-an-nvme-controller) | Windows 10 | against SATA: 4 KiB random reads, queue of 1, **8.2k → 11.3k per second**; sequential read **1530 → 2302 MB/s** (one run each) |
| [MSI with the default chipset](storage.html#5-message-signalled-interrupts-with-the-default-chipset) | Windows 10 on NVMe, Linux host (KVM) | 4 KiB random reads, 16 in parallel: **2.1-5.7k → 75-94k per second** |

## Linux hosts (KVM)

An unofficial build without the VirtualBox kernel driver runs guests on the Linux kernel's KVM. Measured on a Fedora 45
host (Core i7-10750H) with 4 virtual CPUs pinned to separate host cores; details and limits are on the
[speed page](speed.html#13-linux-hosts-kvm-guests-no-longer-assume-every-cpu-bug).

| Change | Guest | Result |
|---|---|---|
| [Hyper-V interface from KVM](speed.html#18-linux-hosts-kvm-windows-guests-get-the-hyper-v-interface-again) | Windows 10 | `QueryPerformanceCounter` **0.16M → 49M calls per second**, thread wake-ups 29-31k → **113-116k**, idle VM **44-51 → 13 %** of a host CPU |
| [Message signalled interrupts](storage.html#5-message-signalled-interrupts-with-the-default-chipset) with the default chipset | Windows 10 on NVMe | 4 KiB random reads, 16 in parallel: **2.1-5.7k → 75-94k per second** |
| [PV IPIs, steal time, PV TLB flush](speed.html#17-linux-hosts-kvm-pv-ipis-steal-time-and-pv-tlb-flush) | Linux | TLB shootdowns with busy host CPUs **2.9-5.9k → 56-59k per second** |
| [The CPU's bug flags and speculation controls](speed.html#13-linux-hosts-kvm-guests-no-longer-assume-every-cpu-bug) | Linux | the same mitigations as the host, instead of every one of them |
| [Guest RAM in huge pages](speed.html#14-linux-hosts-kvm-guest-ram-in-huge-pages) | Linux | random memory reads **158-162 → 110-113 ns**, as in QEMU/KVM |
| [TSC-deadline timer](speed.html#16-linux-hosts-kvm-the-tsc-deadline-timer) | Linux | timers 54-56 → **50-51 µs** late (QEMU/KVM 51.5) |
| [No guest heartbeat by default](speed.html#15-linux-guests-one-cpu-no-longer-ticks-1000-times-a-second) | Linux | one virtual CPU no longer takes about 1000 interrupts a second while idle |

**Crashes and hangs fixed** (the [list of changes](changes.html) has each branch, and the [build page](building.html)
explains them): restoring a saved state or resetting a busy VM; the Windows guest clock running at about 6 % of real time;
Windows on an NVMe disk stopping in an interrupt storm, at first boot and again after a reset or reboot; a reset after a
restore halting the BIOS; network boot stopping at the iPXE prompt; memory ballooning ending in a guru meditation;
`debugvm info clocks` hanging a VM; and guests being able to overwrite their own ROMs. Several of these are in unmodified
VirtualBox too. Vulkan through virtio-gpu also [works on Linux hosts](virtio-gpu.html#linux-hosts).

**Still open or not tested:** a *failed* network boot leaves a BIOS VM spinning instead of trying the next boot device.
Windows Guest Additions, Windows on EFI firmware, the manager window, and clipboard, drag and drop and display resizing
have not been tested on a Linux host.

## The virtio-gpu device

A new graphics controller, **VirtioGpu**, with a 2D display and, when you tick *3D Acceleration*, Vulkan on the host
graphics card for Linux guests (through Mesa's Venus driver). The [virtio-gpu page](virtio-gpu.html) has the design, the
results and the limits. The ones that matter most:

| Measured on an RTX 5070 host, 4 virtual CPUs in the guest | Guest CPU | Host GPU through virtio-gpu | Share of running it on the host |
|---|---|---|---|
| Qwen2.5 3B, prompt processing | 97 tokens/s | **6,683** tokens/s (about 70× faster) | 65 % |
| Qwen2.5 3B, generation | 23.5 tokens/s | **105** tokens/s (about 4.5× faster) | 44 % |
| Qwen2.5 7B, prompt / generation | not measured | **3,808 / 71** tokens/s | 86 % / 57 % |
| Qwen2.5 14B (8.4 GiB), prompt / generation | not measured | **1,797 / 46** tokens/s | 99 % / 71 % |
| Loading a 2 GB model | | **7 seconds** (it was 2 minutes 47 seconds before a cache-mapping fix) | |

Generation got 60–80 % faster with a *halt poll hint*: after each Vulkan command the device tells the VM that the guest
will wait for the GPU shortly, so a halted virtual CPU polls through the guest's short sleeps instead of being woken late
by the host timer. Any VM can get the Vulkan GPU as a second, compute-only device next to VMSVGA
(`VBoxManage modifyvm --compute-gpu on`), the host GPU memory a guest can take can be limited (`--gpu-memory-limit`), and
the VM state can be saved while no Vulkan program runs in the guest.

For ordinary desktop graphics VMSVGA is still better, and the page says so with numbers.

## Tested with SteamOS and Team Fortress 2

**Stock SteamOS runs in Game mode in a virtual machine, and Team Fortress 2 starts in it with Vulkan:** the intro movie
plays, the main menu comes up and there is sound. Nothing inside the guest was changed.

![Team Fortress 2 main menu running in a SteamOS virtual machine in VirtualBox](assets/img/steamos-tf2.jpg)

*Team Fortress 2's main menu in the SteamOS virtual machine (account name painted over).*

* **Game mode tested with** SteamOS 3.8.14 and 3.9.5 on a Windows 11 host with an RTX 5070. Signing in to Steam and downloading
  the game work too.
* **What it took:** the device can offer OpenGL next to Vulkan, because SteamOS draws with OpenGL and composites with
  Vulkan, so with Vulkan alone Game mode stayed black. The Plasma desktop works as well.
* **Not tested yet:** a full game session, host graphics cards other than NVIDIA, and Linux hosts.
* **To try it:** OpenGL is off by default, works on Windows hosts only and needs the renderer from our fork
  ([how to turn it on](virtio-gpu.html#opengl-for-steamos-game-mode-and-desktop)). The renderer changes are offered
  upstream as [pull request 2](https://github.com/cmspam/winq-emu-virglrenderer/pull/2) of the winq renderer.

## macOS guests

VirtualBox stops at macOS 10.13. This fork adds guest types for macOS 10.14 to 26, a CPU model that stops newer Intel
hosts from panicking the macOS kernel, fixes in the emulated Apple SMC and the EFI firmware, and a boot loader lookup for
APFS. On this PC a macOS Sequoia guest went from **more than 200 s to 33–44 s to the login screen** with the x2APIC
setting, and Tahoe reaches it in about 35 s. Tahoe is the last macOS release for Intel processors, so this stays in the
fork and is unlikely to go upstream. See the [macOS page](macos.html) for the changes, the numbers and what was not
tested.

## Guest CPU features

Guests could not see GFNI, VAES, VPCLMULQDQ, AVX-VNNI, AVX-IFMA, AVX-NE-CONVERT, XSAVEOPT/XSAVEC or fast string moves even
on a host that has them. They are now passed through, each with its own switch. A Linux test program that executes every
extension went from **11 of 61 checks passing to 61 of 61**; Intel models from Raptor Lake to Panther Lake are also
recognised. See the [CPU page](cpu.html).

## Storage and networking

* **NVMe boot with the BIOS firmware.** A BIOS virtual machine with its disk on an NVMe controller used to stop with "Could
  not read from the boot medium". The BIOS now has an NVMe driver, so the faster controller can be the boot disk. On this
  PC the same disk read 4 KiB random blocks about 3 times faster from NVMe than from SATA with a deep queue, and the
  boot loader's reading was about half a second quicker.
* **The host I/O cache.** SATA, NVMe and virtio-SCSI controllers default to no host cache. Turning it on made small random
  reads about 60% to 2 times faster and large sequential reads about twice as fast, at the price of losing the last
  writes if the host crashes.
* **Windows on NVMe.** The Windows NVMe driver refused to start on the NVMe controller of a BIOS VM, so a Windows disk could
  not be on NVMe. The VM configuration now drops the one region it objected to, and Windows 10 read and wrote 4 KiB blocks
  about 40% faster from NVMe than from SATA in a first measurement.
* **Saved states.** A running virtio-SCSI VM could be saved but not restored; that works now.
* **NAT.** Guest to host uploads over NAT went from 1.67 to 2.09 Gbit/s on one connection and from about 1 to 4.5 Gbit/s on
  eight parallel ones. Downloads are limited by the guest and did not change.
* **A simulated Wi-Fi adapter.** Some Linux guests misbehave without a Wi-Fi adapter: the first-time setup of SteamOS 3.8
  finds no network at all. A small new device gives the guest a Wi-Fi interface that never finds a network, and the setup
  then continues over the wired connection ([details](virtio-gpu.html#a-simulated-wi-fi-adapter)).

The [storage page](storage.html) and the [speed page](speed.html#7-nat-faster-uploads-from-the-guest) have the details and
the measurements.

## Other changes

* **A smaller VM list in the manager window:** *File > VM List Size* offers Large (the default, unchanged), Medium (two
  lines with tighter margins) and Small (one line), so that more VMs fit without scrolling or grouping. A row went from
  57 to 41 or 23 pixels on this PC. Tried on a Windows host only; groups, custom VM icons, high DPI and the dark theme
  were not tested.
* **Graphics:** VMSVGA can create its DirectX 11 device on the high performance GPU (`VMSVGA3dAdapter`), and VGA modes
  with very wide scanlines no longer miss changed pixels.
* **Guest timers on time:** on Windows hosts using Hyper-V, a sleep in a VM with several virtual CPUs could end
  hundreds of milliseconds late because the virtual CPU that runs the timers was not woken. With 4 virtual CPUs the
  99th percentile went from 127–425 ms to about 10 ms (measured without the VirtualBox kernel driver; this is a timing
  fix, not a throughput gain).
* **Guest flushes reach the disk:** on Windows hosts with the host I/O cache off, VirtualBox told the guest that a disk
  flush was done without flushing anything. It now flushes, and other disks of the VM no longer wait meanwhile, also on
  Linux hosts ([storage page](storage.html#6-guest-flushes-on-windows-hosts)).
* **Correctness:** errors when pausing a VM with a blank or unused monitor, silent Linux guests on the HD Audio controller with more than about 4 GB of RAM, a saved state of a running virtio-SCSI VM that could not be loaded, wrong source register in two AVX conversions, a RIP-relative decoding bug (pull request
  [#931](https://github.com/VirtualBox/virtualbox/pull/931)), a lost APIC task priority nibble (pull request
  [#933](https://github.com/VirtualBox/virtualbox/pull/933)), debug registers left armed after debugging,
  `--x2apic off` turning the APIC off, and the Windows NVMe driver resetting a controller that uses its interrupt pin.
* **Guidance from measurements:** an NVMe or virtio-SCSI controller is about 3 times faster than the default SATA
  controller with a deep queue, and the host I/O cache matters a lot ([storage page](storage.html)); NAT uploads were
  limited by the NAT engine, not the network card ([speed page](speed.html)).
* **Test tools:** the stand-alone VBoxBFE front end got VBVA support and several crash fixes, used to run the guest
  benchmarks and the Validation Kit boot sector tests.

## Upstream: we want these changes in VirtualBox

This fork is a staging ground, not a replacement. The goal is to get the speed and correctness changes into the official
VirtualBox, so everyone gets them. Each one is written as a stand-alone contribution (a bug or feature issue first, then one
pull request per change, smallest and best-tested first), with the evidence on the [speed page](speed.html).

* **Open now,** as pull requests:
  [#931](https://github.com/VirtualBox/virtualbox/pull/931) (a decoding bug in the instruction emulator, issue [#930](https://github.com/VirtualBox/virtualbox/issues/930)),
  [#933](https://github.com/VirtualBox/virtualbox/pull/933) (a Hyper-V interrupt priority bug, issue [#932](https://github.com/VirtualBox/virtualbox/issues/932)),
  [#1030](https://github.com/VirtualBox/virtualbox/pull/1030) (`--x2apic off` turning the APIC off, issue [#1029](https://github.com/VirtualBox/virtualbox/issues/1029)),
  [#1031](https://github.com/VirtualBox/virtualbox/pull/1031) (silent HD Audio with a buffer above 4 GB, issue [#896](https://github.com/VirtualBox/virtualbox/issues/896)) and
  [#1032](https://github.com/VirtualBox/virtualbox/pull/1032) (memory ballooning on Hyper-V and KVM ending in a guru meditation, issue [#863](https://github.com/VirtualBox/virtualbox/issues/863)).
* **Next, in order:** the other speed and correctness changes marked *Planned for upstream* on the
  [list of changes](changes.html). Some target problems other people already reported upstream, such as [#717](https://github.com/VirtualBox/virtualbox/issues/717)
  and [#726](https://github.com/VirtualBox/virtualbox/issues/726).
* **Staying in this fork for now:** the NAT upload change (it changes the bundled libslirp, so it would go to libslirp
  first), the virtio-gpu device (large and experimental, it may be offered later), [macOS guest
  support](macos.html) (unlikely to go upstream: Tahoe is the last macOS release for Intel processors), high resolution waits
  and the test tools.

We will try, but the VirtualBox maintainers decide: a change can be accepted, reworked or declined. This page is updated as
each one is filed or merged.

## Everything else

Fixes found along the way (a wrong source register in two AVX conversions, a reload of debug registers, an x2APIC
setting that wrongly turned the APIC off), and a few test tools are in the
[full list of changes](changes.html), generated from git so it stays accurate.

## Build it yourself

This can be built and run locally. An unofficial build runs without the VirtualBox kernel drivers, so bridged, host-only and
internal networking and USB passthrough are not available (plain NAT works). The [build page](building.html) lists what
does not work and what differs.

## How these numbers were made

This section is about the Windows-host numbers; the Linux-host set-up is described with each result.

The guests ran under the development build without the VirtualBox kernel driver, which is how VirtualBox runs on this
PC with Hyper-V on; the official Windows build uses the driver, so absolute numbers can differ there. Where the stock
7.2.20 release was measured too, the speed page says so. Wherever a result was noisy or a change turned out to give
nothing, that is stated too.
