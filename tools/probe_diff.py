#!/usr/bin/env python3
"""Offline pixel-diff for batch capture PNGs (PIL + numpy).

Usage: python3 tools/probe_diff.py <baseline.png> <candidate.png> [more.png ...]

Loads RGB, resizes to 320x180, computes per-pixel max-channel absolute diff,
thresholds at 12, and reports percent changed plus bounding box per candidate.
Exits nonzero if any input file is missing or unreadable.
"""

import sys

import numpy as np
from PIL import Image

SIZE = (320, 180)
THRESHOLD = 12


def load(path):
    try:
        with Image.open(path) as image:
            return np.asarray(image.convert("RGB").resize(SIZE), dtype=np.int16)
    except Exception as exc:
        print(f"error: {path}: {exc}", file=sys.stderr)
        return None


def main(argv):
    if len(argv) < 3:
        print("usage: probe_diff.py <baseline.png> <candidate.png> [more.png ...]", file=sys.stderr)
        return 2
    baseline = load(argv[1])
    if baseline is None:
        return 1
    status = 0
    for path in argv[2:]:
        candidate = load(path)
        if candidate is None:
            status = 1
            continue
        diff = np.abs(candidate - baseline).max(axis=2)
        mask = diff > THRESHOLD
        changed = float(mask.mean() * 100.0)
        if mask.any():
            ys, xs = np.where(mask)
            bbox = f"x={int(xs.min())}..{int(xs.max())} y={int(ys.min())}..{int(ys.max())}"
        else:
            bbox = "none"
        print(f"{path}: {changed:.2f}% changed bbox={bbox}")
    return status


if __name__ == "__main__":
    sys.exit(main(sys.argv))
