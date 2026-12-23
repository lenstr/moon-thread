"""One writer per checkout. A step is reusable only with all its original bytes."""

import hashlib
import json
import subprocess
import sys
import time
from collections.abc import Callable, Iterable, Iterator
from contextlib import contextmanager
from pathlib import Path
from typing import Any

from prepare import install

STATE = Path("build/steps.json")


class Build:
    def __init__(self, lock: int) -> None:
        self.lock = lock
        try:
            state = json.loads(STATE.read_bytes())
            self.steps = state["steps"]
            self.files = state["files"]
        except (OSError, ValueError, KeyError, TypeError):
            self.steps = {}
            self.files = {}

    def save(self) -> None:
        state = {"steps": self.steps, "files": self.files}
        install(STATE, json.dumps(state, sort_keys=True).encode())

    def run(self, command: list[str], **kwargs: Any) -> None:
        # If the driver is killed, writers retain the lock until they finish.
        if sys.platform != "win32":
            kwargs["pass_fds"] = (self.lock,)
        subprocess.run(command, check=True, **kwargs)

    def digest(self, path: Path) -> str:
        stat = path.stat()
        key = str(path)
        # Replacing a file or restoring mtime after writing changes inode or
        # ctime. Avoid rereading half a GiB of unchanged local buffers.
        identity = [
            stat.st_dev,
            stat.st_ino,
            stat.st_size,
            stat.st_mtime_ns,
            stat.st_ctime_ns,
        ]
        if key in self.files and self.files[key][0] == identity:
            return self.files[key][1]
        with path.open("rb") as stream:
            checksum = hashlib.file_digest(stream, "sha256").hexdigest()
        self.files[key] = [identity, checksum]
        return checksum

    def snapshot(self, paths: Iterable[Path]) -> dict[str, str]:
        return {str(path): self.digest(path) for path in paths}

    def step(
        self,
        name: str,
        inputs: Iterable[Path],
        outputs: Iterable[Path] | Callable[[], Iterable[Path]],
        action: Callable[[], None],
        options: Iterable[str] = (),
    ) -> None:
        sources = list(inputs)
        signature = self.snapshot(sources)
        options = list(options)
        previous = self.steps.get(name)
        if (
            previous
            and previous["inputs"] == signature
            and previous["options"] == options
        ):
            try:
                # Check the stored output list before reading a generated
                # index that may itself be corrupt or missing.
                known = previous["outputs"]
                if self.snapshot(Path(path) for path in known) == known:
                    expected = outputs() if callable(outputs) else outputs
                    if {str(path) for path in expected} == known.keys():
                        return
            except FileNotFoundError:
                pass
        start = time.perf_counter()
        action()
        if self.snapshot(sources) != signature:
            raise RuntimeError(f"Inputs changed while building {name}. Run again.")
        result = self.snapshot(outputs() if callable(outputs) else outputs)
        if not result:
            raise RuntimeError(f"No outputs for {name}")
        self.steps[name] = {"inputs": signature, "options": options, "outputs": result}
        print(f"Built {name} in {time.perf_counter() - start:.3f}s", flush=True)


@contextmanager
def locked_build() -> Iterator[Build]:
    STATE.parent.mkdir(exist_ok=True)
    with Path("build/steps.lock").open("a+b") as lock:
        if sys.platform == "win32":
            import msvcrt

            msvcrt.locking(lock.fileno(), msvcrt.LK_LOCK, 1)
        else:
            import fcntl

            fcntl.flock(lock, fcntl.LOCK_EX)
        build = Build(lock.fileno())
        yield build
        build.save()
