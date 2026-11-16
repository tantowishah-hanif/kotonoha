#!/usr/bin/env python3
"""Compares two AI latency benchmark runs (Tests/KotonohaTests/Live/AILatencyBenchmark.swift, ADR 0009).

Usage: scripts/bench_compare.py before.jsonl after.jsonl [--words]
For example time and done time on each side: n, mean ± 95% CI, median, p90, max, share under 3 s, failures; then
the difference of the means with its 95% CI (Welch). A side counts as faster only if that CI is entirely below 0.
--words adds a table of word × side: median example time and the first sentences.
"""

import json
import math
import statistics
import sys
from pathlib import Path


def load(path):
    return [json.loads(line) for line in Path(path).read_text().splitlines() if line.strip()]


def values(samples, key):
    return [s[key] / 1000 for s in samples if not s.get("failed") and s.get(key) is not None]


def p90(xs):
    ordered = sorted(xs)
    return ordered[max(0, math.ceil(0.9 * len(ordered)) - 1)]


def summary(xs):
    mean = statistics.mean(xs)
    sd = statistics.stdev(xs) if len(xs) > 1 else 0.0
    return mean, sd, 1.96 * sd / math.sqrt(len(xs))


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if len(args) != 2:
        sys.exit(__doc__)
    sides = [(Path(p).stem, load(p)) for p in args]
    for key, title in (("exampleMs", "example on screen"), ("doneMs", "done (Add enabled)")):
        print(f"\n{title}")
        print(f"  {'side':14s} {'n':>4s} {'mean ± 95% CI':>16s} {'median':>7s} {'p90':>6s} {'max':>6s} {'< 3 s':>6s} {'failed':>6s}")
        stats = []
        for name, samples in sides:
            xs = values(samples, key)
            failed = sum(1 for s in samples if s.get("failed"))
            if not xs:
                print(f"  {name:14s} no successful samples ({failed} failed)")
                stats.append(None)
                continue
            mean, sd, ci = summary(xs)
            under = sum(1 for x in xs if x < 3) / len(xs)
            print(
                f"  {name:14s} {len(xs):4d} {mean:8.2f} ± {ci:4.2f} s {statistics.median(xs):6.2f}s "
                f"{p90(xs):5.2f}s {max(xs):5.2f}s {under:6.0%} {failed:6d}"
            )
            stats.append((mean, sd, len(xs)))
        if all(stats):
            (m1, sd1, n1), (m2, sd2, n2) = stats
            diff, ci = m2 - m1, 1.96 * math.sqrt(sd1**2 / n1 + sd2**2 / n2)
            verdict = "faster" if diff + ci < 0 else "slower" if diff - ci > 0 else "no significant difference"
            print(f"  difference ({sides[1][0]} − {sides[0][0]}): {diff:+.2f} ± {ci:.2f} s → {verdict}")

    if "--words" in sys.argv:
        print("\nper word: median example time and the first sentences")
        words = list(dict.fromkeys(s["word"] for _, samples in sides for s in samples))
        for word in words:
            print(f"\n{word}")
            for name, samples in sides:
                mine = [s for s in samples if s["word"] == word]
                xs = values(mine, "exampleMs")
                median = f"{statistics.median(xs):.2f} s" if xs else "—"
                sentences = list(dict.fromkeys(s["example"] for s in mine if s.get("example")))[:3]
                print(f"  {name:14s} {median:>7s}  " + "  /  ".join(sentences))


main()
