"""Record procedural reef inputs alongside the original desktop mesh."""

from enum import IntEnum
from pathlib import Path
from struct import pack

from prepare import atomic_output

OUTPUT = Path(__file__).resolve().parents[1] / "build/reef"
VERTEX_BYTES = 64
BLOCK_BYTES = 1024 * 1024
HEADER = 12


class Shape(IntEnum):
    # Shared with src/reef_codec.odin. Plain patches preserve every float.
    PLAIN = 0
    ROCK = 1
    BULB = 2
    TUBE = 3
    PETAL = 4
    KELP = 5
    CAP = 6
    SAND = 7


class ReefProgram:
    """Each frame fits the same 1 MiB scratch space before and after expansion."""

    def __init__(self) -> None:
        self.parts: list[str] = []
        self.end = 0
        self.output = bytearray()
        self.block = bytearray()
        self.vertices = 0

    def flush(self) -> None:
        if self.block:
            self.output.extend(pack("<I", len(self.block)))
            self.output.extend(self.block)
            self.vertices = 0
            self.block.clear()

    def emit(self, shape: Shape, count: int, data: bytes) -> None:
        if count <= 0 or count * VERTEX_BYTES > BLOCK_BYTES:
            raise ValueError(f"Oversized reef primitive: {shape.name} ({count})")
        size = len(data) + HEADER
        if size > BLOCK_BYTES or size % 4:
            raise ValueError("Invalid reef record")
        if (
            len(self.block) + size > BLOCK_BYTES
            or (self.vertices + count) * VERTEX_BYTES > BLOCK_BYTES
        ):
            self.flush()
        self.block.extend(pack("<III", shape, count, len(data)))
        self.block.extend(data)
        self.vertices += count
        self.end += count

    def plain(self, end: int) -> None:
        # The Odin baker fills the gaps directly from the native vertex data,
        # using the same lossless byte planes as the individual actors.
        if self.end > end:
            raise ValueError("Overlapping reef records")
        while self.end < end:
            count = min((BLOCK_BYTES - HEADER) // VERTEX_BYTES, end - self.end)
            self.emit(Shape.PLAIN, count, bytes(count * VERTEX_BYTES))

    def record(self, first: int, count: int, shape: Shape, *values: float) -> None:
        self.plain(first)
        self.emit(shape, count, pack(f"<{len(values)}f", *values))

    def finish_section(self, name: str, end: int) -> None:
        self.plain(end)
        self.flush()
        self.parts.append(name)
        with atomic_output(OUTPUT / name) as file:
            file.write(self.output)
        self.output.clear()

    def finish(self) -> None:
        with atomic_output(OUTPUT / "sections") as file:
            file.write("\n".join(self.parts).encode("ascii"))
