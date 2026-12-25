#!/bin/bash
# Regenerates docs/changes.md from git: one row per merged feature branch, grouped by area, with what it does
# and where it stands.  The page does not state commit counts or line counts.
#
# Usage (from the repository root):  bash docs/_tools/gen-changes.sh [base-ref]
# base-ref defaults to origin/main.  The branch refs must exist in this repository.
# The area, the status and the order of the rows are in the table below; add a line for a new branch.

BASE=${1:-origin/main}
OUT=docs/changes.md

# area | branch | status (PR draft = written up as an upstream change, local = stays in this fork) | parent branch (optional,
# for a branch that is stacked on another one, so only its own commits are counted) | description (optional, replaces the
# subject of the first commit)
ROWS='
Speed on Hyper-V (NEM) hosts|nem-hv-delivers-ints|Planned for upstream
Speed on Hyper-V (NEM) hosts|nem-win-x2apic|Planned for upstream
Speed on Hyper-V (NEM) hosts|nem-msr-exit-import|Planned for upstream
Speed on Hyper-V (NEM) hosts|vmm-halt-poll|Planned for upstream
Speed on Hyper-V (NEM) hosts|gim-kvm-pv-eoi|Planned for upstream
Speed on Hyper-V (NEM) hosts|nem-win-register-shadowing|Planned for upstream
Speed on Hyper-V (NEM) hosts|nem-win-halt-partial-import|Planned for upstream
Speed on Hyper-V (NEM) hosts|nem-win-gim-xcpt-narrowing|Planned for upstream|nem-lazy-db-exits
Speed on Hyper-V (NEM) hosts|726-nem-timer-kick|Planned for upstream (targets issue [#726](https://github.com/VirtualBox/virtualbox/issues/726))
Speed on Hyper-V (NEM) hosts|em-apic-mmio-history|Planned for upstream
Speed on Hyper-V (NEM) hosts|em-apic-mmio-fastpath|Planned for upstream|em-apic-mmio-history
Speed on Hyper-V (NEM) hosts|nem-win-skip-pending-event|Planned for upstream ([speed page](speed.html#10-device-register-accesses-mmio-cost-half-as-much))
Speed on Hyper-V (NEM) hosts|nem-win-mmio-fastpath|local for now: a small gain (about 6 %) for a lot of decoding code, may be offered later ([speed page](speed.html#10-device-register-accesses-mmio-cost-half-as-much))|em-apic-mmio-fastpath
Speed on Hyper-V (NEM) hosts|pdm-critsect-r3-spin|Planned for upstream ([speed page](speed.html#11-disk-and-device-io-with-several-virtual-cpus-no-more-lock-convoy))
Speed on Hyper-V (NEM) hosts|tm-poke-timer-emt|Planned for upstream, together with the synthetic timers ([speed page](speed.html#12-windows-guests-hyper-v-synthetic-timers-on-multi-cpu-vms))
Speed on Hyper-V (NEM) hosts|gim-hv-stimer-smp|Planned for upstream, after asking the author of the original synthetic timer work ([speed page](speed.html#12-windows-guests-hyper-v-synthetic-timers-on-multi-cpu-vms))
Speed on Hyper-V (NEM) hosts|iprt-win-ecoqos-optout|Planned for upstream
Speed on Hyper-V (NEM) hosts|iprt-win-highres-waits|local: the gain was measured only without the kernel driver, so there is no case for official builds ([why](speed.html#6-high-resolution-waits))|iprt-win-ecoqos-optout
Speed on Linux (KVM) hosts|nem-linux-arch-caps|local for now ([speed page](speed.html#13-linux-hosts-kvm-guests-no-longer-assume-every-cpu-bug))||The guest gets the IA32_ARCH_CAPABILITIES value KVM supports (it read 0 and assumed every CPU bug, so Linux enabled PTI and buffer clearing), and the speculation control features with KVM handling their MSRs: the same mitigations as on the host, and wake-ups between CPUs 20-40 % faster
Speed on Linux (KVM) hosts|nem-linux-large-pages|local for now ([speed page](speed.html#14-linux-hosts-kvm-guest-ram-in-huge-pages))||Guest RAM in transparent huge pages by default on KVM: random memory accesses about 30 % faster, the same as QEMU/KVM
Speed on Linux (KVM) hosts|vmmdev-guest-heartbeat-off|local for now ([speed page](speed.html#15-linux-guests-one-cpu-no-longer-ticks-1000-times-a-second))||The guest may no longer turn on heartbeat checking unless configured (GuestHeartbeat): the vboxguest driver in the Linux kernel arms its heartbeat timer in the past, so one guest CPU took 1000 timer interrupts and VMMDev requests a second and never went fully idle
Speed on Linux (KVM) hosts|nem-linux-tsc-deadline|local for now ([speed page](speed.html#16-linux-hosts-kvm-the-tsc-deadline-timer))||The guest gets the TSC-deadline mode of the KVM in-kernel APIC timer: one MSR write per timer, handled in the kernel; timer wake-ups about 4 % more frequent and 8 % less late, slightly ahead of QEMU/KVM
Speed on Linux (KVM) hosts|nem-linux-kvm-pv|local for now ([speed page](speed.html#17-linux-hosts-kvm-pv-ipis-steal-time-and-pv-tlb-flush))|nem-linux-tsc-deadline|The guest gets the PV IPIs, PV sched yield, steal time and PV TLB flush KVM implements in the kernel, as with QEMU: TLB shootdowns 10-20 times faster when the host CPUs are busy with other work
Speed on Linux (KVM) hosts|nem-linux-kvm-hyperv|local for now ([speed page](speed.html#18-linux-hosts-kvm-windows-guests-get-the-hyper-v-interface-again))|nem-linux-kvm-pv|The Windows guest gets the Hyper-V interface KVM implements in the kernel (it got the Minimal one on KVM): QueryPerformanceCounter 300 times faster, cross-CPU wake-ups 4 times faster, timers 4 times less late, an idle VM uses 13 % instead of 50 % of a host CPU
Correctness fixes|tm-wake-timer-emt|Planned for upstream (related to issue [#1003](https://github.com/VirtualBox/virtualbox/issues/1003)); measured on Windows without the kernel driver
Correctness fixes|pdm-flush-sync-fallback|Planned for upstream ([storage page](storage.html#6-guest-flushes-on-windows-hosts))||Windows hosts with the host I/O cache off: guest disk flushes were reported as done without flushing anything; they now reach the disk, and requests for other disks no longer wait while a flush is in progress (Linux hosts too)
Correctness fixes|1029-x2apic-off-keeps-apic|[Open PR #1030](https://github.com/VirtualBox/virtualbox/pull/1030) (upstream issue [#1029](https://github.com/VirtualBox/virtualbox/issues/1029))
Correctness fixes|930-iem-riprel-cbimm|[Open PR #931](https://github.com/VirtualBox/virtualbox/pull/931)||Fix RIP-relative memory operand decoding of ADCX/ADOX and VEX imm8 instructions (upstream issue [#930](https://github.com/VirtualBox/virtualbox/issues/930)), with a test tidy-up
Correctness fixes|932-nem-tpr-low-nibble|[Open PR #933](https://github.com/VirtualBox/virtualbox/pull/933)||Keep the APIC TPR low nibble when syncing CR8 under Hyper-V (upstream issue [#932](https://github.com/VirtualBox/virtualbox/issues/932))
Correctness fixes|screenshot-blank-screen|Planned for upstream|3e02458d0d2|Screenshots of a blank or unused guest screen failed, so the manager showed "Failed to acquire display parameter" when pausing a VM with such a monitor; they now give a black image
Correctness fixes|iem-vcvt-256-source-reg|Planned for upstream
Correctness fixes|nem-lazy-db-exits|Planned for upstream
Correctness fixes|nem-win-restore-drx-after-debugging|Planned for upstream
Correctness fixes|virtio-core-restore-queue-select|Planned for upstream
Correctness fixes|896-hda-dpbase-upper-half|[Open PR #1031](https://github.com/VirtualBox/virtualbox/pull/1031) (targets issue [#896](https://github.com/VirtualBox/virtualbox/issues/896), [details](virtio-gpu.html#opengl-for-steamos-game-mode-and-desktop))||Linux guests on the HD Audio controller were silent when their DMA position buffer was above 4 GB of guest memory: writing the lower address register dropped the upper half
Correctness fixes|ioapic-restore-apic-routes|Planned for upstream ([details](virtio-gpu.html#linux-hosts))||Linux hosts (KVM): a guest froze after its saved state was restored, because KVM no longer reported the end of level triggered interrupts (disk, network, ACPI) to the I/O APIC
Correctness fixes|nem-linux-reset-mp-state|Planned for upstream ([details](virtio-gpu.html#linux-hosts))||Linux hosts (KVM): resetting a VM whose CPUs were busy crashed it or left it without a running CPU, because KVM kept the run state of the CPUs across the reset
Correctness fixes|nem-linux-timer-wakeup|Planned for upstream ([details](building.html#building-on-a-linux-host))||Linux hosts (KVM): Windows guests ran with their clock at a fraction of real time, Setup stalled and resets crawled, because the timer EMT was not woken from KVM when a timer came due and could lose the wake-up altogether
Correctness fixes|nem-linux-lowprio-rr|Planned for upstream ([details](building.html#building-on-a-linux-host))||Linux hosts (KVM): Windows on the NVMe controller of a BIOS VM hung at boot in an interrupt storm, because KVM sent every lowest priority interrupt of a pin to the same CPU; the CPU is now picked in turn
Correctness fixes|nem-linux-reset-apic-routes|Planned for upstream ([details](building.html#building-on-a-linux-host))|nem-linux-lowprio-rr|Linux hosts (KVM): the same storm came back after a VM reset or a reboot from within Windows, because the routes of the previous boot were kept and the CPUs were never picked in turn again; the routes are now cleared on reset
Correctness fixes|717-pgm-rom-write-offset|Planned for upstream (targets issue [#717](https://github.com/VirtualBox/virtualbox/issues/717), [details](building.html#building-on-a-linux-host))||A write to the RAM copy of a shadowed ROM added the offset into the page twice: after a saved state was restored, the next VM reset left the BIOS halted at the network boot ROM banner, the iPXE ROM having overwritten itself
Correctness fixes|nem-linux-rom-readonly|Planned for upstream ([details](building.html#building-on-a-linux-host))|717-pgm-rom-write-offset|Linux hosts (KVM): guests could overwrite their own ROMs (video BIOS, ACPI tables) and the change survived resets; ROMs are now mapped read-only so writes reach the ROM write handler
Correctness fixes|nem-linux-halted-extint|Planned for upstream ([details](building.html#building-on-a-linux-host))||Linux hosts (KVM): network booting a BIOS VM hung at the iPXE prompt, also with unmodified VirtualBox, because an interrupt given to KVM as already injected does not wake a halted vCPU; it is now queued with KVM_INTERRUPT
Correctness fixes|863-pgm-nem-no-balloon|[Open PR #1032](https://github.com/VirtualBox/virtualbox/pull/1032) (targets issue [#863](https://github.com/VirtualBox/virtualbox/issues/863), [details](building.html#building-on-a-linux-host))||Memory ballooning is refused when guest memory is plain host memory (KVM, NEM): it was accepted, and deflating the balloon ended in a guru meditation
Correctness fixes|nem-linux-tsc-query-nowait|Planned for upstream ([details](building.html#building-on-a-linux-host))||Linux hosts (KVM): reading the CPU clock of another running vCPU waited until that one left KVM, so debugvm info clocks took seconds and could hang the VM; the calling thread now uses its own
Correctness fixes|nem-linux-ssm-load-done|local for now ([details](building.html#building-on-a-linux-host))|nem-linux-kvm-hyperv|Linux hosts (KVM): a state saved by an earlier build did not resume (only the first CPU was started again) since the nem-lnx unit got load callbacks; the load-done work is now a unit of its own
Correctness fixes|nem-linux-tsc-deadline-state|local for now ([details](building.html#building-on-a-linux-host))|nem-linux-ssm-load-done|NEM/linux saved states with the TSC deadline timer: they failed to load on AMD hosts (CPU check), and saving a restored VM before resuming it lost the pending timer. Found by code review. Other hosts keep the CPU check
Correctness fixes|nem-kvm-state-load-elsewhere|Planned for upstream ([details](building.html#building-on-a-linux-host))||Saved states made with the Linux KVM backend skip its KVM-only data on other x86 hosts instead of being refused for it; a state of a guest using the TSC-deadline timer, which would load and then hang, is refused with instructions
Correctness fixes|nem-linux-exit-stats|local for now||Linux hosts (KVM): the I/O APIC EOI and Hyper-V exits are counted (an interrupt storm showed up as exits of no known kind)
Storage and boot|bios-nvme-boot|Planned for upstream ([storage page](storage.html#1-booting-from-nvme-with-the-bios-firmware))
Storage and boot|nvme-windows-no-cmb|Planned for upstream ([storage page](storage.html#4-windows-guests-on-an-nvme-controller))
Storage and boot|nvme-cq-phase-tag|Planned for upstream||The NVMe controller now keeps the phase tag of its completion queues as the NVMe spec says, instead of inverting the one it finds in guest memory (wrong when the guest did not zero the queue, as after a reset); also deasserts its interrupt pin on controller reset, and info nvme verbose shows the queues; on a line interrupt, Windows masking a vector that does not exist no longer masks the real one, which made its NVMe driver reset the controller
Storage and boot|pci-piix3-msi|Planned for upstream ([storage page](storage.html#5-message-signalled-interrupts-with-the-default-chipset))||The default PIIX3 chipset lets devices use MSI and MSI-X (it only offered their shared interrupt pin): Windows on NVMe reads 15 to 40 times faster with 16 requests in parallel, and the pin based interrupt storms are gone; states saved before it restore and reboot correctly
Storage and boot|nvme-windows-no-msix|Planned for upstream ([storage page](storage.html#5-message-signalled-interrupts-with-the-default-chipset))|nvme-windows-no-cmb|Windows guests on BIOS get the NVMe controller without MSI-X (their NVMe driver does not start with it), keeping plain MSI
Networking|nat-throughput|local: it changes the bundled libslirp, so it would go to libslirp first ([speed page](speed.html#7-nat-faster-uploads-from-the-guest))||Guest to host TCP over NAT is faster: libslirp writes the data of a burst of guest packets to the host connection in one call instead of one call per packet (on by default, DeferHostWrites=0 turns it off)
Networking|virtio-hwsim-wifi|local: experimental, may be offered later ([details](virtio-gpu.html#a-simulated-wi-fi-adapter))||A simulated Wi-Fi adapter for Linux guests (the virtio transport of mac80211_hwsim) that never finds a network, for guests that misbehave without a Wi-Fi adapter such as the first-time setup of SteamOS 3.8
Manager window (GUI)|gui-vm-list-size|local for now: may be offered later||The manager window can show the VM list in Large (default), Medium or Small rows (File > VM List Size), so that more VMs fit without scrolling
Graphics|virtio-gpu-device|local: large and experimental, may be offered later ([virtio-gpu page](virtio-gpu.html))|fa9e0292a23|A virtio-gpu graphics device: 2D display and Vulkan 3D (Venus) for Linux guests, with the EFI driver, API, GUI and VBoxManage support; a compute-only second GPU next to VMSVGA, a limit for the host GPU memory a guest can take, saved states while no Vulkan program runs, and a halt poll hint that makes LLM token generation 60-80% faster (see the virtio-gpu page)
Graphics|virtio-gpu-virgl|local: experimental, Windows hosts only so far ([virtio-gpu page](virtio-gpu.html#opengl-for-steamos-game-mode-and-desktop))||OpenGL (virgl) next to Vulkan on the virtio-gpu device, so guests that draw with OpenGL and composite with Vulkan work: stock SteamOS runs Game mode and the Plasma desktop (off by default, turned on with extra data)
Graphics|nem-linux-host-window|local: needed by the virtio-gpu device, which stays in this fork for now ([virtio-gpu page](virtio-gpu.html#linux-hosts))|virtio-gpu-device|Vulkan through virtio-gpu on Linux hosts: the KVM backend maps the host GPU memory into the guest, and the device finds the renderer library of the distribution
Graphics|vmsvga-dx11-gpu-select|Planned for upstream
Graphics|devvga-wide-scanline|Planned for upstream
Guest CPU model|cpum-isa-exts|Planned for upstream
Guest CPU model|cpum-intel-microarchs|Planned for upstream
macOS guests|macos-guest-types|local: unlikely to go upstream, macOS 26 is the last release for Intel ([macOS page](macos.html))|macos-cpum-hooks
macOS guests|macos-cpum-hooks|local: unlikely to go upstream, macOS 26 is the last release for Intel ([macOS page](macos.html))|macos-efi-apple-features
macOS guests|macos-smc-fixes|local: unlikely to go upstream, macOS 26 is the last release for Intel ([macOS page](macos.html))
macOS guests|macos-smc-diagnostics|local: unlikely to go upstream, macOS 26 is the last release for Intel ([macOS page](macos.html))|macos-smc-fixes
macOS guests|macos-efi-apple-features|local: unlikely to go upstream, macOS 26 is the last release for Intel ([macOS page](macos.html))|macos-smc-diagnostics
macOS guests|macos-efi-apple-loader|local: unlikely to go upstream, macOS 26 is the last release for Intel ([macOS page](macos.html))
macOS guests|macos-efi-appleprop-stubs|local: unlikely to go upstream, macOS 26 is the last release for Intel ([macOS page](macos.html))
macOS guests|efi-msvc-intrinsics|local: unlikely to go upstream, macOS 26 is the last release for Intel ([macOS page](macos.html))
Test tooling (VBoxBFE, the stand-alone front end used for testing)|vboxbfe-config-ctor-rc|local: only used to run the benchmarks and tests of this fork
Test tooling (VBoxBFE, the stand-alone front end used for testing)|vboxbfe-numcpus|local: only used to run the benchmarks and tests of this fork
Test tooling (VBoxBFE, the stand-alone front end used for testing)|vboxbfe-sdl-update-events|local: only used to run the benchmarks and tests of this fork
Test tooling (VBoxBFE, the stand-alone front end used for testing)|vboxbfe-update-clip|local: only used to run the benchmarks and tests of this fork
Test tooling (VBoxBFE, the stand-alone front end used for testing)|vboxbfe-vbva-display|local: only used to run the benchmarks and tests of this fork
Test tooling (VBoxBFE, the stand-alone front end used for testing)|vboxbfe-test-hook|local: only used to run the benchmarks and tests of this fork
'

# a local branch, else the one on the fork remote, else the argument itself (a commit)
resolve() {
    for r in "refs/heads/$1" "refs/remotes/fork/$1" "$1"; do
        git rev-parse --verify -q "$r^{commit}" > /dev/null && { echo "$r"; return; }
    done
}

{
    echo '---'
    echo 'layout: default'
    echo 'title: "All changes in this VirtualBox fork"'
    echo 'description: "Every feature branch in this VirtualBox fork, what it does and whether it is planned for upstream"'
    echo '---'
    echo
    echo '# All changes'
    echo
    echo "Generated from git by \`docs/_tools/gen-changes.sh\` against \`$BASE\`. One row per feature branch that is merged into the"
    echo 'integration branch. **Planned for upstream** means the change is written up as a stand-alone contribution that will be sent to VirtualBox; **local** means it stays'
    echo 'in this fork.'
    echo
    area=
    echo "$ROWS" | while IFS='|' read -r a b st par desc; do
        [ -z "$b" ] && continue
        ref=$(resolve "$b")
        if [ -z "$ref" ]; then
            echo "skipping $b: no such branch" >&2
            continue
        fi
        if [ "$a" != "$area" ]; then
            [ -n "$area" ] && echo
            echo "## $a"
            echo
            echo '| Branch | What it does | Status |'
            echo '|---|---|---|'
            area=$a
        fi
        base=$BASE
        [ -n "$par" ] && base=$(resolve "$par")
        # the first commit of the branch describes it best (a later one is often just the changelog line)
        subj=$(git log --reverse --no-merges --format=%s "$base..$ref" | head -1 | sed 's/, github:gh-[0-9A-Z]*$//; s/|/\\|/g')
        [ -n "$desc" ] && subj=$desc
        echo "| \`$b\` | $subj | $st |"
    done
} > "$OUT"
echo "wrote $OUT"
