# Part 1: Building the lab and the latency ladder

A 32-byte message now gets from one program to another in about one microsecond, on hardware that cost £177 plus a Raspberry Pi and an old workstation. Tuning the machine didn't make that typical message any faster. It cut the worst case by 20 to 30 times, and it turned up a stall I still haven't explained.

All latencies here are **one-way**: half the round trip, from one port of the Solarflare card, across a metre of copper, into the other port. The numbers come from the runs I made while building the lab. The raw data from rerunning them with [`bench/run-ladder.sh`](../bench/run-ladder.sh) is in [`results/`](../results/).

## The lab

| Part | What it does here |
| --- | --- |
| Lenovo ThinkStation P310: Xeon E3-1245 v5 (4 cores, 3.5 GHz), 32 GB, Debian 13 | The one machine everything runs on, for now |
| Solarflare SFN8522-PLUS, 2 x 10G SFP+ | Trader side. In the slot wired straight to the CPU, at PCIe 3.0 x8 |
| Mellanox ConnectX-4 Lx (Dell CX4121C), 2 x 25G SFP28 | Exchange side. In a chipset slot at PCIe 3.0 x4, which is enough for two 10G ports |
| FS SFPP-PC01, 1 m direct-attach copper cable | The 10G link. For Part 1 it loops Solarflare port 0 to port 1 |
| Raspberry Pi 3B+, Uputronics GPS/RTC board, active antenna | Stratum-1 time server |

The Mellanox sits this part out. It comes in with the exchange in Part 3.

## Getting it working

The full steps are in [`setup/README.md`](../setup/README.md). The parts that mattered:

- **Slot choice.** The trading card goes in the CPU's slot, since a trip through the chipset adds latency. `lspci` confirmed 8 GT/s x8 for the Solarflare and 8 GT/s x4 for the Mellanox.
- **Firmware.** I updated the Solarflare from 8.5.0.1002 to 8.6.2.1000 and kept its ultra-low-latency variant. Its licence check (`sfkey`) shows the Plus key. Exactly what that key covers, hardware timestamps included, is one of the first questions in Part 2.
- **Namespaces.** With both ports in one machine, the kernel would see two local addresses and short-cut the traffic internally. Moving port 1 into its own network namespace forces every packet onto the cable.
- **Quiet ports.** NetworkManager is told to leave the lab ports alone, so nothing else sends on them.

## Time from GPS

The Raspberry Pi gets its time from GPS and serves it at stratum 1. chrony locks onto the receiver's pulse-per-second signal, which marks the start of each second. With the antenna outside, that pulse wanders by 180 to 279 ns, against 527 to 572 ns behind the window. Details are in [`setup/timeserver/`](../setup/timeserver/).

I mounted the GPS board wrongly twice before it worked. The second time it was upside down, which powers it backwards. It survived, but the README now says which way up it goes.

Part 1 doesn't use the Pi yet. It becomes the reference for hardware timestamps in Part 2.

## The ladder

Each rung takes a layer of software out of the path:

1. **Linux kernel, program sleeping.** Ordinary sockets. The program sleeps until the kernel wakes it with the next message.
2. **Linux kernel, program spinning.** Ordinary sockets, but the program keeps asking instead of sleeping, so it never waits to be woken.
3. **Onload.** The same unchanged program. Onload takes over its socket calls and talks to the card directly from user space.
4. **ef_vi.** The interface Onload is built on. The program sends and receives raw Ethernet frames, with no network stack at all.

I used `sfnt-pingpong` for the first three and `eflatency` for ef_vi. The payload is 32 bytes of UDP, with the client on core 3 and the server on core 2.

### The 4 ms trap

My first spinning runs took 4 ms per round trip, slower than sleeping. I blamed interrupts, then helper threads, then leftover processes. The real cause: `sfnt-pingpong` pins both ends to the same core by default, overriding `taskset`. Two programs spinning on one core take turns, one scheduler tick (4 ms at 250 Hz) at a time. `--affinity "3;2"` fixed it.

## Before and after tuning

| One-way, 32 bytes | Median, before → after | 99th percentile, before → after | Max, before → after |
| --- | --- | --- | --- |
| Linux kernel, program sleeping | 9.05 → 9.46 µs | 16.8 → 12.2 µs | 3,262 → 145 µs |
| Linux kernel, program spinning | 6.10 → 6.48 µs | 19.8 → 10.0 µs | 261 → 379 µs |
| Onload | 1.36 → 1.36 µs | 3.21 → 2.46 µs | 154 → 8.1 µs |
| ef_vi | 0.99 → 1.01 µs | 2.93 → 2.67 µs | 137 → 5.0 µs |

In the "before" ef_vi run the replies were empty frames, which flatters it by about 20 ns. Both ef_vi runs here took 100,000 samples with Turbo Boost still on; the later ones took a million.

The tuning was:

- A second GRUB entry ([`setup/grub/make-lab-entry.sh`](../setup/grub/make-lab-entry.sh)) that isolates cores 2 and 3. It stops their timer tick, moves kernel callbacks off them, turns off HyperThreading and keeps the cores out of deep sleep.
- [`setup/lab-up.sh`](../setup/lab-up.sh), which moves the cards' interrupts to CPU 0, fixes the clock governor at `performance`, reserves huge pages for Onload and switches Turbo Boost off.

## What the numbers say

**Tuning buys predictability, not speed.** No median moved, because the typical message is set by hardware: the card, PCIe and the cable. What changed is the worst case. Onload's slowest round trip in a million fell from 154 µs to 8 µs, and its spread (standard deviation) from 1,114 ns to 186 ns. In trading, the slow message during a burst is the one that costs money.

**`nohz_full` is a trade-off.** It stops the timer tick on a busy core, but every system call on that core then pays extra bookkeeping. The kernel path makes several system calls per round trip, and its medians got about 0.4 µs slower. Onload and ef_vi make none on the fast path, so they don't pay it.

**Turbo Boost makes results drift.** With it on, the clock speed depends on how warm the CPU is, and the 99th percentile wandered from run to run:

| ef_vi, one-way, 1M samples | Turbo on (7 runs) | Turbo off (4 runs) |
| --- | --- | --- |
| Median | 1.00 µs | 1.00 µs |
| 95th percentile | 1.16–1.19 µs | 1.17 µs |
| 99th percentile | 1.94–2.53 µs | 2.33–2.35 µs |
| Max | 5.5–7.7 µs | 5.4–6.9 µs |

The median didn't move when the clock dropped from up to 3.9 GHz to 3.5 GHz. The CPU's share of a one-microsecond trip is that small.

**A trip across PCIe costs about 450 ns.** ef_vi can send in three ways. With DMA, the card fetches each packet from memory first. With PIO, the CPU writes the packet straight into the card. With Alternatives, the packet is already waiting in the card:

| ef_vi, one-way, Turbo off | Alternatives | PIO | DMA |
| --- | --- | --- | --- |
| Min | 0.89 µs | 0.98 µs | 1.40 µs |
| Median | 1.00 µs | 1.02 µs | 1.45 µs |
| 95th percentile | 1.17 µs | 1.18 µs | 1.59 µs |

DMA's extra 450 ns is that one fetch. Avoiding it is the whole point of the other two.

**Short runs mislead.** At 100,000 samples, a few slow round trips at the start of a run weigh ten times more than at a million. One lucky run also misled me into a theory that three runs then disproved. Every number is now at least a million samples and at least three runs.

## The stall I haven't found

About 1.4% of ef_vi round trips are 2.6 µs slower than the rest, and the 99th percentile lands right inside that slow group. Saving every round-trip time ([`bench/slow_share.py`](../bench/slow_share.py)) showed how they arrive:

- In pairs: about half the slow round trips are followed straight away by another.
- On a clock: the pairs come about 345 µs apart, close to 2,900 times a second.
- Not tied to message count: no "every N messages" pattern, which rules out batch work like refilling a queue.

A stall of about 5 µs, 2,900 times a second, is about 1.4% of the time, which matches the slow share. Then I ruled things out:

- **The operating system:** during a 20-second run, cores 2 and 3 received no interrupts at all ([`bench/irq_rates.py`](../bench/irq_rates.py)). Nothing on the machine fires at 2,900 a second.
- **The BIOS:** the CPU's counter of system management interrupts didn't move.
- **The CPU core:** a program spinning on core 3, reading the CPU's clock for 10 seconds ([`bench/jitter.c`](../bench/jitter.c)), saw 3 stalls instead of about 29,000.

That leaves the card, PCIe or memory, the parts that test never touched. Finding it is where Part 2 starts.

## Reproduce it

```
grub-reboot 'Debian lab (cores 2-3 isolated)' && reboot
setup/lab-up.sh
make -C bench
bench/run-ladder.sh -l tuned
```

`run-ladder.sh` runs every rung three times, interleaved, and saves each tool's output and the raw ef_vi timings. It also records the system state: kernel options, firmware, clock settings and PCIe links. A Markdown summary goes in the same folder. Each server runs once per test and is stopped by its process ID, so nothing is left running.
