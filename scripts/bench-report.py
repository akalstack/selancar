"""Reads the files from scripts/bench.sh and prints what happened. Usage: bench-report.py build/bench/<name>"""
import json
import math
import os
import sys

base = sys.argv[1]
bench = json.load(open(base + ".json"))
captured = json.load(open(base + "-frames.json"))["frames"] if os.path.exists(base + "-frames.json") else []
hz = bench["refreshRate"]
step = 1 / hz


def percentile(values, p):
    values = sorted(values)
    return values[min(len(values) - 1, int(len(values) * p))] if values else float("nan")


print(f"Display {hz} Hz, {bench['architecture']}, {bench['content']} pages, effects {bench['effects']}, {bench['material']} surfaces, load {bench['loadAverage']:.1f} on {os.cpu_count()} cores\n")
print("| Movement | Frames | Missed by app | Late callback p99 | Longest block | Blocks over 4 ms while moving | Frames on screen while moving | Missed on screen | Page layouts | Views built | Surfaces laid out | Commits |")
print("|---|---|---|---|---|---|---|---|---|---|---|---|")
totals = [0, 0, 0, 0]
for scene in bench["scenes"]:
    inside = [f for f in bench["frames"] if scene["start"] <= f["time"] <= scene["end"]]
    gaps = [b["time"] - a["time"] for a, b in zip(inside, inside[1:])]
    missed = sum(max(0, round(g / step) - 1) for g in gaps)
    late = percentile([max(0, f["arrived"] - f["time"]) * 1000 for f in inside], 0.99)
    shown = [t for t in captured if scene["start"] <= t <= scene["end"]]
    # Only while something moves. With a still window the capture skips tiny changes by itself.
    def moving(t):
        return any(a <= t <= b for a, b in scene["moves"])
    longest = max([b["seconds"] * 1000 for b in bench["blocks"] if scene["start"] <= b["start"] <= scene["end"]], default=0)
    blocks = [b["seconds"] * 1000 for b in bench["blocks"] if scene["start"] <= b["start"] <= scene["end"] and moving(b["start"])]
    over = f"{sum(b > 4 for b in blocks)} of {len(blocks)}"
    lost = sum(max(0, round((b - a) / step) - 1) for a, b in zip(shown, shown[1:]) if moving(a) and moving(b))
    shown = [t for t in shown if moving(t)]
    work = scene["work"]
    totals = [totals[0] + len(inside), totals[1] + missed, totals[2] + len(shown), totals[3] + lost]
    print(f"| {scene['name']} | {len(inside)} | {missed} | {late:.1f} ms | {longest:.1f} ms | {over} | {len(shown)} | {lost} | {scene['pageLayouts']} | {sum(work['views'].values())} | {sum(work['layouts'].values())} | {work['commits']} |")
print(f"| **All** | {totals[0]} | {totals[1]} | | | | {totals[2]} | {totals[3]} | | | | |")

if "--work" in sys.argv:
    print("\nWhat was built and laid out, most first")
    for scene in bench["scenes"]:
        for kind in ("views", "layouts"):
            most = sorted(scene["work"][kind].items(), key=lambda item: -item[1])[:14]
            print(f"  {scene['name']}, {kind}: " + ", ".join(f"{name} {count}" for name, count in most))



def lengths(title, values):
    values = [v * 1000 for v in values]
    if not values:
        return
    over = " ".join(f"{sum(v > limit for v in values)} over {limit:g} ms," for limit in (4, 8.3, 16.7, 50))
    print(f"  {title}: {len(values)} of 0.5 ms or more, typical {percentile(values, 0.5):.1f} ms, p95 {percentile(values, 0.95):.1f} ms, longest {max(values):.1f} ms; {over.rstrip(',')}")


# SwiftUI animations stand still during a block. Core Animation keeps moving.
seconds = sum(s["end"] - s["start"] for s in bench["scenes"])
print("\nMain thread, whole run")
lengths("Blocks, by anyone", [b["seconds"] for b in bench["blocks"]])
lengths("The engine's own tasks", [w["seconds"] for w in bench["engineWork"]])
if bench["engineWork"]:
    print(f"  The engine's tasks took {sum(w['seconds'] for w in bench['engineWork']) * 1000 / seconds:.0f} ms of every second")
    origins = {}
    for work in bench["engineWork"]:
        origins.setdefault(work["origin"], []).append(work["seconds"] * 1000)
    print("  Longest, by origin")
    for origin, times in sorted(origins.items(), key=lambda o: -max(o[1]))[:12]:
        print(f"    {max(times):6.1f} ms longest, {len(times):4} times, {sum(times):7.0f} ms in all: {origin}")

work = bench["probes"].pop("mainThread.ms", [])
if work:
    # One entry per time the main thread woke up. A frame at 120 Hz has 8.3 ms, and the page needs some of it.
    print("\nMain thread while something moves: longest, 95 of 100 are below, and how many took more than 4 ms")
    for scene in bench["scenes"]:
        times = sorted(v for t, v in work if any(a <= t <= b for a, b in scene["moves"]))
        if times:
            print(f"  {scene['name']}: {times[-1]:.1f} ms, {percentile(times, 0.95):.1f} ms, {sum(t > 4 for t in times)} of {len(times)}")
for name in [n for n in bench["probes"] if n.endswith(".ms")]:
    print(f"\n{name[:-3]}: {max(v for _, v in bench['probes'].pop(name)):.1f} ms at most")

print("\nChecks")
for name, passed in sorted(bench["checks"].items()):
    print(f"  {'ok  ' if passed else 'FAIL'} {name}")


# A tab's place is the sum of two offsets that swap roles when a drag starts.
for name in [n for n in bench["probes"] if n.startswith("grip.")]:
    grips = {int(t / step): v for t, v in bench["probes"].pop(name)}
    key = "tab." + name[5:]
    bench["probes"][key] = [[t, v + grips.get(int(t / step), 0)] for t, v in bench["probes"].get(key, [])]


def values(name, start, end):
    """One value per refresh: the last one drawn."""
    result = {}
    for time, value in bench["probes"].get(name, []):
        if start <= time <= end:
            result[int(time / step)] = (time, value)
    return [result[k] for k in sorted(result)]


if bench["probes"]:
    # A spring that turns around changes its speed gradually. The largest change it can make in one
    # frame follows from its response (the quickest one here is 0.17 s) and the distance it covers.
    print("\nInterruptions: largest change of speed in one frame, against what a spring can do")
    for scene in bench["scenes"]:
        if not scene["interruptions"]:
            continue
        for name in sorted(bench["probes"]):
            series = values(name, scene["start"], scene["end"])
            if len(series) < 6:
                continue
            span = max(v for _, v in series) - min(v for _, v in series)
            if span < 0.05:
                continue
            worst, at = 0, 0
            for (t0, a), (t1, b), (t2, c) in zip(series, series[1:], series[2:]):
                if t2 - t0 > step * 3.5:
                    continue
                change = abs((c - b) / (t2 - t1) - (b - a) / (t1 - t0)) * step
                if change > worst and t2 - t1 > step / 3 and t1 - t0 > step / 3:
                    worst, at = change, t1
            limit = (2 * math.pi / 0.26) ** 2 * span * step ** 2 * 1.5
            print(f"  {'ok  ' if worst <= limit else 'LOOK'} {scene['name']}: {name} covers {span:.2f}, changes {worst:.3f}, limit {limit:.3f} at {at - scene['start']:.2f}s")

    # While the button is down, how far is the drawn tab from the pointer?
    drawn = sorted((t, v) for name, s in bench["probes"].items() if name.startswith("tab.") for t, v in s)
    lag = []
    for a, b in zip(bench["drag"], bench["drag"][1:]):
        if b["time"] - a["time"] < 0.03:
            after = [t for t, _ in drawn if t >= a["time"]]
            if after:
                lag.append((after[0] - a["time"]) * 1000)
    if lag:
        print(f"\nDrag: pointer event to drawn position, median {percentile(lag, 0.5):.1f} ms, p95 {percentile(lag, 0.95):.1f} ms, {len(lag)} events")

if "--gaps" in sys.argv:
    print("\nMissing frames on screen, seconds after the movement started")
    for scene in bench["scenes"]:
        shown = [t for t in captured if scene["start"] <= t <= scene["end"]]
        gaps = [f"{a - scene['start']:.2f}+{round((b - a) / step) - 1}" for a, b in zip(shown, shown[1:]) if b - a > 1.5 * step]
        if gaps:
            print(f"  {scene['name']}: {' '.join(gaps)}")

# The screen can refresh on time while the tab itself moves in steps, so this is counted apart.
times = [sample["time"] for sample in bench["drag"]]
gaps = [b - a for a, b in zip(times, times[1:]) if b - a < 0.12]
if gaps:
    middle = percentile(gaps, 0.5)
    print(f"\nDragged tab: {'ok' if middle < step * 1.5 else 'FAIL'}, moves every {middle * 1000:.1f} ms, one refresh is {step * 1000:.1f} ms")
