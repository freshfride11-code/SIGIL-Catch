#!/usr/bin/env python3
"""Build the bundled Afrobeat medley from the owner-supplied source recording.

Requires Python 3, NumPy, and FFmpeg. The original recording is deliberately
not stored in the repository; pass its path as the first argument.
"""

from __future__ import annotations

import argparse
import math
import subprocess
from pathlib import Path

import numpy as np

SAMPLE_RATE = 44_100
CHANNELS = 2
BPM = 112.5
BEATS_PER_BAR = 4
BARS_PER_PHRASE = 8
GRID_PHASE_BARS = 4
CROSSFADE_BEATS = 2
# Keep the current hook (phrase 9) and add four complementary phrases.
SOURCE_PHRASES = (3, 5, 8, 9, 10)


def decode_stereo(source: Path) -> np.ndarray:
    result = subprocess.run(
        [
            "ffmpeg", "-v", "error", "-i", str(source), "-map", "0:a:0",
            "-vn", "-ac", str(CHANNELS), "-ar", str(SAMPLE_RATE),
            "-f", "f32le", "-acodec", "pcm_f32le", "pipe:1",
        ],
        check=True,
        capture_output=True,
    )
    return np.frombuffer(result.stdout, dtype="<f4").reshape(-1, CHANNELS).copy()


def overlap(left: np.ndarray, right: np.ndarray, frames: int) -> np.ndarray:
    """Join two beat-aligned sections with an equal-power overlap."""
    angle = np.linspace(0.0, math.pi / 2.0, frames, endpoint=True, dtype=np.float32)
    blend = left[-frames:] * np.cos(angle)[:, None] + right[:frames] * np.sin(angle)[:, None]
    return np.concatenate((left[:-frames], blend, right[frames:]), axis=0)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Owner-supplied song recording")
    parser.add_argument(
        "--output",
        type=Path,
        default=Path(__file__).resolve().parents[2]
        / "SIGIL Catch/Resources/Audio/music_afrobeat.m4a",
        help="Output M4A path (defaults to the game's bundled Afrobeat asset)",
    )
    args = parser.parse_args()
    if not args.source.is_file():
        parser.error(f"source audio not found: {args.source}")

    beat_frames = round(SAMPLE_RATE * 60.0 / BPM)
    bar_frames = beat_frames * BEATS_PER_BAR
    phrase_frames = bar_frames * BARS_PER_PHRASE
    phase_frames = bar_frames * GRID_PHASE_BARS
    crossfade_frames = beat_frames * CROSSFADE_BEATS

    source = decode_stereo(args.source)
    sections = []
    for phrase_number in SOURCE_PHRASES:
        start = phase_frames + (phrase_number - 1) * phrase_frames
        end = start + phrase_frames
        if end > len(source):
            parser.error(f"source is too short for eight-bar phrase {phrase_number}")
        sections.append(source[start:end])
        print(
            f"Phrase {phrase_number}: {start / SAMPLE_RATE:.3f}–"
            f"{end / SAMPLE_RATE:.3f}s"
        )

    # Keep consecutive source phrases continuous. Crossfade only the two jumps
    # across omitted material; every cut remains on the original beat grid.
    medley = sections[0]
    for previous_number, next_number, section in zip(
        SOURCE_PHRASES, SOURCE_PHRASES[1:], sections[1:]
    ):
        if next_number == previous_number + 1:
            medley = np.concatenate((medley, section), axis=0)
        else:
            medley = overlap(medley, section, crossfade_frames)

    # Make the wrap from the final phrase back to the first phrase a real
    # two-beat crossfade. Rotate the result so the file's end joins its start
    # sample-for-sample rather than fading to silence or jumping at the seam.
    wrap = overlap(medley[-crossfade_frames:], medley[:crossfade_frames], crossfade_frames)
    cycle = np.concatenate((wrap, medley[crossfade_frames:-crossfade_frames]), axis=0)

    if not np.isfinite(cycle).all():
        raise RuntimeError("render contains non-finite audio samples")
    peak = float(np.max(np.abs(cycle)))
    if peak > 0.98:
        cycle *= 0.98 / peak

    args.output.parent.mkdir(parents=True, exist_ok=True)
    temporary = args.output.with_name(args.output.stem + ".tmp" + args.output.suffix)
    subprocess.run(
        [
            "ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(SAMPLE_RATE),
            "-ac", str(CHANNELS), "-i", "pipe:0", "-c:a", "aac", "-b:a", "192k",
            "-movflags", "+faststart", "-metadata", "title=SIGIL Catch Afrobeat Medley",
            str(temporary),
        ],
        input=cycle.astype("<f4", copy=False).tobytes(),
        check=True,
    )
    temporary.replace(args.output)

    print(f"Wrote {args.output}")
    print(f"Duration: {len(cycle) / SAMPLE_RATE:.3f}s; peak: {np.max(np.abs(cycle)):.3f}")


if __name__ == "__main__":
    main()
