---
layout: default
title: "All changes in this VirtualBox fork"
description: "Every feature branch in this VirtualBox fork, what it does and whether it is planned for upstream"
---

# All changes

Generated from git by `docs/_tools/gen-changes.sh` against `origin/main`. One row per feature branch that is merged into the
integration branch. **Planned for upstream** means the change is written up as a stand-alone contribution that will be sent to VirtualBox; **local** means it stays
in this fork.

## Speed on Hyper-V (NEM) hosts

| Branch | What it does | Status |
|---|---|---|
| `nem-hv-delivers-ints` | VMM/NEM/win: Let Hyper-V deliver the APIC and PIC interrupts | Planned for upstream |
| `nem-win-x2apic` | VMM/NEM/win: Keep the x2APIC mode when VirtualBox emulates the APIC | Planned for upstream |
| `nem-msr-exit-import` | VMM/NEM/win: Make guest MSR exits cheaper | Planned for upstream |
| `vmm-halt-poll` | VMM: Poll briefly for a wake-up before a halted EMT blocks (halt polling) | Planned for upstream |
| `gim-kvm-pv-eoi` | VMM/GIM/KVM: Offer the guest the paravirtualized EOI | Planned for upstream |
| `nem-win-register-shadowing` | VMM/NEM/win: Skip exporting registers Hyper-V already holds | Planned for upstream |
| `nem-win-halt-partial-import` | VMM/NEM/win: Import only the minimal state when the guest halts | Planned for upstream |
| `nem-win-gim-xcpt-narrowing` | VMM/NEM/win: Intercept #UD and #GP only when needed | Planned for upstream |
| `726-nem-timer-kick` | VMM/NEM/win: Get the timer EMT out of Hyper-V when a timer is due | Planned for upstream (targets issue [#726](https://github.com/VirtualBox/virtualbox/issues/726)) |
| `em-apic-mmio-history` | VMM/NEM/win: Keep the xAPIC page out of the EM exit history | Planned for upstream |
| `em-apic-mmio-fastpath` | VMM/NEM/win: Do simple xAPIC page accesses without IEM and the page manager | Planned for upstream |
| `nem-win-skip-pending-event` | VMM/NEM/win: Read the pending ExtInt event register only with the Hyper-V APIC | Planned for upstream ([speed page](speed.html#10-device-register-accesses-mmio-cost-half-as-much)) |
| `nem-win-mmio-fastpath` | VMM/NEM/win: Do plain MOV accesses to device memory without IEM | local for now: a small gain (about 6 %) for a lot of decoding code, may be offered later ([speed page](speed.html#10-device-register-accesses-mmio-cost-half-as-much)) |
| `pdm-critsect-r3-spin` | VMM/PDM: Spin as long in ring-3 critical sections as in ring-0 | Planned for upstream ([speed page](speed.html#11-disk-and-device-io-with-several-virtual-cpus-no-more-lock-convoy)) |
| `tm-poke-timer-emt` | VMM/TM: Tell the timer EMT when another thread arms an earlier timer | Planned for upstream, together with the synthetic timers ([speed page](speed.html#12-windows-guests-hyper-v-synthetic-timers-on-multi-cpu-vms)) |
| `gim-hv-stimer-smp` | VMM/GIM/HyperV: Synthetic timers for SMP VMs, saved state and fixes | Planned for upstream, after asking the author of the original synthetic timer work ([speed page](speed.html#12-windows-guests-hyper-v-synthetic-timers-on-multi-cpu-vms)) |
| `iprt-win-ecoqos-optout` | IPRT/win: Opt VM processes out of power throttling (EcoQoS) | Planned for upstream |
| `iprt-win-highres-waits` | IPRT/win: High resolution timed waits for semaphores in VM processes | local: the gain was measured only without the kernel driver, so there is no case for official builds ([why](speed.html#6-high-resolution-waits)) |

## Speed on Linux (KVM) hosts

| Branch | What it does | Status |
|---|---|---|
| `nem-linux-arch-caps` | The guest gets the IA32_ARCH_CAPABILITIES value KVM supports (it read 0 and assumed every CPU bug, so Linux enabled PTI and buffer clearing), and the speculation control features with KVM handling their MSRs: the same mitigations as on the host, and wake-ups between CPUs 20-40 % faster | local for now ([speed page](speed.html#13-linux-hosts-kvm-guests-no-longer-assume-every-cpu-bug)) |
| `nem-linux-large-pages` | Guest RAM in transparent huge pages by default on KVM: random memory accesses about 30 % faster, the same as QEMU/KVM | local for now ([speed page](speed.html#14-linux-hosts-kvm-guest-ram-in-huge-pages)) |
| `vmmdev-guest-heartbeat-off` | The guest may no longer turn on heartbeat checking unless configured (GuestHeartbeat): the vboxguest driver in the Linux kernel arms its heartbeat timer in the past, so one guest CPU took 1000 timer interrupts and VMMDev requests a second and never went fully idle | local for now ([speed page](speed.html#15-linux-guests-one-cpu-no-longer-ticks-1000-times-a-second)) |
| `nem-linux-tsc-deadline` | The guest gets the TSC-deadline mode of the KVM in-kernel APIC timer: one MSR write per timer, handled in the kernel; timer wake-ups about 4 % more frequent and 8 % less late, slightly ahead of QEMU/KVM | local for now ([speed page](speed.html#16-linux-hosts-kvm-the-tsc-deadline-timer)) |
| `nem-linux-kvm-pv` | The guest gets the PV IPIs, PV sched yield, steal time and PV TLB flush KVM implements in the kernel, as with QEMU: TLB shootdowns 10-20 times faster when the host CPUs are busy with other work | local for now ([speed page](speed.html#17-linux-hosts-kvm-pv-ipis-steal-time-and-pv-tlb-flush)) |
| `nem-linux-kvm-hyperv` | The Windows guest gets the Hyper-V interface KVM implements in the kernel (it got the Minimal one on KVM): QueryPerformanceCounter 300 times faster, cross-CPU wake-ups 4 times faster, timers 4 times less late, an idle VM uses 13 % instead of 50 % of a host CPU | local for now ([speed page](speed.html#18-linux-hosts-kvm-windows-guests-get-the-hyper-v-interface-again)) |

## Correctness fixes

| Branch | What it does | Status |
|---|---|---|
| `tm-wake-timer-emt` | VMM/TM: Wake the timer EMT when another EMT finds an expired timer | Planned for upstream (related to issue [#1003](https://github.com/VirtualBox/virtualbox/issues/1003)); measured on Windows without the kernel driver |
| `pdm-flush-sync-fallback` | Windows hosts with the host I/O cache off: guest disk flushes were reported as done without flushing anything; they now reach the disk, and requests for other disks no longer wait while a flush is in progress (Linux hosts too) | Planned for upstream ([storage page](storage.html#6-guest-flushes-on-windows-hosts)) |
| `1029-x2apic-off-keeps-apic` | Main/PlatformX86Impl.cpp: Don't disable the APIC when disabling the x2APIC | [Open PR #1030](https://github.com/VirtualBox/virtualbox/pull/1030) (upstream issue [#1029](https://github.com/VirtualBox/virtualbox/issues/1029)) |
| `930-iem-riprel-cbimm` | Fix RIP-relative memory operand decoding of ADCX/ADOX and VEX imm8 instructions (upstream issue [#930](https://github.com/VirtualBox/virtualbox/issues/930)), with a test tidy-up | [Open PR #931](https://github.com/VirtualBox/virtualbox/pull/931) |
| `932-nem-tpr-low-nibble` | Keep the APIC TPR low nibble when syncing CR8 under Hyper-V (upstream issue [#932](https://github.com/VirtualBox/virtualbox/issues/932)) | [Open PR #933](https://github.com/VirtualBox/virtualbox/pull/933) |
| `screenshot-blank-screen` | Screenshots of a blank or unused guest screen failed, so the manager showed "Failed to acquire display parameter" when pausing a VM with such a monitor; they now give a black image | Planned for upstream |
| `iem-vcvt-256-source-reg` | IEM: vcvtps2pd and vcvtdq2pd (256-bit) converted the wrong source register | Planned for upstream |
| `nem-lazy-db-exits` | VMM/NEM/win: Only intercept #DB while debugging (WIP, xcpt-2 TF stepping hangs) | Planned for upstream |
| `nem-win-restore-drx-after-debugging` | VMM/NEM/win: Reload the guest's debug registers after debugging | Planned for upstream |
| `virtio-core-restore-queue-select` | VirtIO: Don't refuse to restore a queue select the guest may validly have written | Planned for upstream |
| `896-hda-dpbase-upper-half` | Linux guests on the HD Audio controller were silent when their DMA position buffer was above 4 GB of guest memory: writing the lower address register dropped the upper half | [Open PR #1031](https://github.com/VirtualBox/virtualbox/pull/1031) (targets issue [#896](https://github.com/VirtualBox/virtualbox/issues/896), [details](virtio-gpu.html#opengl-for-steamos-game-mode-and-desktop)) |
| `ioapic-restore-apic-routes` | Linux hosts (KVM): a guest froze after its saved state was restored, because KVM no longer reported the end of level triggered interrupts (disk, network, ACPI) to the I/O APIC | Planned for upstream ([details](virtio-gpu.html#linux-hosts)) |
| `nem-linux-reset-mp-state` | Linux hosts (KVM): resetting a VM whose CPUs were busy crashed it or left it without a running CPU, because KVM kept the run state of the CPUs across the reset | Planned for upstream ([details](virtio-gpu.html#linux-hosts)) |
| `nem-linux-timer-wakeup` | Linux hosts (KVM): Windows guests ran with their clock at a fraction of real time, Setup stalled and resets crawled, because the timer EMT was not woken from KVM when a timer came due and could lose the wake-up altogether | Planned for upstream ([details](building.html#building-on-a-linux-host)) |
| `nem-linux-lowprio-rr` | Linux hosts (KVM): Windows on the NVMe controller of a BIOS VM hung at boot in an interrupt storm, because KVM sent every lowest priority interrupt of a pin to the same CPU; the CPU is now picked in turn | Planned for upstream ([details](building.html#building-on-a-linux-host)) |
| `nem-linux-reset-apic-routes` | Linux hosts (KVM): the same storm came back after a VM reset or a reboot from within Windows, because the routes of the previous boot were kept and the CPUs were never picked in turn again; the routes are now cleared on reset | Planned for upstream ([details](building.html#building-on-a-linux-host)) |
| `717-pgm-rom-write-offset` | A write to the RAM copy of a shadowed ROM added the offset into the page twice: after a saved state was restored, the next VM reset left the BIOS halted at the network boot ROM banner, the iPXE ROM having overwritten itself | Planned for upstream (targets issue [#717](https://github.com/VirtualBox/virtualbox/issues/717), [details](building.html#building-on-a-linux-host)) |
| `nem-linux-rom-readonly` | Linux hosts (KVM): guests could overwrite their own ROMs (video BIOS, ACPI tables) and the change survived resets; ROMs are now mapped read-only so writes reach the ROM write handler | Planned for upstream ([details](building.html#building-on-a-linux-host)) |
| `nem-linux-halted-extint` | Linux hosts (KVM): network booting a BIOS VM hung at the iPXE prompt, also with unmodified VirtualBox, because an interrupt given to KVM as already injected does not wake a halted vCPU; it is now queued with KVM_INTERRUPT | Planned for upstream ([details](building.html#building-on-a-linux-host)) |
| `863-pgm-nem-no-balloon` | Memory ballooning is refused when guest memory is plain host memory (KVM, NEM): it was accepted, and deflating the balloon ended in a guru meditation | [Open PR #1032](https://github.com/VirtualBox/virtualbox/pull/1032) (targets issue [#863](https://github.com/VirtualBox/virtualbox/issues/863), [details](building.html#building-on-a-linux-host)) |
| `nem-linux-tsc-query-nowait` | Linux hosts (KVM): reading the CPU clock of another running vCPU waited until that one left KVM, so debugvm info clocks took seconds and could hang the VM; the calling thread now uses its own | Planned for upstream ([details](building.html#building-on-a-linux-host)) |
| `nem-linux-ssm-load-done` | Linux hosts (KVM): a state saved by an earlier build did not resume (only the first CPU was started again) since the nem-lnx unit got load callbacks; the load-done work is now a unit of its own | local for now ([details](building.html#building-on-a-linux-host)) |
| `nem-linux-tsc-deadline-state` | NEM/linux saved states with the TSC deadline timer: they failed to load on AMD hosts (CPU check), and saving a restored VM before resuming it lost the pending timer. Found by code review. Other hosts keep the CPU check | local for now ([details](building.html#building-on-a-linux-host)) |
| `nem-kvm-state-load-elsewhere` | Saved states made with the Linux KVM backend skip its KVM-only data on other x86 hosts instead of being refused for it; a state of a guest using the TSC-deadline timer, which would load and then hang, is refused with instructions | Planned for upstream ([details](building.html#building-on-a-linux-host)) |
| `nem-linux-exit-stats` | Linux hosts (KVM): the I/O APIC EOI and Hyper-V exits are counted (an interrupt storm showed up as exits of no known kind) | local for now |

## Storage and boot

| Branch | What it does | Status |
|---|---|---|
| `bios-nvme-boot` | BIOS/NVMe: Boot from NVMe disks with the legacy PC BIOS | Planned for upstream ([storage page](storage.html#1-booting-from-nvme-with-the-bios-firmware)) |
| `nvme-windows-no-cmb` | Main/NVMe: Leave the controller memory buffer out for Windows guests on BIOS | Planned for upstream ([storage page](storage.html#4-windows-guests-on-an-nvme-controller)) |
| `nvme-cq-phase-tag` | The NVMe controller now keeps the phase tag of its completion queues as the NVMe spec says, instead of inverting the one it finds in guest memory (wrong when the guest did not zero the queue, as after a reset); also deasserts its interrupt pin on controller reset, and info nvme verbose shows the queues; on a line interrupt, Windows masking a vector that does not exist no longer masks the real one, which made its NVMe driver reset the controller | Planned for upstream |
| `pci-piix3-msi` | The default PIIX3 chipset lets devices use MSI and MSI-X (it only offered their shared interrupt pin): Windows on NVMe reads 15 to 40 times faster with 16 requests in parallel, and the pin based interrupt storms are gone; states saved before it restore and reboot correctly | Planned for upstream ([storage page](storage.html#5-message-signalled-interrupts-with-the-default-chipset)) |
| `nvme-windows-no-msix` | Windows guests on BIOS get the NVMe controller without MSI-X (their NVMe driver does not start with it), keeping plain MSI | Planned for upstream ([storage page](storage.html#5-message-signalled-interrupts-with-the-default-chipset)) |

## Networking

| Branch | What it does | Status |
|---|---|---|
| `nat-throughput` | Guest to host TCP over NAT is faster: libslirp writes the data of a burst of guest packets to the host connection in one call instead of one call per packet (on by default, DeferHostWrites=0 turns it off) | local: it changes the bundled libslirp, so it would go to libslirp first ([speed page](speed.html#7-nat-faster-uploads-from-the-guest)) |
| `virtio-hwsim-wifi` | A simulated Wi-Fi adapter for Linux guests (the virtio transport of mac80211_hwsim) that never finds a network, for guests that misbehave without a Wi-Fi adapter such as the first-time setup of SteamOS 3.8 | local: experimental, may be offered later ([details](virtio-gpu.html#a-simulated-wi-fi-adapter)) |

## Manager window (GUI)

| Branch | What it does | Status |
|---|---|---|
| `gui-vm-list-size` | The manager window can show the VM list in Large (default), Medium or Small rows (File > VM List Size), so that more VMs fit without scrolling | local for now: may be offered later |

## Graphics

| Branch | What it does | Status |
|---|---|---|
| `virtio-gpu-device` | A virtio-gpu graphics device: 2D display and Vulkan 3D (Venus) for Linux guests, with the EFI driver, API, GUI and VBoxManage support; a compute-only second GPU next to VMSVGA, a limit for the host GPU memory a guest can take, saved states while no Vulkan program runs, and a halt poll hint that makes LLM token generation 60-80% faster (see the virtio-gpu page) | local: large and experimental, may be offered later ([virtio-gpu page](virtio-gpu.html)) |
| `virtio-gpu-virgl` | OpenGL (virgl) next to Vulkan on the virtio-gpu device, so guests that draw with OpenGL and composite with Vulkan work: stock SteamOS runs Game mode and the Plasma desktop (off by default, turned on with extra data) | local: experimental, Windows hosts only so far ([virtio-gpu page](virtio-gpu.html#opengl-for-steamos-game-mode-and-desktop)) |
| `nem-linux-host-window` | Vulkan through virtio-gpu on Linux hosts: the KVM backend maps the host GPU memory into the guest, and the device finds the renderer library of the distribution | local: needed by the virtio-gpu device, which stays in this fork for now ([virtio-gpu page](virtio-gpu.html#linux-hosts)) |
| `vmsvga-dx11-gpu-select` | Devices/Graphics/VMSVGA: Create the DX11 device on the high performance GPU, selectable with VMSVGA3dAdapter | Planned for upstream |
| `devvga-wide-scanline` | DevVGA: Check all pages of a scanline for changes in wide display modes | Planned for upstream |

## Guest CPU model

| Branch | What it does | Status |
|---|---|---|
| `cpum-isa-exts` | VMM/CPUM: Expose GFNI, VAES, VPCLMULQDQ, AVX-VNNI, AVX-IFMA, AVX-NE-CONVERT, XSAVEOPT/XSAVEC and fast strings to guests | Planned for upstream |
| `cpum-intel-microarchs` | VMM/CPUM: Know Intel family 6 models from Raptor Lake to Panther Lake | Planned for upstream |

## macOS guests

| Branch | What it does | Status |
|---|---|---|
| `macos-guest-types` | Main/macOS: Add guest OS types for macOS 10.14 to 26 with Mac platform defaults | local: unlikely to go upstream, macOS 26 is the last release for Intel ([macOS page](macos.html)) |
| `macos-cpum-hooks` | VMM/CPUM: Add ForceIntelFamilyModelStep and fudge MSR_CORE_THREAD_COUNT | local: unlikely to go upstream, macOS 26 is the last release for Intel ([macOS page](macos.html)) |
| `macos-smc-fixes` | Devices/SMC: Fix key enumeration by index and key writes, add MSSP | local: unlikely to go upstream, macOS 26 is the last release for Intel ([macOS page](macos.html)) |
| `macos-smc-diagnostics` | Devices/SMC: Warn when a macOS guest lacks the device key or a usable CPU | local: unlikely to go upstream, macOS 26 is the last release for Intel ([macOS page](macos.html)) |
| `macos-efi-apple-features` | Devices/EFI: Make the Apple firmware feature bits configurable | local: unlikely to go upstream, macOS 26 is the last release for Intel ([macOS page](macos.html)) |
| `macos-efi-apple-loader` | EFI/BootManager: Find the macOS boot loader on APFS volumes | local: unlikely to go upstream, macOS 26 is the last release for Intel ([macOS page](macos.html)) |
| `macos-efi-appleprop-stubs` | EFI/VBoxAppleSim: Don't assert in the device path property protocol stubs | local: unlikely to go upstream, macOS 26 is the last release for Intel ([macOS page](macos.html)) |
| `efi-msvc-intrinsics` | EFI/Firmware: Build the X64 firmware with newer MSVC versions | local: unlikely to go upstream, macOS 26 is the last release for Intel ([macOS page](macos.html)) |

## Test tooling (VBoxBFE, the stand-alone front end used for testing)

| Branch | What it does | Status |
|---|---|---|
| `vboxbfe-config-ctor-rc` | VBoxBFE: Do not fail the CFGM setup when PDM/Drivers already exists | local: only used to run the benchmarks and tests of this fork |
| `vboxbfe-numcpus` | VBoxBFE: Create the VM with the NumCPUs value from the configuration | local: only used to run the benchmarks and tests of this fork |
| `vboxbfe-sdl-update-events` | VBoxBFE/Framebuffer: Always update the SDL surface from the SDL thread | local: only used to run the benchmarks and tests of this fork |
| `vboxbfe-update-clip` | VBoxBFE/Framebuffer: Clip update rectangles to the SDL surface | local: only used to run the benchmarks and tests of this fork |
| `vboxbfe-vbva-display` | VBoxBFE/Display: Support VBVA and render the VGA screen into a per-mode buffer | local: only used to run the benchmarks and tests of this fork |
| `vboxbfe-test-hook` | VBoxBFE: Test hook to reset, save and load the VM from the environment | local: only used to run the benchmarks and tests of this fork |
