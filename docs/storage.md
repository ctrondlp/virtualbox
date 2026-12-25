---
layout: default
title: "VirtualBox storage: NVMe boot and disk speed"
description: "BIOS boot from NVMe in VirtualBox, disk controller and host I/O cache measurements, virtio-SCSI saved states and Windows on NVMe"
---

# Storage

Four things: the legacy PC BIOS can now boot from an NVMe disk, how much the disk controller type and the host I/O cache
matter, a fix so that a running virtio-SCSI VM can be saved and restored, and a fix so that Windows can use the NVMe
controller of a BIOS VM at all. Each item is one feature branch (see
[all changes](changes.html)). Numbers come from repeated runs of the same guest on the same host, the way the
[speed page](speed.html) describes.

**Test set-up.** Windows 11 host, VirtualBox running on Hyper-V (NEM), a Debian 13 guest with 8 virtual CPUs and 4 GB, the
same virtual disk moved between controllers. The tests used `fio` in the guest with direct I/O on a 1 GiB file, so they show
the cost of the virtual controller and of the host, not the speed of a particular drive.

## 1. Booting from NVMe with the BIOS firmware

*Branch:* `bios-nvme-boot` (*Planned for upstream*)

The PC BIOS had drivers for IDE, SATA (AHCI) and SCSI, but none for NVMe. A BIOS virtual machine whose disk was on an NVMe
controller stopped with "Could not read from the boot medium", so NVMe needed EFI firmware. Now the BIOS has an NVMe
driver.

How it works: the NVMe device already offers a pair of I/O ports (an index and a data port) through which the whole
register file can be reached, the same trick the AHCI device uses, so the 16-bit BIOS code needs no memory-mapped access.
The driver sets up one admin and one I/O queue, shows each namespace to the rest of the BIOS as a SCSI disk and turns
the few commands the BIOS issues (identify, read capacity, read, write) into NVMe commands. Transfers of up to 127 sectors
use PRP lists. It adds about 3 KB to the BIOS ROM and uses about 25 KB of conventional memory, only when the VM has an NVMe
controller. A VM without one behaves exactly as before.

What was checked:

* Debian 13 boots to its desktop from an NVMe disk with the BIOS firmware.
* A small self-checking boot sector writes patterns with INT 13h and reads them back, with single sectors, buffers that are
  not page aligned, buffers that span pages and 126-sector transfers, which need PRP lists. All of them pass.
* Windows 10 loads its boot manager and loader through the driver. It then needs its own NVMe driver to start at boot,
  which a Windows installation that has never run on NVMe does not do, as with any move to a new storage controller.
  Windows had a second problem with the NVMe device itself, fixed in [item 4](#4-windows-guests-on-an-nvme-controller).
* The other controllers still boot with the new BIOS, and the boot times did not change.

Speed: the part of the boot between the BIOS handing over and the kernel starting (it includes the boot loader's menu
timeout) was about 0.4–0.6 s shorter than from SATA and about 0.35 s shorter than from virtio-SCSI, and very steady from
run to run. Total boot time to a working login did not change measurably, because the boot loader's reading is a small
part of it.

Limits: only 512-byte sectors, and the BIOS driver is only about booting. After the kernel starts it uses its own NVMe
driver.

## 2. Controller type and the host I/O cache

*No code change, a setting. Turning the host I/O cache on is a trade-off: a host crash or power loss can lose writes the guest thought were done (see "What you give up" below).*

4 KiB random reads, in operations per second (and the average latency of one read when the queue holds one request):

| Controller | Default (no host cache) queue of 1 | Default, queue of 32 | Host I/O cache on, queue of 1 | Host I/O cache on, queue of 32 |
|---|---|---|---|---|
| SATA (AHCI) | 5.3k (159 µs) | 15.0k | 8.7k (85 µs) | 15.8k |
| virtio-SCSI | 7.5k (115 µs) | 39.5k | 17.1k (43 µs) | 52.1k |
| NVMe | 9.1k (91 µs) | 48.2k | 15.1k (50 µs) | 55.2k |

* **The controller type matters a lot.** NVMe and virtio-SCSI are about 2.6–3.2 times faster than SATA with a deep queue.
  This is also why the BIOS can now boot from NVMe: a BIOS VM no longer has to use the slow controller to be bootable.
* **The host I/O cache is the other big lever.** SATA, NVMe and virtio-SCSI controllers default to no host I/O cache, so
  every guest I/O waits for the host drive. Measuring the NVMe device from the inside, the device's own code took about 10
  µs of each request and the wait for the host drive about 55 µs for a read and 27 µs for a write. Turning the cache on
  removed most of that wait: random reads with a queue of 1 went up by about 60% on NVMe and more than doubled on
  virtio-SCSI. Sequential reads of 128 KiB about doubled on all three.
* **What you give up.** A write the guest believes is done sits in host memory until the host writes it out, so a host
  crash or power loss can lose it. With the cache on VirtualBox also ignores the guest's flush requests by default (this
  is the upstream default), so even data the guest asked to have on disk can be lost that way. For real flushes set the
  [`IgnoreFlush`](https://www.virtualbox.org/manual/ch12.html#ts_ide-sata-flush) extra data value of each disk to 0; a
  4 KiB write followed by a flush then took about 350 µs instead of 82 µs on this PC (virtio-SCSI). A clean shutdown loses
  nothing.
  The read numbers above are best case, because the test file was already in the host's memory.

Turn the cache on for one controller with `VBoxManage storagectl <vm> --name <controller> --hostiocache on`.

Why the NVMe device code itself was not optimised: only about 10 µs of a request is its own code, the rest is the wait for
the host drive. A read-ahead in the BIOS driver could cut the boot by about another half second, but it would cost 32 KB
of conventional memory, so it was not done.

## 3. Saving and restoring a running virtio-SCSI VM

*Branch:* `virtio-core-restore-queue-select` (*Planned for upstream*)

A VM with a virtio-SCSI controller (or any other device built on the shared VirtIO code) could be saved while it was
running, but could not be started again afterwards: loading the state failed with a configuration mismatch and the VM
ended up in the "aborted-saved" state. The cause is in the VirtIO core. A guest may select any queue number below the
maximum of 24, and Linux leaves the selector one past its last queue after probing, but the loader insisted that the saved
selector be below the number of queues the device actually has. It now checks against the same limit that the code which
accepts the guest's writes uses.

Saving and restoring, measured on a 4 GB Linux guest, with the fix:

* **Save state, then start again:** takes about 4 s, and the guest continues where it was, with its uptime and its files
  intact.
* **A snapshot taken while the VM is briefly paused,** then restored later: about 4 s, and the guest is back exactly at
  the snapshot.
* **`VBoxManage snapshot take --live`** (a snapshot that keeps the VM running) is very slow on Hyper-V (NEM) hosts, and
  the guest nearly stops while it runs. Saving the state while the guest runs requires watching every page of guest memory
  for changes, and the Hyper-V back end can only do that by unmapping every page and mapping the pages back one at a time
  as the guest touches them (about 2,000 pages per second here, so minutes for 4 GB). The graphical front end and
  `VBoxManage snapshot take` without `--live` pause the VM for a few seconds instead and are not affected.

## 4. Windows guests on an NVMe controller

*Branch:* `nvme-windows-no-cmb` (*Planned for upstream*)

In a BIOS virtual machine the in-box Windows NVMe driver (`stornvme`) did not start on the VirtualBox NVMe controller. Device
Manager showed the controller with code 10, and a Windows VM whose system disk was on NVMe stopped with
INACCESSIBLE_BOOT_DEVICE. The driver gave up before it read a single controller register, which was visible in a
temporary trace of the device: Windows never touched it.

The cause is the combination of two regions the device offers: the I/O port pair that the BIOS uses to boot from NVMe, and
a 5 MB controller memory buffer. With either one removed the driver starts, reads the capabilities, creates its queues and
identifies the disk. Linux is not affected. The BIOS needs the I/O ports and nothing needs the buffer, so for a Windows
guest on BIOS firmware the VM configuration now leaves the buffer out (`CtrlMemBufSize` 0). Other guests and EFI VMs are
unchanged, which also keeps their saved states loadable, because the device compares the buffer size when it restores.

Measured in Windows 10 on a BIOS VM, the same disk once on SATA and once on NVMe (one run each, host I/O cache on, 1 GiB file
read and written unbuffered from inside the guest):

| | SATA | NVMe |
|---|---|---|
| 4 KiB random reads, queue of 1 | 8.2k per second (122 µs) | 11.3k per second (88 µs) |
| 4 KiB random writes, queue of 1 | 8.0k per second (126 µs) | 11.5k per second (87 µs) |
| Sequential read | 1530 MB/s | 2302 MB/s |
| Sequential write | 1073 MB/s | 1127 MB/s |

To move an existing Windows install to NVMe it also needs its NVMe driver to start at boot. Stock Windows sets the driver to
start on demand and ships an override value, so from an elevated prompt inside the guest, before moving the disk:

    reg add HKLM\SYSTEM\CurrentControlSet\Services\stornvme /v Start /t REG_DWORD /d 0 /f
    reg delete HKLM\SYSTEM\CurrentControlSet\Services\stornvme\StartOverride /v 0 /f

Then shut the VM down completely (not a hybrid shutdown with Fast Startup) and attach the disk to an NVMe controller. If a
boot fails once, Windows marks the next boot for repair and goes to its recovery screen, so fix the cause first.

What was not checked: Windows 11 guests, EFI firmware, and restoring a saved state of a Windows BIOS VM that already had an
NVMe controller (it will not load, because the buffer size changed; that controller did not work before). The measured
configuration was set through extra data (`VBoxInternal/Devices/nvme/0/Config/CtrlMemBufSize` = 0); that the VM
configuration code writes the same setting by itself was checked later on a Windows host.

## 5. Message signalled interrupts with the default chipset

*Branches:* `pci-piix3-msi`, `nvme-windows-no-msix`

The PCI bus of the PIIX3 chipset, the default for new VMs, did not support MSI. Every device that offers it (NVMe, AHCI,
virtio, HD Audio) fell back to its shared, level triggered interrupt pin in a PIIX3 VM; only the ICH9 chipset let them
use MSI. On that pin an NVMe controller has one interrupt for all its queues, each interrupt costs an extra exit for the
end of interrupt, and the pin is what the Windows NVMe hangs on Linux hosts came from. The PIIX3 bus now lets devices use
MSI and MSI-X too (with an I/O APIC; `VBoxInternal/Devices/pci/0/Config/MsiSupported` = 0 turns it off). A saved state
from before keeps its PCI configuration without the capabilities, so such a guest carries on with the pin until it is
powered off. At first the restore left the capability list of such a guest broken, and after the next reset the BIOS did
not find a SATA disk any more; that is fixed (tested with SATA and NVMe states).

**NVMe on the pin.** Without MSI, the Windows 10 NVMe driver masks and unmasks an interrupt vector that does not exist. The
controller applied that to its only real vector, and sometimes no unmask followed: the driver then reset the controller
(`stornvme` event 129), in 9 of 9 boots of this fork's build and 1 of 3 boots of unmodified VirtualBox on a Windows host.
The controller now only lowers the interrupt line for such a mask (branch `nvme-cq-phase-tag`): no reset in 5 boots, 2
rounds of save, restore and reset, and the later checks through `VBoxManage`.

The Windows NVMe driver does not start on a BIOS VM's NVMe controller when it also offers MSI-X: the table needs one more
memory region, which runs into the same driver problem as the controller memory buffer above, and Windows stops with
INACCESSIBLE_BOOT_DEVICE (this also happened with the ICH9 chipset). Plain MSI works, so for Windows guests on BIOS the
NVMe controller now leaves out MSI-X as well as the buffer.

| Windows 10 guest, system disk on NVMe, 4 KiB random reads, Linux host (KVM) | Pin interrupt | MSI |
|---|---|---|
| One request at a time | 11-12k per second | 13-19k per second |
| 16 requests in parallel | 2.1-5.7k per second | **75-94k per second** |
| End of interrupt exits during the test | about one per request | almost none |

With the shared pin more parallel requests made the disk slower; with MSI it scales. Checked with Windows 10 (boot, VM
resets, reboots from within Windows, save/restore, pause/resume) and Fedora 45 (boot, save/restore, resets), and Windows 10
again on a Windows host. Not checked: EFI firmware, and older guests that may not handle MSI well (turn it off with the
setting above).

## 6. Guest flushes on Windows hosts

With the host I/O cache off, VirtualBox logs that guest flushes are passed to the disk, but on Windows the asynchronous
flush was not implemented: the guest was told the flush was done and nothing was flushed. The flush now runs on a separate
thread once the disk's earlier requests have finished, and a failure reaches the guest as an I/O error (branch
`pdm-flush-sync-fallback`). While testing this, requests for *other* disks of the VM turned out to wait for a running
flush, on Linux hosts too; the I/O thread is now woken for them.

| Random reads per second on a second disk while the first one is flushed, with 50 ms added to every flush for the test | Reads per second |
|---|---|
| Without waking the I/O thread | 38 |
| With it | 5,636 |
| First disk idle | 5,659 |

Real flushing has a price: reads on the disk being flushed drop by a third to a half while flushes run continuously, and a
single read on another disk sometimes took as long as a slow flush (up to about 200 ms); why is not known. Measured with
a Linux guest on a Windows 11 host and on Linux. Not tested: Windows guests, macOS, Solaris and FreeBSD hosts, and saving
a VM during a flush. With the host I/O cache **on**, flushes are still ignored by default, see
[above](#2-controller-type-and-the-host-io-cache).
