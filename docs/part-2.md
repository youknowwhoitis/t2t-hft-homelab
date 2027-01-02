# Part 2: Hunting the 5 µs stall

[Part 1](part-1.md) ended with a stall I couldn't explain: about 1.4% of round trips ran slow, about 2,900 times a second, and nothing the OS could see was causing it. It turned out to be my two screens, which I'd ruled out at the start. The raw data is in [`results/2027-01-02_1233-screens-off/`](../results/2027-01-02_1233-screens-off/summary.md).

## What not to do

The short version first, each one explained further down.

1. **Don't hunt a stall on the normal boot.** The timer tick fires every 4 ms and gets in the way. Use the lab boot. [Why](#a-test-that-only-reads-memory)
2. **Don't look for a rhythm in a list of single stalls.** Group them into bursts first. [Why](#a-test-that-only-reads-memory)
3. **Don't change several things at once.** Change one, write it down, measure. [Why](#one-change-at-a-time)
4. **Don't trust unplugging the monitors.** The graphics can carry on reading the screen image from memory anyway. [Why](#the-monitor-test-that-lied)
5. **Don't run a latency test with the screens on.** With graphics built into the CPU, the screens and the network card share main memory. [Why](#screens-off)
6. **Don't stop a test run with `kill -9`.** It skips the clean-up and can leave a server holding the port. [Why](#the-run-that-wouldnt-stop)
7. **Don't let a measuring tool grab memory while it measures.** Its first write to fresh memory showed up as a 300 µs stall. [Why](#the-stall-that-was-my-own-tool)

## Where Part 1 left off

The slow round trips came in pairs, on a clock, whatever the send mode, and the gap between them was the same in time, not in messages. Part 1 had already ruled out interrupts, the BIOS's system management interrupts and the CPU core itself. That left the card, PCIe or memory.

## A test that only reads memory

To take the network out of it, I wrote [`bench/memstall.c`](../bench/memstall.c). It follows a chain of pointers scattered at random through 64 MB, so nearly every read goes out to main memory, and it logs any read slower than 1 µs. On core 3 the same rhythm showed up with no network involved: bursts of two or three slow reads, about 5 µs in all, every 355 µs. (The ladder had said 345 µs, but adding up round trips leaves out the small gaps between them.)

With a 4 MB buffer, which fits in the CPU's cache, the bursts almost disappeared, so only reads that reach main memory get caught. Two things got in my way first. On the normal boot, the 250 Hz timer tick put a stall every 4,000 µs on top of everything. And a plain list of the commonest gaps hid the rhythm, because each burst holds two or three stalls. Grouping them into bursts made the 355 µs stand out.

## Ruling things out

| Suspect | What I did | Result |
| --- | --- | --- |
| The network cards | Unloaded both drivers | Still there |
| Memory error scrubbing | Checked the modules | Not possible, they have no ECC |
| Heat | Fans at Full Speed in the BIOS | Still there (and very loud) |
| The monitor | Unplugged it | No change, or so I thought |

![The BIOS cooling page, ICE Performance Mode set to Better Acoustic Performance](img/part-2/bios-ice.jpg)

*The cooling setting, back at its normal value. Full Speed changed the noise, not the stall.*

## One change at a time

In one go I put the BIOS settings back to normal, switched Intel's remote management (AMT) back on and moved both memory modules into one channel. The bursts came out more than twice as long, and for a while the Management Engine got the blame when it was the memory. One change per run, written down, would have saved me the detour.

![The BIOS Intel Manageability page, Manageability Control enabled, Manageability Type Intel AMT](img/part-2/bios-manageability.jpg)

*Intel's remote management. I have blurred the firmware version: it's an old one with known security holes, and a Lenovo update is on my list.*

## The clue in the memory modules

| Memory layout | Typical burst | Gap between bursts |
| --- | --- | --- |
| One module in each channel (normal) | 4–6 µs | 352–358 µs |
| Both modules in one channel | 13 µs | 356–359 µs |
| One module on its own | 12 µs | 355–360 µs |

Two channels move data twice as fast as one. With one channel the rhythm stayed the same but the bursts more than doubled, which looked like something copying the same amount of data every 355 µs, at half the speed.

## The monitor test that lied

Then I lowered the screen resolution, and the gap between bursts jumped from 355 µs to 1,950 µs. The graphics built into the Xeon keep a small buffer of the screen image and top it up from main memory when it runs low. Those reads can't be late, because a late one shows up on screen as flicker, so while they run everything else waits, including packets on their way between the card and the program.

With my two screens, that top-up happens every 355 µs. At the start I'd unplugged both monitors and nothing changed, because the graphics carried on reading the screen image for screens that weren't there.

## Screens off

`xset dpms force off` switches the screens off in software, and the graphics stop reading. memstall went from about 2,800 bursts a second to 5 in ten seconds, and the ladder's tail shrank:

| One-way, 32 bytes | 99th percentile, screens on → off | Slow share, screens on → off |
| --- | --- | --- |
| Onload | 2.26 → 1.54 µs | |
| ef_vi, Alternatives | 1.94–1.99 → 1.19 µs | 1.30–1.41% → 0.00% |
| ef_vi, PIO | 1.77 → 1.19 µs | 1.46–1.49% → 0.00% |
| ef_vi, DMA | 2.42–2.43 → 1.55 µs | 1.46–1.49% → 0.00% |

The medians didn't move, because the stall only ever caught about one round trip in 70. But ef_vi's 99th percentile now sits 0.2 µs above its median instead of 1 µs, and that's the number that matters.

## The run that wouldn't stop

Ctrl-C did nothing to my first screens-off run, so I suspended it and killed it with `kill -9`, which skips the script's clean-up and left a half-finished results folder behind. The test client runs under `timeout`, which gives it a process group of its own, so Ctrl-C never reached it and the script sat waiting for it. [`bench/run-ladder.sh`](../bench/run-ladder.sh) now waits for the client in a way Ctrl-C can interrupt, and stops the client and the server itself.

## The stall that was my own tool

The jitter test at the end of the ladder caught one 336 µs stall on core 3, which looked like a brand new problem. It was my own tool: the first time it wrote a stall down, the kernel had to find and clear a fresh 2 MB page for its list (my kernel hands out memory in 2 MB pages where it can), and the tool timed that too. It now prepares the list before it starts, and a 1,000-second run found nothing longer than 12 µs.

## What's left

Some runs now top out at 1.5 µs over a million round trips, but about half still have one or two outliers around 8 µs, with no rhythm to them. On its own, core 3 stalls about once every 40 seconds, for up to 12 µs. The kernel paths still hit about 250 µs at worst, which has a different cause.

## Still to come in this part

- **Hardware timestamps.** Both Solarflare ports share one hardware clock, so the card can stamp each packet as it leaves and arrives.
- **The GPS clock.** Pointing the trading machine's clock at the Pi.

## Reproduce it

```
grub-reboot 'Debian lab (cores 2-3 isolated)' && reboot
setup/lab-up.sh
make -C bench
# memstall takes seconds, threshold in ns and buffer in MB
taskset -c 3 bench/memstall 10 1000 64                                          # screens on: bursts every 355 µs
sleep 2; xset dpms force off; sleep 3; taskset -c 3 bench/memstall 10 1000 64  # screens off: gone
sleep 2; xset dpms force off; sleep 3; taskset -c 3 bench/jitter 1000; xset dpms force on
sudo -v && xset dpms force off && sleep 3 && sudo bench/run-ladder.sh -l screens-off; xset dpms force on
```

## Sources

The measurements are mine. These are what I checked the explanations against.

- [Intel Xeon E3-1245 v5 specifications](https://www.intel.com/content/www/us/en/products/sku/88173/specifications.html): the CPU has graphics built in (HD Graphics P530).
- [The Linux graphics driver's comment on display buffer refills](https://patchwork.kernel.org/project/intel-gfx/patch/20090831102431.0fe54148@jbarnes-g45/) (a 2009 patch to the Intel graphics driver, kernel commit `bcc24fb4`): how long a refill takes depends on the memory's speed and number of channels, and a refill that comes too late shows up as flicker.
- [Cavicchioli, Capodieci and Bertogna, "Memory Interference Characterization between CPU cores and integrated GPUs in Mixed-Criticality Platforms", ETFA 2017](https://hipert.unimore.it/people/marko/papers/ETFA17.pdf): the CPU cores and the built-in graphics share one memory controller and slow each other down.
- [Linux kernel: Transparent Hugepage Support](https://docs.kernel.org/admin-guide/mm/transhuge.html): the kernel takes one page fault per 2 MB of memory touched, and each one has a bigger page to clear.
- [GNU coreutils: `timeout`](https://www.gnu.org/software/coreutils/manual/html_node/timeout-invocation.html): without `--foreground`, `timeout` puts the command in a process group of its own, so Ctrl-C doesn't reach it.

## How this was made

Same rules as Part 0: no vibe coding or AI slop. AI helped me troubleshoot, wrote `memstall.c` and the fixes to `jitter.c` and `run-ladder.sh`, which I read and ran myself, and tidied up my writing. The hardware, the BIOS changes and every measurement are mine.
