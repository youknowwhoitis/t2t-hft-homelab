#!/usr/bin/env python3
"""irq_rates.py: interrupts per second, per CPU, over a short window.

Takes two snapshots of /proc/interrupts some seconds apart and prints every
line that fired at least MIN times a second in total, busiest first. Run it
while a benchmark is going to see what, if anything, lands on its cores.

Usage: irq_rates.py [--seconds 10] [--min 20]
"""
import argparse
import time


def snap():
    d = {}
    with open("/proc/interrupts") as f:
        lines = f.read().splitlines()
    ncpu = len(lines[0].split())
    for line in lines[1:]:
        name, _, rest = line.partition(":")
        fields = rest.split()
        counts = []
        for x in fields[:ncpu]:
            if x.isdigit():
                counts.append(int(x))
            else:
                break
        d[name.strip()] = (counts, " ".join(fields[len(counts):])[:45])
    return d


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--seconds", type=float, default=10)
    ap.add_argument("--min", type=float, default=20, help="hide lines below this many per second in total")
    args = ap.parse_args()
    a = snap()
    time.sleep(args.seconds)
    b = snap()
    rows = []
    for k, (counts, desc) in b.items():
        if k in a and len(a[k][0]) == len(counts):
            r = [(y - x) / args.seconds for x, y in zip(a[k][0], counts)]
            if sum(r) >= args.min:
                rows.append((sum(r), k, r, desc))
    print(f"interrupts per second over {args.seconds:g} s (lines below {args.min:g}/s hidden)")
    for s, k, r, desc in sorted(rows, reverse=True):
        print(f"{k:>5} {s:8.0f}/s  per CPU: " + " ".join(f"{x:.0f}" for x in r) + f"   {desc}")


if __name__ == "__main__":
    main()
