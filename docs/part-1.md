# Part 1: Building the lab and the latency ladder

A 32-byte message now gets from one program to another in about one microsecond, on hardware that cost £177 plus a Raspberry Pi and an old workstation. Tuning the machine didn't make that typical message any faster. It cut the worst case for Onload and ef_vi by about 25 times, and it turned up a stall I still haven't explained.

This part covers the whole build: a GPS time server on a Raspberry Pi, two network cards in a workstation, and the ladder of measurements from the ordinary Linux kernel down to raw access to the card. I've kept the mistakes in, because most of what I learned came from them.

All latencies here are **one-way**: half the round trip, from one port of the Solarflare card, across a metre of copper, into the other port. The tuned numbers come from three runs of a million round trips per rung with [`bench/run-ladder.sh`](../bench/run-ladder.sh). The raw data, the summary and the system state are in [`results/2026-12-29_1753-tuned/`](../results/2026-12-29_1753-tuned/summary.md). The "before" numbers and the Turbo Boost comparison come from runs during the build.

## The lab

| Part | What it does here |
| --- | --- |
| Lenovo ThinkStation P310: Xeon E3-1245 v5 (4 cores, 3.5 GHz), 32 GB, Debian 13 | The one machine everything runs on, for now |
| Solarflare SFN8522-PLUS, 2 x 10G SFP+ | Trader side. In the slot wired straight to the CPU, at PCIe 3.0 x8 |
| Mellanox ConnectX-4 Lx (Dell CX4121C), 2 x 25G SFP28 | Exchange side. In a chipset slot at PCIe 3.0 x4, which is enough for two 10G ports |
| FS SFPP-PC01, 1 m direct-attach copper cable | The 10G link. For Part 1 it loops Solarflare port 0 to port 1 |
| Raspberry Pi 3B+, Uputronics GPS/RTC board, active antenna | Stratum-1 time server |

The Mellanox sits this part out. It comes in with the exchange in Part 3.

## The time server

Measuring one-way latency between two machines needs both to agree on the time, to well under a microsecond. Part 1 measures round trips on one machine, so it doesn't need that yet, but Part 2 does. I built the time source first.

### What a stratum is

NTP ranks clocks by **stratum**, the number of steps between a clock and the reference it gets its time from ([RFC 5905](https://www.rfc-editor.org/rfc/rfc5905)):

- **Stratum 0** is the reference clock itself: an atomic clock, a radio clock, or here the GPS receiver, whose time comes from the atomic clocks on the satellites. It isn't a computer on the network, and nothing can query it directly.
- **Stratum 1** is a computer wired straight to a stratum-0 source. That's the Pi: the GPS board sends it a pulse at the start of every second.
- **Stratum 2** syncs from a stratum 1 over the network. The lab machine will be stratum 2 once it takes its time from the Pi.

The scale runs to 15, and 16 means "not synchronised".

**Why the Pi can't be stratum 0.** Stratum 0 is the clock, and the Pi only measures it. The pulse reaches the Pi through a GPIO pin, the kernel timestamps it, and chrony steers the Pi's clock towards it. Each of those steps adds its own error, so anything that reads a clock is at least one step removed from it. Stratum counts steps, not accuracy: a stratum 1 with its antenna behind a window can be worse than a well-placed stratum 2.

### Fitting the GPS board, and getting it wrong twice

The board came with a card that said everything I needed:

![The card in the box: default baud rate 115200, mount supercap side up](img/part-1/gps-card.jpg)

*The card in the box: the baud rate is 115200, and the board goes supercap side up. I read it properly afterwards.*

**First attempt:** I fitted the board flipped over, hanging off the side of the Pi instead of sitting over it like a lid.

![First attempt: the board flipped over and sticking off the side of the Pi](img/part-1/gps-wrong-flipped.jpg)

*First attempt: flipped over and sticking off the side. It belongs over the Pi, components up.*

**Second attempt:** over the Pi, but upside down, with its bare side facing up. That mirrors the header, so the Pi's 3.3 V feeds the board's ground. The board got hot, the Pi reported undervoltage, and nothing appeared on the I2C bus.

![Second attempt: the board over the Pi but upside down](img/part-1/gps-wrong-upside-down.jpg)

*Second attempt: bare side up, USB-C at the wrong end. Upside down powers the board backwards.*

One check I relied on was useless: the corner holes. They are symmetric, so they line up whichever way round the board is.

**Proving the board survived.** Before trying again, I plugged the board straight into the workstation by USB-C. It came up as a u-blox M8 receiver (UBX-M8030, firmware SPG 3.01) on `/dev/ttyACM0`, got a 3D fix and stayed cool. The board was fine; my mounting wasn't.

**Third time right:** supercapacitors and the metal shield facing up, the USB-C socket at the same end as the Pi's USB ports. `vcgencmd get_throttled` returned `0x0` (no power problems), and `i2cdetect -y 1` showed the GPS at 42 and the real-time clock at 52. Swapping the header extender on the way bent a few of the Pi's pins, which straightened out with care.

![The board fitted correctly, components up, over the Pi](img/part-1/gps-right.jpg)

*Fitted correctly: components up, over the Pi, on its own bit of wood.*

Earlier, testing the Pi's pins on a breadboard, I had the ribbon cable on backwards too. The red stripe marks pin 1, and it belongs at the end with the Pi's LEDs:

![Ribbon cable on backwards: red stripe at the USB end](img/part-1/ribbon-reversed.jpg)

*The ribbon's red stripe at the wrong end. Turned round, every pin tested fine.*

### Serial, gpsd and chrony

The receiver talks at **115200 baud**, as the card said, and in **binary UBX**, not the text NMEA sentences most guides show. My first guess was 9600 baud, which gives noise. At the right speed it still looks like noise in a terminal, because it's binary. gpsd decodes it with `GPSD_OPTIONS="-n -s 115200"`. It also helps to plug in the antenna: for a while mine wasn't, and there was no fix to find.

chrony then takes two inputs. gpsd says which second it is, and the pulse-per-second line says exactly when that second starts ([`setup/timeserver/gps.conf`](../setup/timeserver/gps.conf)). Working, `chronyc sources` shows `#* PPS`, `chronyc tracking` shows stratum 1, and the Pi's clock sits within about a microsecond of GPS time.

### Inside versus outside

The antenna position made more difference than anything else on the Pi. These are the spread of the pulse timing, from `chronyc sourcestats`:

| Antenna position | Spread of the pulse timing |
| --- | --- |
| Inside, on the window sill | 527–572 ns |
| Outside | 180–279 ns |
| Outside, on aluminium foil | 185–194 ns |

![The active antenna at the window](img/part-1/antenna-window.jpg)

*The antenna at the window, before it went outside.*

Indoors, the glass and walls block and reflect the satellite signals, so each pulse wobbles more. Outside, the receiver sees more of the sky and the time dilution of precision (TDOP, how much the satellites' geometry magnifies timing errors) dropped to about 0.5. Foil under the antenna as a ground plane steadied it slightly, but gave no real gain.

Two smaller Pi gotchas:

- `nmcli radio wifi off` cut my SSH session, because I was connected over Wi-Fi. With Ethernet plugged in, `raspberrypi.local` found it again.
- My satellite-view script hung, because `gpspipe` streams forever and the script waited for the end. `gpspipe -w -x 5` collects five seconds and stops.

## The trading machine

### Choosing the slots

![The slot plan: Solarflare in slot 1, Mellanox in slot 3](img/part-1/slot-plan.jpg)

*Slot 1 is wired to the CPU; slot 3 is full length but only x4, through the chipset.*

The trading card goes in the CPU's slot, because a trip through the chipset adds latency. The Mellanox goes in slot 3: full length, but only four lanes wired, through the chipset. That gives it 31.5 Gb/s, enough for two 10G ports. `lspci` confirmed 8 GT/s x8 for the Solarflare and 8 GT/s x4 for the Mellanox.

### The card that wasn't unseated

From one photo I was sure the Solarflare wasn't in its slot: a row of gold contacts was plainly visible above it. Those turned out to be a separate set of contacts on a raised edge, which never go into the slot. The real connector sits under the card's label, down in the slot.

![The Solarflare fully seated: the visible contacts are on a raised edge](img/part-1/solarflare-seated.jpg)

*The visible gold contacts never go in the slot. The labels are blurred.*

`lspci` had the final word: 8 GT/s at full x8 width. Trust the link report over a photo.

### Firmware and licence

- AMD ships the Solarflare utilities (`sfupdate`, `sfboot`, `sfkey`) only as an RPM. On Debian, `alien` converts it to a package. The "NOKEY" warning it prints is harmless.
- `sfupdate` took the firmware from 8.5.0.1002 to 8.6.2.1000, the ultra-low-latency variant (`rx1 tx1` in `ethtool -i`). The driver's `mcdi nvram ... rc=-22` messages during the update are harmless.
- `sfboot boot-type=disabled` turned off the Solarflare's network-boot ROM. The Mellanox still shows its own (FlexBoot) at power-on, which is harmless. I left the Dell firmware on it alone.

![The Mellanox FlexBoot screen at power-on](img/part-1/flexboot.jpg)

*The Mellanox's network-boot screen. No need to press Ctrl-B; it carries on by itself.*

### Is it really a Plus?

The card came second-hand, and the Plus part matters. Solarflare cards carry activation keys, and the keys decide what the card will do. Per Solarflare's SFN8522 Quick Start Guide:

| Variant | Activation keys on the card |
| --- | --- |
| SFN8522 | None |
| SFN8522-Onload | UltraLowLatency, Onload, TCPDirect |
| SFN8522-Plus | UltraLowLatency, Onload, TCPDirect, PTP |

Without the right key, features quietly switch off rather than fail loudly. For example, the Linux `sfc` driver [checks the licence](https://lists.openwall.net/netdev/2018/01/25/150) before it timestamps outgoing packets in hardware, and turns that off if the key is missing. Hardware timestamps are what Part 2 and the tick-to-trade measurement depend on.

Two checks, before trusting the card:

1. **The serial number.** The number on the card's label should match the one in the card's own product data (`lspci -vv -s 01:00.0`, under "Vital Product Data"). Mine match, and the product data lists part number SFN8522 with a vendor field reading `Plus`. I'm not publishing the serial.
2. **The installed keys.** `sfkey`, run with Onload's driver loaded, lists `Installed keys: Plus`. According to [AMD's PTP guide](https://docs.amd.com/r/en-US/ug1602-ptp-user/Adapter-PTP-Key), a Plus key includes the PTP key.

So this card has everything the series needs: the ultra-low-latency firmware, Onload, and hardware timestamps for Part 2.

### Network setup

- **Namespaces.** With both ports in one machine, the kernel sees two local addresses and short-cuts the traffic internally. Moving port 1 into its own network namespace forces every packet onto the cable.
- **Quiet ports.** NetworkManager is told to leave the lab ports alone ([config](../setup/networkmanager/99-lab-unmanaged.conf)), so nothing else sends on them.
- **Onload's build** stopped on a missing `sys/capability.h`. Installing `libcap-dev`, `libmnl-dev`, `gawk` and `g++` fixed it. Onload also brings its own `sfc` driver, which renames the ports from `ens1f0np0` to `ens1f0`.

### What shutdown showed

Rebooting into the tuned setup, the console showed a wall of messages from earlier test runs:

![Console messages at shutdown: huge pages and steering tags](img/part-1/shutdown-messages.jpg)

*Earlier warnings, visible once the screen switched to text at shutdown.*

- **`unable to allocate huge page`**: Onload wants its packet buffers in 2 MB pages, so the CPU needs fewer address translations. None were reserved. [`setup/lab-up.sh`](../setup/lab-up.sh) now reserves 256.
- **`Failed to read steering tag (error -22)`**: Onload's latency profile asks the card for PCIe TLP processing hints (`EF_TPH_MODE=2` in the run logs). They let the card write each packet straight into the cache of the core that will read it. This platform doesn't support them, so the card carries on without.
- The shutdown itself waited 90 seconds for a test server still spinning in my desktop session. Stop the servers before rebooting.

## The ladder

Each rung takes a layer of software out of the path:

1. **Linux kernel, program sleeping.** Ordinary sockets. The program sleeps until the kernel wakes it with the next message.
2. **Linux kernel, program spinning.** Ordinary sockets, but the program keeps asking instead of sleeping, so it never waits to be woken.
3. **Onload.** The same unchanged program. Onload takes over its socket calls and talks to the card directly from user space.
4. **ef_vi.** The interface Onload is built on. The program sends and receives raw Ethernet frames, with no network stack at all.

I used `sfnt-pingpong` for the first three and `eflatency` for ef_vi. The payload is 32 bytes of UDP, with the client on core 3 and the server on core 2.

### The 4 ms trap

My first spinning runs took 4 ms per round trip, slower than sleeping. I blamed interrupts, then helper threads, then leftover processes. The real cause: `sfnt-pingpong` pins both ends to the same core by default, overriding `taskset`. Two programs spinning on one core take turns, one scheduler tick (4 ms at 250 Hz) at a time. `--affinity "3;2"` fixed it.

### The servers that wouldn't die

To save typing, I ran the test server in a `while true` loop in the background. When I lost track of the terminal, the loops lived on, holding the port: every new server failed with `Address already in use`, over and over. Since then, every server is one-shot: started for one run and stopped by its process ID. [`bench/run-ladder.sh`](../bench/run-ladder.sh) works that way.

## Before and after tuning

| One-way, 32 bytes | Median, before → after | 99th percentile, before → after | Max, before → after |
| --- | --- | --- | --- |
| Linux kernel, program sleeping | 9.05 → 9.0–9.7 µs | 16.8 → 9.8–11.9 µs | 3,262 → 253–256 µs |
| Linux kernel, program spinning | 6.10 → 6.0 µs | 19.8 → 7.0–7.5 µs | 261 → 248–264 µs |
| Onload | 1.36 → 1.35 µs | 3.21 → 2.26 µs | 154 → 4.4–6.5 µs |
| ef_vi | 0.99 → 0.99–1.01 µs | 2.93 → 1.94–1.99 µs | 137 → 5.3–5.7 µs |

"After" ranges are the lowest and highest of three runs. In the "before" ef_vi run the replies were empty frames and there were only 100,000 samples, which flatters its median by about 20 ns.

The tuning was:

- A second GRUB entry ([`setup/grub/make-lab-entry.sh`](../setup/grub/make-lab-entry.sh)) that isolates cores 2 and 3. It stops their timer tick, moves kernel callbacks off them, turns off HyperThreading and keeps the cores out of deep sleep. The normal desktop entry stays the default.
- [`setup/lab-up.sh`](../setup/lab-up.sh), which moves the cards' interrupts to CPU 0, fixes the clock governor at `performance`, reserves huge pages for Onload and switches Turbo Boost off.

## What the numbers say

**Tuning buys predictability, not speed.** No median moved, because the typical message is set by hardware: the card, PCIe and the cable. What changed is the worst case. Onload's slowest round trip in a million fell from 154 µs to 4.4–6.5 µs, and its spread (standard deviation) from 1,114 ns to 153 ns. In trading, the slow message during a burst is the one that costs money.

**The kernel path keeps a tail that tuning can't reach.** Both kernel rungs hit about 250 µs at their worst in every run, sleeping or spinning, while Onload and ef_vi never passed 7 µs. The kernel's receive work runs where the interrupts land: on CPU 0, next to the desktop. So a hiccup on the housekeeping cores reaches the kernel path, but not the bypass paths that never touch them. That is my best explanation so far, and Part 2 tests it.

**Turbo Boost makes results drift.** With it on, the clock speed depends on how warm the CPU is, and the 99th percentile wandered from run to run. These are from the build:

| ef_vi, one-way, 1M samples | Turbo on (7 runs) | Turbo off (4 runs) |
| --- | --- | --- |
| Median | 1.00 µs | 1.00 µs |
| 95th percentile | 1.16–1.19 µs | 1.17 µs |
| 99th percentile | 1.94–2.53 µs | 2.33–2.35 µs |
| Max | 5.5–7.7 µs | 5.4–6.9 µs |

The median didn't move when the clock dropped from up to 3.9 GHz to 3.5 GHz. The CPU's share of a one-microsecond trip is that small.

The published rerun, also with Turbo off, put the 99th percentile at 1.94–1.99 µs: three runs within 0.05 µs of each other, but 0.4 µs lower than in the build session, with an identical median. The 99th percentile sits on the edge of the slow group described below, so a small change in how often the stall hits moves it. While that stall exists, the share of slow round trips is the steadier yardstick.

**A trip across PCIe costs about 450 ns.** ef_vi can send in three ways. With DMA, the card fetches each packet from memory first. With PIO, the CPU writes the packet straight into the card. With Alternatives, the packet is already waiting in the card:

| ef_vi, one-way, three runs each | Alternatives | PIO | DMA |
| --- | --- | --- | --- |
| Min | 0.89 µs | 0.98 µs | 1.40 µs |
| Median | 0.99–1.01 µs | 1.02 µs | 1.44–1.45 µs |
| 99th percentile | 1.94–1.99 µs | 1.77 µs | 2.42–2.43 µs |

DMA's extra 445 ns at the median is that one fetch. Avoiding it is the whole point of the other two.

**Short runs mislead.** At 100,000 samples, a few slow round trips at the start of a run weigh ten times more than at a million. One lucky run also misled me into a theory that three runs then disproved. Every number is now at least a million samples and at least three runs.

## The stall I haven't found

In every send mode, 1.3 to 1.5% of ef_vi round trips are slow (more than 1.5 times the median), and the 99th percentile lands right inside that group. Saving every round-trip time ([`bench/slow_share.py`](../bench/slow_share.py)) showed how they arrive:

- **In pairs.** About half the slow round trips come straight after another slow one.
- **On a clock.** The pairs come about 345 µs apart, close to 2,900 times a second.
- **Not tied to message count.** The gap in round trips changes with the send mode, but the gap in time doesn't:

| Send mode | Typical round trip | Commonest gap between slow pairs | The same gap in time |
| --- | --- | --- | --- |
| Alternatives | 2.0 µs | 169–171 round trips | 345 µs |
| PIO | 2.04 µs | 165–166 round trips | 345–347 µs |
| DMA | 2.89 µs | 118–119 round trips | 347–348 µs |

Something stalls the path for about 5 µs, about 2,900 times a second, whatever the messages are doing. That is about 1.4% of the time, which matches the slow share. Then I ruled things out:

- **The operating system:** during a 20-second run ([`bench/irq_rates.py`](../bench/irq_rates.py)), core 3 received no interrupts at all and core 2 about one a second. Nothing on the machine fires at 2,900 a second.
- **The BIOS:** the CPU's counter of system management interrupts didn't move.
- **The CPU core:** a program spinning on core 3 and reading the CPU's clock for 10 seconds ([`bench/jitter.c`](../bench/jitter.c)) saw no stall longer than 1 µs.

That leaves the card, PCIe or memory, the parts that test never touches. One clue for later: a stall costs a PIO round trip about 1.7 µs and an Alternatives round trip about 2.7 µs. Finding it is where Part 2 starts.

## Reproduce it

The full setup is in [`setup/README.md`](../setup/README.md). After that, each session is:

```
grub-reboot 'Debian lab (cores 2-3 isolated)' && reboot
setup/lab-up.sh
make -C bench
bench/run-ladder.sh -l tuned
```

`run-ladder.sh` runs every rung three times, interleaved, and saves each tool's output and the raw ef_vi timings. It also records the system state: kernel options, firmware, clock settings and PCIe links. A Markdown summary goes in the same folder. Each server runs once per test and is stopped by its process ID, so nothing is left running.
