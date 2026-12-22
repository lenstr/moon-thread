#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# ///
"""Record selected wildlife stories explicitly. No network calls during a build."""

import argparse
import base64
import hashlib
import io
import json
import math
import os
import subprocess
import urllib.request
import wave
from pathlib import Path
from typing import Any

from prepare import install
from web_audio import encode, prepare_encoder

ASSETS = Path("assets")
AUDIO = ASSETS / "audio"
RATE = 22050


def request_audio(config: dict[str, Any], role: dict[str, Any], line: str) -> bytes:
    voice = config["speakers"][role["speaker"]]
    endpoint = config["endpoint"].format(voice_id=voice)
    options = {
        "text": f"[{role['direction']}] {line}",
        "model_id": config["model_id"],
        "language_code": config["language_code"],
        "voice_settings": config["voice_settings"],
        "seed": role["seed"],
    }
    request = urllib.request.Request(
        f"https://api.elevenlabs.io{endpoint}?output_format={config['output_format']}",
        headers={
            "Content-Type": "application/json",
            "xi-api-key": os.environ["ELEVENLABS_API_KEY"],
        },
        data=json.dumps(options).encode(),
    )
    with urllib.request.urlopen(request, timeout=100) as response:
        return response.read()


def finish(source: bytes, pitch: float, pace: float) -> bytes:
    """Adjust acting pitch in semitones, keep a separate speaking tempo."""
    ratio = 2 ** (pitch / 12)
    colour = [
        "highpass=f=70",
        "apad=pad_dur=0.16",
        f"asetrate={round(44100 * ratio)}",
        "aresample=44100",
        f"atempo={pace / ratio:.6f}",
    ]
    command = [
        "ffmpeg",
        "-nostdin",
        "-hide_banner",
        "-f",
        "mp3",
        "-i",
        "pipe:0",
        "-ac",
        "1",
        "-af",
    ]
    # Use one gain for the whole line to preserve breaths and dynamics.
    measure = subprocess.run(
        [
            *command,
            ",".join([*colour, "loudnorm=print_format=json"]),
            "-f",
            "null",
            "-",
        ],
        input=source,
        capture_output=True,
        check=True,
    )
    report = measure.stderr.decode()
    stats, _ = json.JSONDecoder().raw_decode(report, report.rindex("{"))
    gain = min(-17.5 - float(stats["input_i"]), -2.0 - float(stats["input_tp"]))
    if not math.isfinite(gain):
        raise ValueError("Empty voice recording")
    filters = [
        *colour,
        f"volume={gain:.3f}dB",
        "afade=in:d=0.006",
        f"aresample={RATE}",
    ]
    pcm = subprocess.check_output(
        [*command, ",".join(filters), "-loglevel", "error", "-f", "s16le", "pipe:1"],
        input=source,
    )
    if not RATE * 2 < len(pcm) <= RATE * 22:
        raise ValueError("Expected between one and eleven seconds of dialogue")
    stream = io.BytesIO()
    with wave.open(stream, "wb") as track:
        track.setnchannels(1)
        track.setsampwidth(2)
        track.setframerate(RATE)
        track.writeframes(pcm)
    return stream.getvalue()


def main() -> None:
    config = json.loads((AUDIO / "voices.json").read_text())
    animals = json.loads((ASSETS / "fauna.json").read_text())
    lines = {animal["id"]: animal["story"] for animal in animals}
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("animal", nargs="+", choices=list(lines))
    parser.add_argument(
        "--takes", type=Path, help="Use existing MP3 takes without calling ElevenLabs"
    )
    args = parser.parse_args()
    library = prepare_encoder()
    for name in dict.fromkeys(args.animal):
        role = config["roles"][name]
        if args.takes:
            source = (args.takes / f"{name}.mp3").read_bytes()
        else:
            source = request_audio(config, role, lines[name])
        data = finish(source, role["pitch"], role["pace"])
        path = AUDIO / "voices" / f"{name}.wav"
        install(path, data)
        encoded = encode(path, library, dialogue=True)
        role["line_hash"] = hashlib.sha256(lines[name].encode()).hexdigest()
        checksum = base64.b64encode(hashlib.sha256(encoded).digest()).decode()
        role["web_integrity"] = "sha256-" + checksum
        settings = json.dumps(config, indent=2, ensure_ascii=False) + "\n"
        install(AUDIO / "voices.json", settings.encode())
        print(f"{path}: {(len(data) - 44) / (RATE * 2):.2f} s")


if __name__ == "__main__":
    main()
