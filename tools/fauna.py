#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# ///
"""Bake the single archive shared by the dive and the magnifying glass."""

import json
from collections.abc import Callable
from math import isfinite, sqrt
from pathlib import Path

import crustaceans
import marine_mammals
import molluscs
import pelagic
import reef_fish
import tidepool
from characters import Mesh
from prepare import atomic_output
from sea_shapes import EYELID

ASSETS = Path(__file__).resolve().parents[1] / "assets"
type Sculpt = Callable[[Mesh], None]

SCULPTORS: dict[str, Sculpt] = {
    "Fish": reef_fish.butterfly,
    "Clownfish": reef_fish.clownfish,
    "Puffer": reef_fish.puffer,
    "Boxfish": reef_fish.boxfish,
    "Tang": reef_fish.tang,
    "Angelfish": reef_fish.angel,
    "Lionfish": reef_fish.lionfish,
    "Wrasse": reef_fish.wrasse,
    "Angler": reef_fish.angler,
    "Hatchetfish": reef_fish.hatchetfish,
    "Moray": pelagic.moray,
    "Hammerhead": pelagic.hammerhead,
    "Swordfish": pelagic.swordfish,
    "Sailfish": pelagic.sailfish,
    "Sunfish": pelagic.sunfish,
    "Shark": pelagic.shark,
    "Sawfish": pelagic.sawfish,
    "Flounder": pelagic.flounder,
    "FlyingFish": pelagic.flying_fish,
    "SeaSnake": pelagic.sea_snake,
    "Dolphin": marine_mammals.dolphin,
    "Beluga": marine_mammals.beluga,
    "Narwhal": marine_mammals.narwhal,
    "Walrus": marine_mammals.walrus,
    "Seal": marine_mammals.seal,
    "Orca": marine_mammals.orca,
    "Otter": marine_mammals.otter,
    "SeaLion": marine_mammals.sea_lion,
    "Dugong": marine_mammals.dugong,
    "Crab": crustaceans.crab,
    "Shrimp": crustaceans.shrimp,
    "Lobster": crustaceans.lobster,
    "Hermit": crustaceans.hermit,
    "Octopus": molluscs.octopus,
    "Squid": molluscs.squid,
    "Cuttlefish": molluscs.cuttlefish,
    "Nautilus": molluscs.nautilus,
    "SeaSnail": molluscs.sea_snail,
    "SeaBunny": molluscs.sea_bunny,
    "Clam": molluscs.clam,
    "Starfish": tidepool.starfish,
    "Seahorse": tidepool.seahorse,
    "Urchin": tidepool.urchin,
    "SeaDragon": tidepool.sea_dragon,
    "CombJelly": tidepool.comb_jelly,
}


def normalize(mesh: Mesh) -> None:
    """Centre the animal in a unit ball. World and lens radii are in the catalogue."""
    data = mesh.vertices
    if (
        not mesh.count
        or not mesh.solid
        or mesh.translucent
        or not all(map(isfinite, data))
    ):
        raise ValueError("Invalid animal geometry")
    axes = [data[i::16] for i in range(3)]
    cx, cy, cz = [(min(axis) + max(axis)) / 2 for axis in axes]
    radius = sqrt(
        max(
            (x - cx) ** 2 + (y - cy) ** 2 + (z - cz) ** 2
            for x, y, z in zip(*axes, strict=True)
        )
    )
    for i in range(0, len(data), 16):
        data[i] = (data[i] - cx) / radius
        data[i + 1] = (data[i + 1] - cy) / radius
        data[i + 2] = (data[i + 2] - cz) / radius
        if data[i + 13] > EYELID - 0.5:
            data[i + 6] /= radius
            data[i + 7] /= radius
            data[i + 13] = EYELID + (data[i + 13] - EYELID) / radius


def main() -> None:
    entries = json.loads((ASSETS / "fauna.json").read_text())
    # Five models already have dedicated animation rigs in the story.
    # The detailed butterflyfish follows the new inhabitants in the archive.
    names = [entry["id"] for entry in entries[6:]] + [entries[4]["id"]]
    if set(names) != SCULPTORS.keys() or len(set(names)) != len(names):
        raise ValueError("Every animal in the catalogue needs its own model")
    total = 0
    with atomic_output(ASSETS / "wildlife.mesh") as stream:
        for name in names:
            mesh = Mesh()
            SCULPTORS[name](mesh)
            normalize(mesh)
            total += mesh.count
            print(name, end=" ")
            mesh.write(stream, 32_000)
        print(f"Wildlife: {len(names)} models, {total:,} vertices")


if __name__ == "__main__":
    main()
