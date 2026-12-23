#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.13"
# ///
"""Capture the same 60 Hz simulation, renderer and music mix as the game."""

import argparse
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory

MOON = Path("build") / ("moon.exe" if sys.platform == "win32" else "moon")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--hud", action="store_true")
    route = parser.add_mutually_exclusive_group()
    route.add_argument("--deep", action="store_true")
    route.add_argument("--wander", action="store_true")
    route.add_argument("--city", action="store_true")
    route.add_argument("--bedroom", action="store_true")
    route.add_argument("--swim", action="store_true")
    route.add_argument("--lens", type=int, choices=range(1, 51), metavar="1..50")
    route.add_argument("--story", type=int, choices=range(1, 51), metavar="1..50")
    route.add_argument("--duet", type=int, choices=range(1, 22), metavar="1..21")
    route.add_argument(
        "--day-cycle", action="store_true", help="Show a full day over the lagoon"
    )
    parser.add_argument("--frames", type=int)
    parser.add_argument("--output", type=Path, default=Path("build/moon-thread.mp4"))
    args = parser.parse_args()
    if args.frames is None:
        args.frames = 5460 if args.deep else 3900
        if args.wander:
            args.frames = 5400
        if args.city:
            args.frames = 1050
        if args.bedroom:
            args.frames = 840
        if args.swim:
            args.frames = 816
        if args.lens:
            args.frames = 420
        if args.story:
            args.frames = 660
        if args.duet:
            args.frames = 240
        if args.day_cycle:
            args.frames = 900
    if not 60 <= args.frames <= 100000:
        parser.error("Choose between 60 and 100000 frames")
    game = [
        MOON,
        "--headless",
        "--width=1920",
        "--height=1080",
        f"--record={args.frames}",
    ]
    if args.swim:
        game.append("--swim")
    elif args.bedroom:
        game.append("--bedroom")
    elif args.city:
        game.append("--city")
    elif args.day_cycle:
        game.extend(["--day-cycle", "--replay", "--camera=1,3,-4,0,6.6,-14"])
    elif args.story:
        game.append(f"--story={args.story}")
    elif args.duet:
        game.append(f"--duet={args.duet}")
    else:
        game.append("--replay")
    if args.deep:
        game.append("--deep")
    if args.wander:
        game.append("--wander")
    if args.lens:
        game.append(f"--lens={args.lens}")
    if (
        not args.hud
        and not args.lens
        and not args.story
        and not args.duet
        and not args.city
        and not args.bedroom
    ):
        game.append("--no-hud")
    common = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y"]
    with TemporaryDirectory(dir="build") as directory:
        video = Path(directory) / "silent.mp4"
        encode = [
            *common,
            "-f",
            "rawvideo",
            "-pix_fmt",
            "rgba",
            "-s",
            "1920x1080",
            "-framerate",
            "60",
            "-i",
            "pipe:0",
            "-c:v",
            "libx264",
            "-pix_fmt",
            "yuv420p",
            "-preset",
            "veryfast",
            "-crf",
            "16",
            "-an",
            video,
        ]
        with subprocess.Popen(game, stdout=subprocess.PIPE) as replay:
            try:
                subprocess.run(encode, stdin=replay.stdout, check=True)
            finally:
                if replay.stdout:
                    replay.stdout.close()
            if replay.wait():
                raise RuntimeError("Game capture failed")
        audio = Path("build/soundtrack.f32le")
        if audio.stat().st_size != args.frames * 735 * 4:
            raise RuntimeError("Audio duration does not match the animation")
        fade = args.frames / 60 - 1
        subprocess.run(
            [
                *common,
                "-i",
                video,
                "-f",
                "f32le",
                "-ar",
                "44100",
                "-ac",
                "1",
                "-i",
                audio,
                "-c:v",
                "copy",
                "-c:a",
                "aac",
                "-b:a",
                "160k",
                "-af",
                f"afade=t=out:st={fade}:d=1",
                "-movflags",
                "+faststart",
                args.output,
            ],
            check=True,
        )
    print(args.output)


if __name__ == "__main__":
    main()
