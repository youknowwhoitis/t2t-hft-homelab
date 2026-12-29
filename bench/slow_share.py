#!/usr/bin/env python3
"""slow_share.py: find the slow group in a file of raw round-trip times.

Reads one number per line (or whitespace-separated), plain or .gz, such as the
file `eflatency -o` writes. Counts the round trips slower than a threshold
(default 1.5 x the median) and looks for a rhythm in when they happen:
  - gaps counted in round trips: a fixed gap means work done every N messages
  - gaps counted in microseconds: a fixed gap means something on a clock
  - "period" lines: how often slow ones land at the same position every N messages

Usage: slow_share.py FILE [--factor 1.5]
"""
import argparse
import collections
import gzip
import statistics


def read_values(path):
    opener = gzip.open if path.endswith(".gz") else open
    values = []
    with opener(path, "rt") as f:
        for line in f:
            if line.lstrip().startswith("#"):
                continue
            for tok in line.split():
                try:
                    values.append(float(tok))
                except ValueError:
                    pass
    return values


def analyse(values, factor=1.5):
    n = len(values)
    med = statistics.median(values)
    thr = factor * med
    per_us = 1000.0 if med > 100 else 1.0  # values in ns or in us
    slow = [i for i, x in enumerate(values) if x > thr]
    out = {
        "samples": n,
        "median": med,
        "threshold": thr,
        "slow": len(slow),
        "slow_share": len(slow) / n if n else 0.0,
        "slow_median": statistics.median([values[i] for i in slow]) if slow else None,
        "slow_per_second": len(slow) / (sum(values) / per_us / 1e6) if n else 0.0,
    }
    out["gaps_round_trips"] = collections.Counter(b - a for a, b in zip(slow, slow[1:])).most_common(6)
    t, times = 0.0, []
    for x in values:
        if x > thr:
            times.append(t)
        t += x / per_us
    out["gaps_us"] = collections.Counter(round(b - a) for a, b in zip(times, times[1:])).most_common(6)
    periods = []
    for m in (8, 16, 32, 64, 128, 256, 512):
        if slow:
            _, c = collections.Counter(i % m for i in slow).most_common(1)[0]
            periods.append((m, c / len(slow), 1 / m))
    out["periods"] = periods
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("file")
    ap.add_argument("--factor", type=float, default=1.5, help="slow = above this times the median")
    args = ap.parse_args()
    r = analyse(read_values(args.file), args.factor)
    print(f"samples {r['samples']}   median {r['median']:g}   slow = above {r['threshold']:g}")
    if not r["slow"]:
        print("no slow round trips")
        return
    print(f"slow: {r['slow']} = {100 * r['slow_share']:.2f}%   typical slow value {r['slow_median']:g}")
    print(f"slow per second: {r['slow_per_second']:.0f}")
    print("commonest gaps, in round trips:", r["gaps_round_trips"])
    print("commonest gaps, in us:", r["gaps_us"])
    for m, share, rnd in r["periods"]:
        print(f"period {m:3d}: {100 * share:5.1f}% of slow ones at the same position (random: {100 * rnd:.1f}%)")


if __name__ == "__main__":
    main()
