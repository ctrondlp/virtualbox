---
layout: default
title: "VirtualBox speed on Hyper-V hosts"
description: "Measured speed fixes for VirtualBox on Windows hosts running Hyper-V: interrupts, timers, MSR and MMIO exits, disk I/O and NAT"
---

# Speed

Each item is one feature branch (see [all changes](changes.html)). The numbers are medians or ranges of repeated runs of
the same guest on the same host, with the change off and on. "Per second" figures are what a small guest benchmark
counts, so they show the cost of interrupts, halts and exits, not how fast a real application feels.

**Test set-up.** Windows 11 host, 24 cores, VirtualBox running on Hyper-V (NEM). Guests: Windows 10 and Linux, 8 virtual
CPUs. The development build ran without the VirtualBox kernel driver, which is how it runs on this PC with Hyper-V on.
Where the stock 7.2.20 release was measured as well it is said. Absolute numbers on a machine that uses the driver can
differ; the ratios are what to look at.

## 1. Interrupts and timers: keep the x2APIC and let Hyper-V deliver interrupts

*Branches:* `nem-win-x2apic`, `nem-hv-delivers-ints`, `726-nem-timer-kick`

Hyper-V's interface made VirtualBox turn off the x2APIC and inject every interrupt itself, one costly exit at a time.
These changes keep the x2APIC when the guest supports it, let Hyper-V deliver APIC and PIC interrupts, and add a timer
kick so a guest with a far-away timer deadline cannot stall on an idle CPU.

| Measurement (8 virtual CPUs, 3 rounds, medians) | Off | On |
|---|---|---|
| Linux: IPI ping-pong | 3.1k per second | **178k per second (57×)** |
| Linux: timer wake-ups | 17k per second | **68k per second** |
| Linux: timer lateness | 416 µs | **68 µs** |
| Windows 10: thread ping-pong | 26k per second | **35k per second (+32%)** |
| Windows 10: barrier | 14.5k per second | 17k per second (+17%, ranges overlap) |

Boot time and the Linux CPU self-checks (61 of 61) were unchanged, and no run in the 18 hit a guru meditation or a reset.
An early single-run measurement of an idle Ubuntu desktop guest showed 0.84 → 0.45 host cores, but a later three-round
measurement was inconclusive, so no idle CPU claim is made for these changes.

## 2. Halt polling

*Branch:* `vmm-halt-poll`

When a guest CPU halts, the emulation thread used to go straight to sleep and then had to be woken. It now polls for a
short, adaptive time first (grows when polling pays off, shrinks when it does not), and it turns itself off when the host
has fewer than twice as many cores as the guest has virtual CPUs.

| Measurement | Off | On |
|---|---|---|
| Linux 8 virtual CPUs, IPI ping-pong, median of 7 runs | 173k per second | **256k per second (+45%)**, hit rate 93–99% |
| Windows 10 8 virtual CPUs, 100 µs polling | 23.7–26.7k | **30.6–30.7k (+15–25%)** |
| Boot time (pinned 4-on-4 test) | 123 s | 93 s |

Cost: 0.5–0.8 extra host cores while the guest is busy; idle host CPU did not change. It applies where VirtualBox does the
halt itself, which is the case without the kernel driver.

## 3. Cheaper MSR exits

*Branch:* `nem-msr-exit-import`

Every guest write to a model-specific register (the x2APIC end-of-interrupt and IPI registers, 85–99% of Windows' exits)
imported all CPU state before handling it. Now only the registers a handler can need are imported, and end-of-interrupt
writes skip the exit-history optimisation that re-ran them through the instruction emulator.

| Measurement | Before | After |
|---|---|---|
| Linux, one RDMSR that exits | 16.8 µs | **8.5 µs** (2 virtual CPUs: 16.1 → 8.2 µs) |
| Windows 10 8 virtual CPUs, ping-pong, 5 runs | 35.6–44.3k per second | **47.4–49.8k per second** |
| The same, barrier | 7.4–8.4k | 8.3–9.0k |

The cost of an exiting MSR on the stock 7.2.20 release was measured at 15.4–16.4 µs, the same as the unmodified
development build, so the micro-benchmark carries over to official builds.

## 4. Paravirtual EOI for Linux guests

*Branch:* `gim-kvm-pv-eoi`

Offers Linux the KVM paravirtual end-of-interrupt, so the guest tells the host in memory that an interrupt was handled
instead of taking an exit.

* 93% of end-of-interrupt writes skip the exit (85–90k skipped per run).
* Memory exits per run: 294–302k → **197–206k**.
* Linux ping-pong a further **+40%** on top of halt polling.

## 5. Windows no longer throttles minimized VMs

*Branch:* `iprt-win-ecoqos-optout`

Windows puts a process whose window is minimized or covered into "efficiency mode", which moves its threads to the slow
cores and coarsens its timers. A VM running in the background was about **twice as slow** as the same VM in front. VM
processes now opt out of that throttling (the setting can be turned off again with an environment variable).

| Measurement | Throttled (before) | Opted out (after) |
|---|---|---|
| Stock 7.2.20, exiting MSR with the GUI minimized | 25–28.5 µs (15.4–16.4 µs when visible) | |
| Development build, same test | 32.7–33.0 µs | **16.5–16.6 µs** (same as visible) |
| Windows 10 minimized: ping-pong | 26.1–26.6k | **34.4–35.1k** |
| The same: barrier | 3.5–3.6k | **5.5k** |
| The same: timers per second (lateness) | 2.4–2.5k (2.7–2.9 ms) | **5.6–5.8k (0.9 ms)** |
| The same: boot time | 94–97 s | **86–87 s** |

## 6. High resolution waits

*Branch:* `iprt-win-highres-waits` (kept local, reason below)

Windows rounds a timed wait up to its timer tick (15.6 ms, or 1 ms), which stretches every short guest halt. VM processes
use high resolution waits instead. In the driverless set-up, idle host CPU went **1.1 → 0.5 cores** and the "timer
collapse" runs (wake-ups falling to 1.2–1.6k per second, 5–6 ms late) disappeared.

**Why it is not planned for upstream.** Every one of these numbers was measured without the VirtualBox kernel driver. With
the driver, which official Windows x64 builds always use, the system timer runs at about 1 ms and a halted virtual CPU waits
in the kernel, so the coarse waits this change fixes mostly do not occur. The change helps driverless builds like this one
and Windows on Arm hosts, a narrow group, and it adds a system call to every short wait in every VM process. Without a
measurement on an official build there is no case for it. The part that does matter there, Windows throttling minimized VMs,
is item 5 and is planned for upstream.

## 7. NAT: faster uploads from the guest

*Branch:* `nat-throughput` (kept local for now: it changes the libslirp code that VirtualBox bundles, so it would go to
libslirp first)

Sampling the VM process while a guest uploaded a file showed that the NAT thread was the limit: it was about 94% busy and
84% of its time was one host `send()` call per guest packet, roughly 7 µs each on Windows. libslirp writes the data of every
guest TCP packet to the host connection as soon as it arrives, and its own comment calls that write an optimisation, the
queued path being the normal one. The change skips the immediate write while more guest frames are already waiting
behind the current one (or for the segments of one large offloaded frame), so the queued data goes out in one call per
burst. A lone packet is still written at once, so small interactive messages are not delayed. It is on by default; setting
the NAT driver's `DeferHostWrites` value to 0 brings the old behavior back.

| Guest to host over NAT (e1000), 3 alternating rounds | Before | After |
|---|---|---|
| One connection, upload | 1.67 Gbit/s (1.64–1.72) | **2.09 Gbit/s (2.02–2.15)** |
| Eight parallel connections, upload | 0.8–1.5 Gbit/s | **4.5–4.6 Gbit/s** |
| Download (not changed by this) | 2.3–2.6 Gbit/s | 2.2–2.5 Gbit/s, within the noise |
| 300 MB of random data with odd write sizes | arrives identical | arrives identical (same hash) |
| Round trip of one byte, median | 87–91 µs | 88–89 µs |

A first run of the round-trip test showed about 30 µs more with the change. It turned out to come from the order of the
runs (the first boots of a series are slower either way), and a balanced repeat showed no difference.

Downloads are limited by something else: while the host sends to the guest, the NAT thread is mostly idle and the busy
thread is the virtual CPU running the guest's own receive path, so this change cannot help there.

## 8. Smaller changes that remove work

`nem-win-register-shadowing` skips exporting registers Hyper-V already holds, `nem-win-halt-partial-import` imports only
the minimal state when the guest halts, and `nem-win-gim-xcpt-narrowing` intercepts #UD and #GP only when needed. They
are on the [change list](changes.html); they were measured as part of the totals above, not on their own.

## 9. xAPIC guests: the APIC registers no longer queue on one lock

*Branches:* `em-apic-mmio-history` and `em-apic-mmio-fastpath`

A guest that uses the xAPIC (not the x2APIC) reaches the interrupt controller through memory: every end-of-interrupt,
inter-processor interrupt and timer write is an exit into VirtualBox. With several virtual CPUs they all do it at once,
and each exit took the page manager (PGM) lock several times, so the CPUs mostly waited for each other (in an 8 CPU macOS
guest, all 8 were seen blocked on that lock at the same moment). Two changes:

* The first keeps these accesses out of the exit history, which re-ran the next instructions in the emulator after each one.
* The second handles the common case directly: a plain 32-bit `mov` to or from a 16 byte aligned APIC register in 64-bit code
  goes straight to the APIC's own register code, without the instruction emulator and without the PGM lock. Everything else,
  in particular real mode and 32-bit guests, other instructions, single stepping and breakpoints, still goes through the
  emulator unchanged.

Measured with 8 virtual CPUs, xAPIC, the development build without the kernel driver:

| | Trunk | First change | Both changes |
|---|---|---|---|
| macOS Tahoe, time to the login screen | not reached in 190 s (2 of 2 runs) | 80–120 s (4 of 4) | **60–70 s** (2 of 2) |
| PGM lock contentions in 180 s | 42–43M | 3.8–9M | **0.15M** |
| Linux ping-pong, round trips per second | 3.2–5.1k (3 runs, one with soft lockups) | 18–102k (4 runs) | **84–140k** (5 runs) |
| Linux TLB-shootdown storm, 8 threads, unmaps per second | | 67k (2 runs) | **78k** (2 runs) |

The Linux timing on trunk is noisy, so read the last two columns against each other: ping-pong is about 1.3× (median 76k → 96k) and the
shootdown storm about 15% faster. With 4 or 3 threads the storm is unchanged. For comparison the same Linux guest in x2APIC
mode did 85k (268k on the integration branch), and all APIC accesses of the xAPIC runs took the direct path.

*What is not affected:* x2APIC guests, Windows guests (they use the Hyper-V register path), 32-bit and real-mode guests, and
hosts where Hyper-V emulates the local APIC. Single-CPU guests were checked afterwards for the whole integration branch,
not just this change: Linux with 1 and 2 virtual CPUs passes all 93 CPU checks in xAPIC and x2APIC mode, and Windows 10
with 1 and 2 virtual CPUs boots and shuts down cleanly (one run each; 1 CPU: ping-pong 899k per second and 684 timer
wakeups per second against 105 on trunk). The real-mode and 32-bit APIC test of the
Validation Kit (`bs3-apic-1`, two million accesses, all through the emulator) gives the same output line by line as trunk.

## 10. Device register accesses (MMIO) cost half as much

*Branches:* `nem-win-skip-pending-event` and `nem-win-mmio-fastpath`

Guest drivers reach the registers of their devices through memory (MMIO): disk and network controllers, virtio devices,
the xAPIC. Each such access exits into VirtualBox. On this host one cost about 10.4 µs against 4.7 µs for a port I/O exit,
although Hyper-V's own round trip is the same 4 µs for both; the rest was VirtualBox's handling. Most of it was one
register: every time VirtualBox fetched guest registers from Hyper-V it also read the pending event register, which only
Hyper-V's own APIC emulation uses, and that is off. Reading it took 2.5 µs on its own, every other register 0.06–0.13 µs.

* The first change reads that register only when Hyper-V emulates the APIC. Every register fetch gets cheaper: each MMIO
  exit the instruction emulator handles, each halt, and the xAPIC accesses of item 9.
* The second handles plain `mov` reads and writes of device memory in 64-bit code without the instruction emulator: it
  decodes the instruction from the bytes Hyper-V reports, fetches only the registers the instruction uses, checks that
  the address matches, and does the access the way the emulator would. Everything else still goes through the emulator,
  and `VBoxInternal/NEM/MmioFastPath` = 0 turns it off.

Measured with a Linux guest that times single reads and writes of the AHCI controller's registers and writes to port
0x80, each followed by a few hundred instructions without an exit (development build without the kernel driver):

| | Before | First change | Both changes |
|---|---|---|---|
| MMIO exit, integration branch, 2 CPUs (3 boots each) | 9.8–10.5 µs | 5.5–6.0 µs | **5.4–5.8 µs** |
| MMIO exit, trunk, 4 CPUs (3 boots each) | 14.2–15.9 µs | **10.2–11.8 µs** | |
| Port I/O exit (not changed) | 4.3–4.7 µs | 4.3–4.7 µs | 4.4–4.7 µs |
| Linux ping-pong, 4 CPUs, round trips per second | 181–238k (median 219k, 7 runs) | 219–254k (median 230k; one run 105k) | 224k, 264k |

The second change on its own is small once the first is in (about 0.4 µs, 6 %), so it stays in this fork for now.
Windows 10 on trunk with the first change: thread ping-pong, barrier crossings and timers the same or slightly better
(timers 5.3–5.9k → 6.06k per second). The Linux CPU checks pass unchanged.

*Open:* on the integration branch, but not on trunk, Windows 10's timer test (0.5 ms periodic timers on 8 threads) gets
fewer wakeups with these changes when Windows uses the RTC as its clock: 6.7k → 5.3–5.5k per second, because the 2048 Hz
RTC interrupt fires less often (about 2030 → 1720–1810 per second). Thread ping-pong and barrier crossings do not change.
The time is lost while the first virtual CPU sleeps between RTC ticks (spinning through the 488 µs period instead brings
the full tick rate back, but costs about 2.5 host cores, and a better estimate of how much the sleeps overshoot did not
help). With the Hyper-V synthetic timers of item 12, Windows no longer uses the RTC at all and its timers are better than
ever, so that is the way around it.

## 11. Disk and device I/O with several virtual CPUs: no more lock convoy

*Branch:* `pdm-critsect-r3-spin`

Random reads from a virtio-scsi disk got *slower* with more virtual CPUs: at a queue depth of 32, 31–33k I/O operations per
second with 2 CPUs, but 19k with 4 and 17k with 8. Sampling the threads of the VM process showed why: the virtual CPUs, the
four request queue workers of the disk controller and the asynchronous I/O thread were all waiting for the same lock, the
page manager's (PGM) lock. The workers take it for every read of guest memory (each virtio descriptor separately), the
virtual CPUs for every device register access. A thread that finds a VirtualBox critical section busy spun only 20
times before going to sleep, so with many short holds every hand-over cost a thread wake-up and the threads formed a convoy.
Spinning 256 times, the same as VirtualBox already does in ring-0, removes it:

| Linux guest, random 4 KiB reads from a virtio-scsi disk | Before | After |
|---|---|---|
| Queue depth 32, 4 CPUs (2 runs) | 18.8k, 19.7k per second | **99.4k, 96.8k** (5×) |
| Queue depth 32, 8 CPUs | 16.5k, 16.8k | **85.2k, 89.0k** (5×) |
| Queue depth 8, 4 and 8 CPUs | 36–40k | 43–45k |
| Queue depth 1 | 7.3–7.8k | 7.2–8.0k (not changed) |
| Linux timers, 8 CPUs (50 µs sleeps on every CPU) | 60–62k per second, **80–83 µs late** | **110–114k, 20–23 µs late** |

Linux with 4 CPUs (timers, ping-pong), device register exits and Windows 10 (ping-pong, barrier, timers) are unchanged; the
CPU checks pass. Spinning 1024 times was no better than 256. Other devices that use guest memory from their own threads
(NVMe, AHCI, network cards) take the same lock and probably gain too, but were not measured.

## 12. Windows guests: Hyper-V synthetic timers on multi-CPU VMs

*Branches:* `gim-hv-stimer-smp` and `tm-poke-timer-emt`

Without the Hyper-V synthetic timers Windows uses the RTC as its clock: about 33,000 port I/O exits per second on the first
virtual CPU in a timer heavy test. VirtualBox had the synthetic timers compiled out, because their messages could only be
delivered on single CPU VMs: all timer callbacks run on one virtual CPU, while a timer's message page and configuration
belong to the CPU that owns the timer. Now an expiry on another CPU is handed to the owning CPU (as KVM does it), which
delivers the message there. Also new: the timers are saved with the VM state (older saved states load as before), a reset
stops them, and a handful of smaller fixes. A second change lets these timers wake or poke the CPU that runs the timers
when another CPU re-arms one, otherwise it would only notice at its next exit (without it the timers ran 5.8 ms late).
That poke is only for timers that ask for it; poking for every timer cost Linux guests up to half their IPI rate.

It is off by default: `VBoxManage setextradata <vm> VBoxInternal/GIM/HyperV/SyntheticTimers 1` turns it on for a Windows VM.

| Windows 10, 8 CPUs (2 runs each) | RTC clock (before) | Synthetic timers |
|---|---|---|
| Timer test, wakeups per second | 5.9k, 5.7k | **8.2k, 8.1k** |
| Timer test, how late | 845, 895 µs | **474, 491 µs** |
| Host CPU while the guest is idle | 0.29, 0.25 cores | **0.21, 0.12 cores** |
| Port I/O exits per second, first CPU | 33,549, 32,668 | **4, 7** |
| Thread ping-pong, barrier crossings | 137–138k, 14.4–14.8k | 134–141k, 13.5–14.7k (unchanged) |

Checked with the timers on: save and restore after logon and while the benchmark runs, a reset during boot, a saved
state of the previous build (it keeps its RTC clock), and 1 and 2 virtual CPUs; all ran their benchmark and shut down
normally. Not tested: Windows 11, the build with the kernel driver, and a debug build.

## 13. Linux hosts (KVM): guests no longer assume every CPU bug

*Branch:* `nem-linux-arch-caps`

On a Linux host the guest read 0 from IA32_ARCH_CAPABILITIES, the MSR in which a CPU says which speculative execution
bugs it does *not* have, so a Linux guest assumed all of them: page table isolation (PTI) and clearing the CPU buffers on
every kernel exit, on a host that has neither bug. At the same time it got no IBRS, IBPB, STIBP or SSBD, so it fell back on
retpolines and reported itself vulnerable to speculative store bypass and retbleed. The guest now gets the value KVM
supports, and the speculation control features with KVM handling their MSRs in the kernel (on by default for KVM,
`VBoxInternal/NEM/SpecCtrl` = 0 turns them off).

Fedora 45 guest with 4 virtual CPUs on a Fedora 45 host (Core i7-10750H):

| | Before | After | QEMU/KVM, same host and disk |
|---|---|---|---|
| Meltdown, MDS, L1TF | mitigated (PTI, buffer clearing) | not affected | not affected |
| Spectre v2, retbleed, store bypass | retpolines, vulnerable, vulnerable | enhanced IBRS, enhanced IBRS, SSBD | the same as after |
| Futex ping-pong between two virtual CPUs | about 137k per second | 145-230k per second | 200-235k per second |

The ping-pong result varied from boot to boot even with the virtual CPUs pinned to separate host cores (some pairs of
CPUs stayed near 145k); the cause was the guest driver bug in item 15. QEMU's numbers come from its default `-cpu host`, which also
offered the guest some paravirtual features VirtualBox did not have then (PV IPIs, PV TLB flush, TSC deadline timer; see
items 16 and 17).

## 14. Linux hosts (KVM): guest RAM in huge pages

*Branch:* `nem-linux-large-pages`

Guest RAM lived in 4 KiB host pages: VirtualBox only asks for transparent huge pages when the VM's large pages setting is
on, and it is off by default. With KVM they are now used by default (`VBoxInternal/NEM/LargePages` = 0 turns them off), so
KVM maps the RAM with 2 MB pages. Same host and guest, virtual CPUs pinned:

| | 4 KiB pages | Huge pages | QEMU/KVM |
|---|---|---|---|
| Dependent random reads over 2 GB, per access | 158-162 ns | **110-113 ns** | 111-114 ns |
| 4 KiB random disk reads, queue depth 32 | 16.6k per second | 17.9k per second | 18.7k per second |

Timers, ping-pong and the other disk results did not change.

## 15. Linux guests: one CPU no longer ticks 1000 times a second

*Branch:* `vmmdev-guest-heartbeat-off`

Every Linux guest loads the `vboxguest` driver that comes with the Linux kernel when the VirtualBox guest device is there.
That driver rearms its heartbeat timer with `mod_timer(&timer, msecs_to_jiffies(interval))`: the interval is taken as an
absolute time, which lies in the past once the guest is up, so the timer fires on every tick of one CPU, about 1000 times a
second, and sends the host a request each time. That CPU never stops its tick when idle. Which CPU it is changes from boot
to boot, which is why the ping-pong results above varied: every pair of CPUs that included it was about 30 % slower.

The guest device now refuses to turn on heartbeat checking unless `VBoxManage setextradata <vm>
VBoxInternal/Devices/VMMDev/0/Config/GuestHeartbeat 1` is set. The kernel driver and VirtualBox's own Guest Additions both
carry on without it; what is lost is the host's "guest seems to be unresponsive" log message. This affects Linux guests on
every host, not only on Linux; it was found and measured on KVM.

| Fedora 45 guest, 4 virtual CPUs pinned to separate host cores | Before | After |
|---|---|---|
| Timer interrupts on the busiest CPU while idle | about 1000 per second | 11-63 per second |
| Ping-pong between two CPUs, 4 boots x 4 pairs | 141-151k for pairs with the ticking CPU, 190-230k for the others | 176-278k for every pair |

Not tested: Windows guests with the Guest Additions installed, Linux guests with VirtualBox's own Guest Additions.

## 16. Linux hosts (KVM): the TSC-deadline timer

*Branch:* `nem-linux-tsc-deadline`

The KVM in-kernel APIC has the TSC-deadline mode of the local APIC timer, but the guest was never told (VirtualBox's own
APIC does not have it), so guests used the one-shot mode: each timer is an initial count, converted from the APIC bus
clock, written to the APIC. Guests now get TSC-deadline mode on KVM, where each timer is one MSR write that KVM handles in
the kernel (`VBoxInternal/NEM/TscDeadline` = 0 turns it off). The pending deadline is kept in saved states and set again
after a restore or resume, once the guest TSC has been put back.

| Fedora 45 guest, 4 virtual CPUs pinned, 3 boots each | One-shot | TSC deadline | QEMU/KVM |
|---|---|---|---|
| 50 µs sleeps on every CPU, wake-ups per second | 37.9-38.4k | **39.7-39.9k** | 39.4k |
| Average lateness of a wake-up | 54.0-55.6 µs | **50.1-50.7 µs** | 51.5 µs |

Ping-pong between CPUs did not change beyond its usual spread. Checked: save/restore and pause/resume with timers running on
every CPU, VM reset with busy CPUs, Windows 10 boot and clock.

## 17. Linux hosts (KVM): PV IPIs, steal time and PV TLB flush

*Branch:* `nem-linux-kvm-pv`

With the KVM paravirtualization interface (the default for Linux guests), the guest got the clock, PV EOI and PV unhalt.
KVM implements more of the interface in the kernel when its APIC is used, and QEMU offers it: an IPI hypercall that sends
an IPI to many CPUs with one exit, a sched-yield hypercall, and steal time, which tells the guest which virtual CPUs the host
has preempted. With steal time comes the PV TLB flush: the guest skips the flush IPI to a preempted virtual CPU and KVM
flushes before running it again, instead of the guest waiting for a CPU that is not running. These are now offered on KVM
(`VBoxInternal/NEM/KvmPvFeatures` = 0 turns them off). The steal-time area is kept in saved states, because the guest leaves
flushes to the host there, and is turned off on VM reset.

| Fedora 45 guest, 4 virtual CPUs pinned, 2 boots each | Off | On |
|---|---|---|
| Unmaps per second with 3 other CPUs in the same process (TLB shootdowns), idle host | 142-150k | 147-150k |
| The same with a busy loop on each host core the virtual CPUs run on | 2.9-5.9k | **55.6-59.3k** |

The gain is for hosts where the virtual CPUs compete with other work for host CPUs; on an idle host the numbers are the
same. The guest also sees its steal time in `top` and `/proc/stat` now.

## 18. Linux hosts (KVM): Windows guests get the Hyper-V interface again

*Branch:* `nem-linux-kvm-hyperv`

On KVM, VMs set up for the Hyper-V paravirtualization interface (the default for Windows) were switched to the Minimal
interface, because VirtualBox's own Hyper-V emulation is not wired up for KVM. Windows then read its performance counter from
an emulated device (about 7 µs per `QueryPerformanceCounter` call) and did everything with the APIC timer and IPIs.

KVM implements the Hyper-V interface in the kernel when its APIC is used, and QEMU uses it. The guest now gets that:
the reference TSC page and counter, the synthetic interrupt controller and timers (also in direct mode), the TLB flush
and IPI hypercalls, and relaxed timing. Left out are the parts KVM leaves to user space (VMBus messages, crash, reset
and debug registers) and the nested-virtualization features. AutoEOI is marked as deprecated so that KVM keeps the hardware
APIC virtualization on (`VBoxInternal/NEM/KvmHyperV` = 0 turns it all off). The reference clock follows the guest TSC,
so it stops while the VM is paused or saved, and the Hyper-V registers are kept in saved states and cleared on VM
reset.

| Windows 10 guest, 4 virtual CPUs pinned, 2 boots each | Minimal | Hyper-V from KVM |
|---|---|---|
| Idle VM, host CPU used | 44-51 % | **13 %** |
| Event ping-pong between two CPUs | 29-31k per second | **113-116k per second** |
| 1 ms high resolution timer, average lateness | 562-565 µs | **122-125 µs** |
| 100 µs high resolution timer, average lateness | 895 µs | 512-549 µs |
| `QueryPerformanceCounter` calls | 0.16 M per second | **49 M per second** |
| Freeing memory with 3 other CPUs of the process busy | 124-127k per second | 133-136k per second |

The first boot after switching it on was busy for a few minutes (Windows adapting to the new interface); the numbers are
from later boots. Checked: two save/restores (the performance counter only counted the time the guest ran, the clock kept
the right rate, timers stayed fast), pause/resume, VM resets and reboots from within Windows (these hung before
`nem-linux-reset-apic-routes`, with the Hyper-V interface on or off).

## Measured guidance (no code change)

For guests on this host, from a Debian 13 guest with 8 virtual CPUs:

* **Disk:** at 4 KiB random reads with a queue depth of 32, an NVMe controller reached about **48–51k IOPS**, virtio-SCSI
  33–40k and the default SATA (AHCI) 12–15k, and turning on the host I/O cache raised the small-request numbers a lot
  more. The details, and what the cache costs, are on the [storage page](storage.html#2-controller-type-and-the-host-io-cache).
* **NAT networking:** the virtio network card was no faster than the e1000, so the limit is the NAT engine (libslirp), not
  the card. Item 7 above removes the limit for uploads; downloads are limited by the guest.

## What did not help, and was dropped

Listed because "measured, no gain" is a result too.

* **Paravirtual IPI hypercall (Linux).** No difference in a TLB-shootdown benchmark (93–97k per second on and off): Linux
  already sends most IPIs to a single target, where no hypercall is used.
* **More precise 1 kHz timer kick.** Five of six rounds gave −49 to +63 ms of lateness against +20 to +61 ms; one lucky round
  gave +10 to +15 ms. Not worth the CPU it burns.
* **Hyper-V EOI assist for Windows.** With the current hints Windows ignored it (2.5M armed, none used). With the extra
  hint bit it was used 70% of the time and exits fell by 57%, but ping-pong did not improve and timers got worse
  (3.9k per second at 1.54 ms against 6.5k at 0.73 ms).
* **Letting Hyper-V emulate the APIC (`/NEM/HyperVApic`).** Fastest when first measured (178–196k ping-pong), but it still
  has about 20 unfinished code paths, so it stays off. Measured again on the current tree it lost: with 4 virtual CPUs
  Linux ping-pong was 65k and 94k against 187k and 172k with our own x2APIC, timer wakeups 36k against 56k per second,
  and timer lateness 63 against 22 µs (two runs each). The Hyper-V APIC offers no x2APIC, and it bypasses halt polling and
  the paravirtual EOI. So finishing it is not worth it.
* **Re-probing hot exits.** Merged, then reverted: no benefit.
* **Exit-free doorbells for virtio devices.** Hyper-V can signal an event for a guest write to a doorbell address instead of
  stopping the virtual CPU. Measured first: a virtio-scsi read costs about 1.6 device register exits, about 9 µs of virtual
  CPU time, against 126 µs per read at a queue depth of 1, so at most about 7 %; at higher depths the limit was the lock
  convoy of item 11, and after that fix the disk's request workers mostly wait for work. Not worth the size and the
  security exposure of the change for now. (NVMe would also need the shadow doorbell buffer first, as a doorbell write
  carries the new queue position, which the event loses.)
* **Moving VMSVGA's command buffer copy off the virtual CPU.** Measured first, so not done: in glmark2's terrain test a
  command buffer submit took about 20 µs, of which the device's own work was 1.5 µs; the rest is the four port exits
  (index and data register, twice) that the guest driver uses for each submit, at about 4.75 µs each.
* **A lock-free RAM range lookup in PGM.** The lockless lookup (`pgmPhysGetPageAndRangeExSlowLockless`) has a mistyped
  comparison, so it always falls back to taking the PGM lock. Fixing it took the fallbacks from 33 to 0, but the macOS login
  time (80 s) and the lock contentions (4.0M against 3.8M) did not change, so it was dropped. It could still be reported as a plain bug.
* **Hyper-V VP assist page fixes (Linux on the Hyper-V provider).** Disabling the page raised #GP, the MSR could not be read
  back and it was missing from the saved state. Fixed and tested (a Linux guest reading and writing the MSR: 24 failures
  before, none after; save/restore and old/new saved states checked; Windows 10 unchanged). Dropped because nothing
  uses the page contents, Windows only enables it, and Linux guests default to the KVM provider. Linux on the Hyper-V
  provider does not even boot today (page fault in the hypercall page), so nobody could hit the fixed case.
* **A `virtio-net` card instead of e1000:** no change, see above.
* **Idle host CPU for the interrupt changes:** the one measurement taken was inconclusive (the live ISO was still busy
  2.5 minutes after boot), so it is not claimed.
