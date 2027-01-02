# Part 1: Building the lab and the latency ladder

This part covers the build: a GPS time server on a Raspberry Pi, two network cards in an old workstation, and the first latency measurements. I've kept the mistakes in, because that's where I learned the most. Every number is one-way (half the round trip), and the raw data is in [`results/2026-12-29_1753-tuned/`](../results/2026-12-29_1753-tuned/summary.md).

## What not to do

The short version first, each one explained further down.

1. **Don't fit the GPS board without reading the card in the box.** Supercapacitors face up and the USB-C socket goes at the Pi's USB end. Lining up the corner holes proves nothing. [Why](#fitting-the-gps-board-and-getting-it-wrong-twice)
2. **Don't expect readable text from the GPS serial port.** It runs at 115200 baud and speaks binary; leave the decoding to gpsd. [Why](#serial-gpsd-and-chrony)
3. **Don't leave the antenna behind a window.** Outside, the pulse timing was more than twice as steady. [Why](#inside-versus-outside)
4. **Don't put the trading card in a chipset slot.** Use the slot wired to the CPU. [Why](#choosing-the-slots)
5. **Don't trust a second-hand "Plus" card until `sfkey` says so.** A missing key switches features off without an error. [Why](#is-it-really-a-plus)
6. **Don't test two ports of one machine in the same network namespace.** The traffic never leaves the machine. [Why](#network-setup)
7. **Don't rely on `taskset` with `sfnt-pingpong`.** Its own default pins both ends to one core; use `--affinity`. [Why](#the-4-ms-trap)
8. **Don't run test servers in a background loop.** Forgotten loops hold the port. Run each server once and stop it by its process ID. [Why](#the-servers-that-wouldnt-die)
9. **Don't trust one short run, or a run with Turbo Boost on.** Take a million samples, three runs, Turbo off. [Why](#what-the-numbers-say)

## The lab

| Part | What it does here |
| --- | --- |
| Lenovo ThinkStation P310: Xeon E3-1245 v5 (4 cores, 3.5 GHz), 32 GB, Debian 13 | Everything runs on it, for now |
| Solarflare SFN8522-PLUS, 2 x 10G SFP+ | Trader side, in the slot wired to the CPU (PCIe 3.0 x8) |
| Mellanox ConnectX-4 Lx (Dell CX4121C), 2 x 25G SFP28 | Exchange side, in a chipset slot (PCIe 3.0 x4) |
| FS SFPP-PC01, 1 m direct-attach copper cable | The 10G link. In Part 1 it loops Solarflare port 0 to port 1 |
| Raspberry Pi 3B+, Uputronics GPS/RTC board, active antenna | Stratum-1 time server |

The Mellanox sits this part out. It joins with the exchange in Part 3.

## The time server

I built the time server first, even though Part 1 doesn't need it yet. Round trips on one machine only need one clock, but measuring one way across a wire in Part 2 needs two clocks that agree to well under a microsecond.

### What a stratum is

A stratum is how many steps a clock is from its reference ([RFC 5905](https://www.rfc-editor.org/rfc/rfc5905)). Stratum 0 is the reference itself, here the GPS receiver fed by the atomic clocks on the satellites; stratum 1 is wired straight to it (the Pi); and stratum 2 gets its time from a stratum 1 over the network (the lab machine, later on). The Pi can't be stratum 0 because it only measures the clock: the pulse comes in through a GPIO pin, the kernel timestamps it and chrony steers the clock, and every step adds a bit of error.

### Fitting the GPS board, and getting it wrong twice

The card in the box told me everything I needed, I just read it properly after fitting the board wrong twice. Upside down, the Pi's 3.3 V goes into the board's ground, so it got hot, the Pi complained about undervoltage and nothing showed up on I2C. Before the third try I plugged it into the workstation over USB-C, and it came up as a u-blox M8 with a 3D fix (at least four satellites, enough to work out latitude, longitude and altitude), so the board had survived.

![The card in the box: default baud rate 115200, mount supercap side up](img/part-1/gps-card.jpg)

*The card in the box: 115200 baud, supercaps side up.*

![First attempt: the board flipped over and sticking off the side of the Pi](img/part-1/gps-wrong-flipped.jpg)

*Attempt 1: flipped over and hanging off the side of the Pi.*

![Second attempt: the board over the Pi but upside down](img/part-1/gps-wrong-upside-down.jpg)

*Attempt 2: over the Pi, but upside down. The corner holes line up either way, so they prove nothing.*

![The board fitted correctly, components up, over the Pi](img/part-1/gps-right.jpg)

*Attempt 3: supercaps up, USB-C at the Pi's USB end. `vcgencmd get_throttled` showed `0x0`, and `i2cdetect -y 1` found the GPS (42) and the clock chip (52).*

### Serial, gpsd and chrony

The receiver talks at 115200 baud in binary, so even at the right speed it looks like gibberish in a terminal, and for a while I didn't even have the antenna plugged in. gpsd decodes it and says which second it is, the pulse says exactly when that second starts, and chrony puts the two together ([config](../setup/timeserver/)). The result is `#* PPS` in `chronyc sources`, stratum 1, and a clock within about a microsecond of GPS time.

### Inside versus outside

| Antenna position | Spread of the pulse timing |
| --- | --- |
| Inside, on the window sill | 527–572 ns |
| Outside | 180–279 ns |
| Outside, on aluminium foil | 185–194 ns |

![The active antenna at the window](img/part-1/antenna-window.jpg)

*The antenna on the window sill, before it went outside.*

Indoors, the glass and walls block and bounce the satellite signals, and moving the antenna outside more than halved the spread. The aluminium foil steadied it a little bit but gave no real gain.

## The trading machine

### Choosing the slots

![The slot plan: Solarflare in slot 1, Mellanox in slot 3](img/part-1/slot-plan.jpg)

*Slot 1 is wired to the CPU. Slot 3 is full length but only x4, through the chipset.*

The Solarflare goes in the slot wired to the CPU's own PCIe lanes. The other slots go through the chipset first, an extra hop that adds latency and shares its link with USB, storage and everything else. The Mellanox went in slot 3, which only has four lanes but that's still plenty for two 10G ports, and `lspci` confirmed x8 and x4.

### Firmware

Solarflare's tools (`sfupdate`, `sfboot`, `sfkey`) only come as an RPM, so on Debian I converted it with `alien` and ignored its harmless NOKEY warning. `sfupdate` then took the firmware from 8.5.0.1002 to 8.6.2.1000, the ultra-low-latency version.

### Is it really a Plus?

| Variant | Activation keys on the card |
| --- | --- |
| SFN8522 | None |
| SFN8522-Onload | UltraLowLatency, Onload, TCPDirect |
| SFN8522-Plus | UltraLowLatency, Onload, TCPDirect, PTP |

The card was second-hand, and the keys on it decide what it can do (table from Solarflare's SFN8522 Quick Start Guide). A missing key doesn't throw an error; the feature just switches off, and the Linux driver [checks the licence](https://lists.openwall.net/netdev/2018/01/25/150) before timestamping outgoing packets in hardware, which is exactly what Part 2 needs. So I checked the serial number on the label against the one the card reports (`lspci -vv`) and made sure `sfkey` lists `Plus`, which according to [AMD's guide](https://docs.amd.com/r/en-US/ug1602-ptp-user/Adapter-PTP-Key) includes the PTP key.

### Network setup

With both ports in one machine, Linux would deliver the traffic internally through the loopback interface (`lo`) without touching the cable, so port 1 lives in its own namespace and every packet has to cross the wire. NetworkManager is told to leave the lab ports alone ([config](../setup/networkmanager/99-lab-unmanaged.conf)). Onload's build failed on a missing `sys/capability.h` until I installed `libcap-dev`, `libmnl-dev`, `gawk` and `g++`, and once it's in, it renames the ports from `ens1f0np0` to `ens1f0`.

## The ladder

Each rung takes a layer of software out of the path:

1. **Kernel, program sleeping:** ordinary sockets, and the program sleeps until the next message wakes it.
2. **Kernel, program spinning:** ordinary sockets, but the program keeps checking instead of sleeping.
3. **Onload:** the same program, unchanged, but its network stack now runs inside it in user space and reads packets straight from the card.
4. **ef_vi:** what Onload is built on, with the program sending raw frames straight to the card.

I used `sfnt-pingpong` for the first three and `eflatency` for ef_vi, with 32-byte messages, the client on core 3 and the server on core 2.

### The 4 ms trap

My first spinning runs took 4 ms per round trip, slower than sleeping, and I spent a good while blaming interrupts. The real cause was the benchmark itself: by default it pins both ends to the same core, so the two spinning programs took turns, one scheduler tick (4 ms) at a time. Passing `--affinity "3;2"` fixed it.

### The servers that wouldn't die

To save typing, I ran the test server in a `while true` loop in the background, then lost track of it. The forgotten loops kept holding the port, so every new server failed with `Address already in use`. Now each server runs once and gets stopped by its process ID, which is how [`bench/run-ladder.sh`](../bench/run-ladder.sh) works.

## Before and after tuning

| One-way, 32 bytes | Median, before → after | 99th percentile, before → after | Max, before → after |
| --- | --- | --- | --- |
| Linux kernel, program sleeping | 9.05 → 9.0–9.7 µs | 16.8 → 9.8–11.9 µs | 3,262 → 253–256 µs |
| Linux kernel, program spinning | 6.10 → 6.0 µs | 19.8 → 7.0–7.5 µs | 261 → 248–264 µs |
| Onload | 1.36 → 1.35 µs | 3.21 → 2.26 µs | 154 → 4.4–6.5 µs |
| ef_vi | 0.99 → 0.99–1.01 µs | 2.93 → 1.94–1.99 µs | 137 → 5.3–5.7 µs |

"Before" comes from the build and "after" from the published rerun, as the lowest and highest of three runs of a million round trips each. The tuning is a second boot entry ([`make-lab-entry.sh`](../setup/grub/make-lab-entry.sh)) that keeps cores 2 and 3 free for the test (no timer tick, no HyperThreading, no deep sleep), plus [`lab-up.sh`](../setup/lab-up.sh), which moves the cards' interrupts to CPU 0, keeps the CPU at full speed, reserves huge pages for Onload and switches Turbo Boost off.

## What the numbers say

Tuning didn't make the typical message any faster, since the hardware sets that, but Onload's worst case dropped from 154 µs to 4.4–6.5 µs, and in trading it's the slow message that costs money. The kernel paths still hit about 250 µs at worst in every run, which I'll come back to later in the series. Turbo Boost made results drift between runs and single short runs mislead, so every number here is at least a million samples and three runs with Turbo off.

## What's next

One thing in this part didn't add up for me: about 1.4% of round trips are slow, because of a short stall that happens about 2,900 times a second and that the OS can't see. Pinpointing where it comes from is [Part 2](part-2.md).

## Reproduce it

The full setup is in [`setup/README.md`](../setup/README.md). After that, each session is:

```
grub-reboot 'Debian lab (cores 2-3 isolated)' && reboot
setup/lab-up.sh
make -C bench
bench/run-ladder.sh -l tuned
```
