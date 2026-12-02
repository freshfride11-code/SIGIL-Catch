#!/usr/bin/env python3
"""Build the bundled Afrobeat track as one continuous cut from the source.

The audio from ``--start-seconds`` through the source recording's end is kept
in order with no splices, crossfades, or added effects. Requires FFmpeg and
ffprobe; the owner-supplied source recording is not stored in the repository.
"""
from __future__ import annotations

import argparse
import json
import math
import subprocess
from pathlib import Path

DEFAULT_OUTPUT = (
    Path(__file__).resolve().parents[2]
    / "SIGIL Catch/Resources/Audio/music_afrobeat.m4a"
)


def source_duration(source: Path) -> float:
    result = subprocess.run(
        [
            "ffprobe", "-v", "error", "-show_entries", "format=duration",
            "-of", "json", str(source),
        ],
        check=True,
        capture_output=True,
        text=True,
    )
    return float(json.loads(result.stdout)["format"]["duration"])


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Owner-supplied song recording")
    parser.add_argument(
        "--start-seconds", type=float, default=34.0,
        help="Start time in the source recording (default: 34 seconds / 0:34)",
    )
    parser.add_argument(
        "--output", type=Path, default=DEFAULT_OUTPUT,
        help="Output M4A path (defaults to the game's bundled Afrobeat asset)",
    )
    args = parser.parse_args()

    if not args.source.is_file():
        parser.error(f"source audio not found: {args.source}")
    if not math.isfinite(args.start_seconds) or args.start_seconds < 0:
        parser.error("start-seconds must be a finite non-negative number")

    duration = source_duration(args.source)
    if args.start_seconds >= duration:
        parser.error(
            f"start time {args.start_seconds:.3f}s is not before source end {duration:.3f}s"
        )

    args.output.parent.mkdir(parents=True, exist_ok=True)
    temporary = args.output.with_name(args.output.stem + ".tmp" + args.output.suffix)
    subprocess.run(
        [
            "ffmpeg", "-v", "error", "-y", "-i", str(args.source),
            "-ss", f"{args.start_seconds:.6f}", "-map", "0:a:0", "-vn",
            "-ac", "2", "-ar", "44100", "-c:a", "aac", "-b:a", "192k",
            "-movflags", "+faststart", "-metadata",
            "title=SIGIL Catch Afrobeat (continuous excerpt)", str(temporary),
        ],
        check=True,
    )
    temporary.replace(args.output)

    output_duration = source_duration(args.output)
    print(f"Wrote {args.output}")
    print(
        f"Continuous source cut: {args.start_seconds:.3f}–{duration:.3f}s "
        f"({output_duration:.3f}s; no joins or crossfades)"
    )


if __name__ == "__main__":
    main()
