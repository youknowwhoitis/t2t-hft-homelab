# t2t-hft-homelab

A low-latency trading lab at home, built to measure **tick-to-trade** the way trading firms do: from a market-data packet arriving at the network card to the order it triggers leaving it, timestamped on the wire.

So far, a 32-byte message gets from one program to another in about a microsecond, one way, over a metre of copper:

| One-way, 32-byte UDP, tuned, screens off | Median | 99th percentile | Max |
| --- | --- | --- | --- |
| Linux kernel, program sleeping | 9.0–9.6 µs | 9.4–10.1 µs | 248–252 µs |
| Linux kernel, program spinning | 6.0 µs | 6.6–7.0 µs | 245–248 µs |
| Onload (kernel bypass, ordinary sockets) | 1.34–1.35 µs | 1.54 µs | 1.9–8.3 µs |
| ef_vi (raw access to the card) | 0.99 µs | 1.19 µs | 1.5–8.4 µs |

Ranges are the lowest and highest of three runs of a million round trips each. Raw data and system state: [`results/2027-01-02_1233-screens-off/`](results/2027-01-02_1233-screens-off/summary.md).

How these were measured, and what tuning changed, is in [Part 1](docs/part-1.md). Switching the screens off took ef_vi's 99th percentile from about 2 µs to 1.2 µs, and why is in [Part 2](docs/part-2.md). The rare 8 µs maximums are still unexplained.

## The series

| Part | Topic | Status |
| --- | --- | --- |
| 1 | [Building the lab and the latency ladder](docs/part-1.md) | Done |
| 2 | [Hunting a 5 µs stall that Linux can't see](docs/part-2.md), and hardware timestamps | In progress |
| 3 | The exchange: Nasdaq TotalView-ITCH 5.0 replayed over UDP multicast, a matching engine and FIX order entry | Planned |
| 4 | The trader: a simple market maker, built with kernel sockets, Onload and ef_vi | Planned |
| 5 | Tick-to-trade measured on the wire, and watching the tail | Planned |

## Hardware

| Part | Role |
| --- | --- |
| Lenovo ThinkStation P310: Xeon E3-1245 v5, 32 GB, Debian 13 | The one machine everything runs on, for now |
| Solarflare SFN8522-PLUS, 2 x 10G SFP+ | Trader side, in the slot wired to the CPU (PCIe 3.0 x8) |
| Mellanox ConnectX-4 Lx (Dell CX4121C), 2 x 25G SFP28 | Exchange side, in a chipset slot (PCIe 3.0 x4) |
| FS SFPP-PC01, 1 m direct-attach copper cable | The 10G link |
| Raspberry Pi 3B+, Uputronics GPS/RTC board, active antenna | Stratum-1 time server |

## What's here

```
docs/       one write-up per part
setup/      lab-up.sh, the isolated-core boot entry, NetworkManager and time-server config
bench/      run-ladder.sh and the tools it uses: jitter.c, memstall.c, irq_rates.py, slow_share.py, summarise.py
results/    raw data from each run, with the system state it ran under
```

To reproduce Part 1, follow [`setup/README.md`](setup/README.md), then:

```
grub-reboot 'Debian lab (cores 2-3 isolated)' && reboot
setup/lab-up.sh
make -C bench
bench/run-ladder.sh -l tuned
```

## Ground rules

- Every result is stored with its exact command, kernel command line, firmware versions and clock settings.
- Raw timings are published, not just summaries, so the numbers can be re-checked.
- At least a million samples and at least three runs before any conclusion. Median, 99th percentile and max, never only the average.
- Onload, ef_vi and sfnettest are linked to their upstream projects, not copied in.
- Nothing that locates my home: no GPS positions, MAC addresses or serial numbers.

## How this was made

No vibe coding or AI slop. AI helped with troubleshooting, wrote some of the helper scripts in `setup/` and `bench/` (which I've read and run myself), made the charts and polished the writing. The hardware, the builds and every measurement are mine.

## Licence

[MIT](LICENSE).
