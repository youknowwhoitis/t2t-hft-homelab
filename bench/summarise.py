#!/usr/bin/env python3
"""summarise.py: turn one results folder from run-ladder.sh into a Markdown summary.

All latencies are one-way, in nanoseconds: sfnt-pingpong already reports half
the round trip, and eflatency's round trips are halved here. The slow share is
the fraction of round trips above 1.5 x the median, from eflatency's raw file.

Usage: summarise.py RESULTS_FOLDER
"""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from slow_share import analyse, read_values  # noqa: E402

RUNGS = [
    ("kernel-sleep", "Linux kernel, program sleeping"),
    ("kernel-spin", "Linux kernel, program spinning"),
    ("onload", "Onload"),
    ("efvi-alt", "ef_vi, Alternatives"),
    ("efvi-pio", "ef_vi, PIO"),
    ("efvi-dma", "ef_vi, DMA"),
]


def parse_sfnt(text):
    """Last result row: size mean min median max %ile stddev iter (ns, one-way)."""
    row = None
    for line in text.splitlines():
        f = line.split()
        if len(f) >= 8 and all(re.fullmatch(r"\d+", x) for x in f[:8]):
            row = [int(x) for x in f[:8]]
    if not row:
        return None
    return {"median": row[3], "p99": row[5], "max": row[4], "mean": row[1], "min": row[2], "n": row[7]}


def parse_eflatency(text):
    """Row under the 'paylen mean min 50% 95% 99% max' header (round trip, us)."""
    lines = text.splitlines()
    for i, line in enumerate(lines):
        if line.split()[:2] == ["paylen", "mean"] and i + 1 < len(lines):
            f = [float(x) for x in lines[i + 1].split()]
            half = lambda us: us * 1000 / 2  # noqa: E731
            return {"mean": half(f[1]), "min": half(f[2]), "median": half(f[3]),
                    "p95": half(f[4]), "p99": half(f[5]), "max": half(f[6])}
    return None


def runs_of(folder, rung):
    found = []
    for name in sorted(os.listdir(folder)):
        m = re.fullmatch(re.escape(rung) + r"\.(\d+)\.txt", name)
        if not m:
            continue
        with open(os.path.join(folder, name)) as f:
            text = f.read()
        res = parse_eflatency(text) if rung.startswith("efvi") else parse_sfnt(text)
        if res is None:
            continue
        raw = os.path.join(folder, f"{rung}.{m.group(1)}.raw.txt.gz")
        if not os.path.exists(raw):
            raw = raw[:-3]
        if os.path.exists(raw):
            res["slow_share"] = analyse(read_values(raw))["slow_share"]
        found.append((int(m.group(1)), res))
    return sorted(found)


def span(values, fmt):
    lo, hi = min(values), max(values)
    return fmt(lo) if fmt(lo) == fmt(hi) else f"{fmt(lo)}–{fmt(hi)}"


def ns(x):
    return f"{x:,.0f}"


def pct(x):
    return f"{100 * x:.2f}%"


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    folder = sys.argv[1]
    print(f"# Results: {os.path.basename(os.path.normpath(folder))}\n")
    print("One-way latency in ns (half the round trip), 32-byte UDP payload. "
          "Ranges are the lowest and highest across runs. System state: `system.txt`.\n")
    print("| Rung | Runs | Median | 99th percentile | Max | Slow share |")
    print("| --- | --- | --- | --- | --- | --- |")
    detail = []
    for rung, label in RUNGS:
        runs = runs_of(folder, rung)
        if not runs:
            continue
        r = [x for _, x in runs]
        slow = [x["slow_share"] for x in r if "slow_share" in x]
        print(f"| {label} | {len(r)} | {span([x['median'] for x in r], ns)} | "
              f"{span([x['p99'] for x in r], ns)} | {span([x['max'] for x in r], ns)} | "
              f"{span(slow, pct) if slow else ''} |")
        for i, x in runs:
            detail.append(f"| {label} | {i} | {ns(x['min'])} | {ns(x['median'])} | {ns(x['p99'])} | "
                          f"{ns(x['max'])} | {pct(x['slow_share']) if 'slow_share' in x else ''} |")
    if detail:
        print("\n## Every run\n")
        print("| Rung | Run | Min | Median | 99th percentile | Max | Slow share |")
        print("| --- | --- | --- | --- | --- | --- | --- |")
        print("\n".join(detail))
    for extra in ("irq_rates.txt", "jitter.txt"):
        path = os.path.join(folder, extra)
        if os.path.exists(path):
            with open(path) as f:
                print(f"\n## {extra}\n\n```\n{f.read().rstrip()}\n```")


if __name__ == "__main__":
    main()
