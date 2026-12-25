#!/usr/bin/env python3
"""Times this code against older versions of it, on one machine, in turns.

compare.py <this code> <name>=<older code> [<name>=<older code> ...]

The first older version is the one that counts. The others are only reported:
a slowdown accepted since then would otherwise fail every run until the next tag.

A metric is slower when it's over LIMIT times an older version's and by more
than its unit's MIN. A time that looks slower is measured again, with more
rounds, before it counts. Exit 1 if anything is slower than the first older version,
unless SLOWER_OK is 1.
In a GitHub job the table also goes to the job's summary.
"""
import os
import statistics
import subprocess
import sys
import tempfile

LIMIT = 1.25
MIN = {"us": 1.0, "ms": 0.5, "MB": 2.0, "count": 0}
ROUNDS, MORE = 5, 5
HERE = os.path.dirname(os.path.abspath(__file__))
LUA = os.environ.get("LUAJIT", "luajit")


def measure(versions, rounds, got, units):
    for r in range(rounds):
        # a different one first each round, so none always runs on a warmer machine
        for name, root in versions[r % len(versions):] + versions[:r % len(versions)]:
            with tempfile.TemporaryDirectory() as tmp:
                p = subprocess.run([LUA, f"{HERE}/bench.lua", os.path.dirname(HERE), root, tmp],
                                   capture_output=True, text=True, timeout=300)
            if p.returncode:
                sys.exit(f"the benchmark failed on {name}:\n{p.stdout}{p.stderr}")
            if r == 0 and p.stderr:
                print(f"{name}: {p.stderr.strip()}", file=sys.stderr)
            for line in p.stdout.splitlines():
                f = line.split("\t")
                if len(f) == 3:
                    got.setdefault(f[0], {}).setdefault(name, []).append(float(f[1]))
                    units[f[0]] = f[2]


def slower(new, old, unit):
    if unit == "count":
        return new > old
    return new > old * LIMIT and new - old > MIN[unit]


def main():
    if len(sys.argv) < 3 or not all("=" in a for a in sys.argv[2:]):
        sys.exit(__doc__)
    olds = [tuple(a.split("=", 1)) for a in sys.argv[2:]]
    versions = [("this", sys.argv[1])] + olds
    got, units = {}, {}

    def mid(metric, name):
        v = got[metric].get(name)
        return statistics.median(v) if v else None

    def found():
        return [(m, o) for m in got for o, _ in olds
                if mid(m, "this") is not None and mid(m, o) is not None
                and slower(mid(m, "this"), mid(m, o), units[m])]

    measure(versions, ROUNDS, got, units)
    # (memory and counts come out the same every time)
    if any(o == olds[0][0] and units[m] in ("us", "ms") for m, o in found()):
        print("something looks slower, measuring again", file=sys.stderr)
        measure(versions, MORE, got, units)
    bad = set(found())

    rows = ["| | this | " + " | ".join(o for o, _ in olds) + " |", "|---" * (len(olds) + 2) + "|"]
    for m in got:
        new, u = mid(m, "this"), units[m]
        cells = []
        for o, _ in olds:
            old = mid(m, o)
            if old is None or new is None:
                cells.append("new" if old is None else f"{old:.3g} {u}, gone")
            else:
                change = f"{(new / old - 1) * 100:+.0f}%" if old else ""
                cells.append(f"{old:.3g} ({change})" + (" **slower**" if (m, o) in bad else ""))
        rows.append(f"| {m} | {'-' if new is None else f'{new:.3g} {u}'} | " + " | ".join(cells) + " |")
    ok = os.environ.get("SLOWER_OK") == "1"
    failed = [m for m, o in bad if o == olds[0][0]]
    if failed:
        rows += ["", f"{len(failed)} slower than {olds[0][0]}" + (", allowed" if ok else "") + f": over {round((LIMIT - 1) * 100)}% and more than noise."]
    text = "\n".join(rows)
    print(text)
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as f:
            f.write("## Speed\n\n" + text + "\n")
    sys.exit(1 if failed and not ok else 0)


main()
