# Benchmarks and tools

| File | What it does |
| --- | --- |
| [`run-ladder.sh`](run-ladder.sh) | Runs every rung of the ladder, saves all output and raw timings, and writes a summary |
| [`summarise.py`](summarise.py) | Turns a results folder into `summary.md`: median, 99th percentile, max and slow share per rung |
| [`slow_share.py`](slow_share.py) | Finds the slow group in raw round-trip times, and whether it follows a message count or a clock |
| [`irq_rates.py`](irq_rates.py) | Interrupts per second on each CPU over a short window |
| [`jitter.c`](jitter.c) | Spins on one core reading the CPU's clock, and reports every stall over 1 µs |
| [`memstall.c`](memstall.c) | The same, but every step reads from a buffer bigger than the caches, so stalls in the memory path show up too |

## run-ladder.sh

```
make -C bench                         # builds jitter and memstall, once
bench/run-ladder.sh                   # all rungs, 3 runs each
bench/run-ladder.sh -l turbo-on       # adds a label to the results folder
bench/run-ladder.sh -s efvi-alt -r 5  # one rung, 5 runs
```

It expects the lab boot entry and `setup/lab-up.sh`, with the cable from Solarflare port 0 to port 1. It finds `sfnt-pingpong` and `eflatency` in their usual build folders. If yours are elsewhere, set `SFNT=` and `EFL=` to their paths.

| Rung | Tool | What it measures |
| --- | --- | --- |
| `kernel-sleep` | sfnt-pingpong | Ordinary sockets, program sleeps until woken |
| `kernel-spin` | sfnt-pingpong `--spin` | Ordinary sockets, program polls |
| `onload` | sfnt-pingpong under `onload -p latency` | Kernel bypass, same program |
| `efvi-alt` | eflatency `-m a` | Raw frames, packets preloaded in the card |
| `efvi-pio` | eflatency `-m p` | Raw frames, CPU writes each packet into the card |
| `efvi-dma` | eflatency `-m d` | Raw frames, card fetches each packet from memory |
| `noise` | eflatency, irq_rates.py, jitter | Interrupts during a 20-second run, then stalls on the client core |

The client runs on core 3 and the server on core 2, in namespace `sf2`. Runs are interleaved (every rung once, then every rung again), so slow drift affects them all alike.

Every server is one-shot: started for one run, it exits by itself when its client finishes, and is stopped by its process ID if it hasn't. A client that hangs is stopped after 180 seconds. Nothing is left running when the script ends, even after Ctrl+C.

## Reading the numbers

- `sfnt-pingpong` prints half the round trip, in ns. Its `%ile` column is the 99th percentile.
- `eflatency` prints the full round trip, in µs. `summarise.py` halves it so every table is one-way.
- The **slow share** is the fraction of round trips slower than 1.5 times the median. When a small slow group sits right at the 99th percentile, the share moves smoothly where the percentile jumps.
