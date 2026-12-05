#!/usr/bin/env python3
"""Compare Apple LLFI with PushFPS CPU motion + Metal on source recordings."""
import argparse
import csv
import json
import math
import os
from pathlib import Path
import statistics
import subprocess


def summarize(output):
    rows = list(csv.DictReader((output / "results.csv").open()))
    results = []
    for method in ("apple", "cpu-fast", "cpu-balanced"):
        timing = [r for r in rows if r["method"] == method and r["case"] == "adjacent"]
        quality = [r for r in rows if r["method"] == method and r["case"] == "heldout"]
        times = sorted(float(r["wall_ms"]) for r in timing)
        def mean(data, key):
            return statistics.mean(float(r[key]) for r in data)
        results.append({
            "method": method, "timed_pairs": len(timing), "heldout_pairs": len(quality),
            "median_ms": statistics.median(times), "p95_ms": times[math.ceil(len(times)*.95)-1],
            "cpu_ms_per_pair": mean(timing, "cpu_ms"),
            "missed_33ms": sum(int(r["missed_33ms"]) for r in timing),
            "mean_heldout_luma_psnr_db": mean(quality, "psnr_y"),
            "mean_heldout_block16_ssim": mean(quality, "ssim_y"),
            "mean_worst_tile_mae": mean(quality, "worst_tile_mae"),
            "scene_cut_repeats": sum(int(r["scene_cut"]) for r in timing),
            "thermal_states": sorted({int(r["thermal"]) for r in timing}),
        })
    metadata = {
        "cpu": subprocess.check_output(["sysctl", "-n", "machdep.cpu.brand_string"], text=True).strip(),
        "macos": subprocess.check_output(["sw_vers", "-productVersion"], text=True).strip(),
        "source_size": "1920x1080", "input_rate": 30,
        "cpu_motion_revision": "DosukaSOL/PushFPS a11d8803142af27da564fa7681f52e37ff4b1c61",
        "methodology": "Adjacent original frames for timing; A,C reconstruct withheld B for quality (15 to 30 fps challenge). Decode excluded. CPU conversion, pyramids, both motion fields, upload and Metal completion included. Apple keep-warm enabled. CPU work compiled -O3. No visible presentation or physical latency measured.",
        "results": results,
    }
    (output / "summary.json").write_text(json.dumps(metadata, indent=2) + "\n")
    print(json.dumps(metadata, indent=2))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--starts", default="", help="Comma-separated source frame offsets")
    parser.add_argument("--summarize-only", action="store_true")
    parser.add_argument("clips", type=Path, nargs="*")
    args = parser.parse_args()
    output = args.out.resolve()
    if not args.summarize_only:
        if not args.clips:
            parser.error("Supply one or more source recordings")
        clips = [str(p.resolve(strict=True)) for p in args.clips]
        if any("|" in p for p in clips):
            parser.error("Recording paths cannot contain a pipe character")
        output.mkdir(parents=True, exist_ok=True)
        env = os.environ.copy()
        env.update(FRAMELIFT_MOTION_OUT=str(output), FRAMELIFT_MOTION_CLIPS="|".join(clips), FRAMELIFT_MOTION_STARTS=args.starts)
        root = Path(__file__).resolve().parents[1]
        with (output / "run.log").open("w") as log:
            subprocess.run(["nice", "-n", "10", "swift", "test", "--filter", "OfflineMotionBenchmark"], cwd=root, env=env, stdout=log, stderr=subprocess.STDOUT, check=True)
        (output / "starts.txt").write_text(args.starts + "\n")
    summarize(output)


if __name__ == "__main__":
    main()
