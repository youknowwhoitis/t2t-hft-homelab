# Results

One folder per session of `bench/run-ladder.sh`, named by date, time and label, for example `2026-12-30_1015-tuned/`.

| File | Contents |
| --- | --- |
| `system.txt` | The state the run happened in: kernel and its command line, isolated CPUs, governor, Turbo, huge pages, NIC drivers and firmware, PCIe links |
| `summary.md` | Median, 99th percentile, max and slow share per rung, plus every run |
| `<rung>.<run>.txt` | The client's output, exactly as printed |
| `<rung>.<run>.server.txt` | The server's output |
| `efvi-*.<run>.raw.txt.gz` | Every round-trip time from that ef_vi run, one per line, in ns |
| `efvi-*.<run>.yaml` | eflatency's own summary of that run |
| `irq_rates.txt`, `jitter.txt` | The noise checks |

Nothing here identifies the machine: `system.txt` leaves out MAC addresses, serial numbers and disk IDs, and `run-ladder.sh` scrubs the host name and any MAC-derived interface names (`wlx…`, `enx…`) from every output.

One known fault: `jitter.txt` in `2027-01-02_1233-screens-off/` shows a 336 µs stall that the tool caused itself, by touching fresh memory mid-measurement. `bench/jitter.c` was fixed straight after; see Part 2.
