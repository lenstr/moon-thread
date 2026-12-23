#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# ///
"""Regression checks for the local test selector. No game or network needed."""

import subprocess
import unittest
from contextlib import chdir
from pathlib import Path
from tempfile import TemporaryDirectory

from check import GROUPS, changed_files, commands, selection


class SelectionTests(unittest.TestCase):
    def test_suites_exist_and_share_one_build_graph(self):
        import tomllib

        available = tomllib.loads(Path("mise.toml").read_text())["tasks"]
        tasks, models = selection(set(), set(), also=tuple(GROUPS))
        self.assertTrue(set(GROUPS) <= available.keys())
        self.assertEqual(len(commands(tasks, models)), 2)
        self.assertNotIn("verify-voices", tasks)
        self.assertIn("verify-fauna", tasks)

    def test_docs_do_not_start_the_game(self):
        for paths in (
            set(),
            {"AGENTS.md", "docs/engine.md", "docs/screenshots/swim.png"},
        ):
            self.assertEqual(commands(*selection(paths, set())), [])

    def test_swimming(self):
        tasks, models = selection(
            {
                "src/tail.odin",
                "src/game.odin",
                "src/companion.odin",
                "src/ocean.wgsl",
                "tools/characters.py",
                "src/swimming_test.odin",
                "docs/engine.md",
            },
            set(),
        )
        self.assertEqual(tasks, {"smoke", "test", "test-gpu"})
        self.assertEqual(models, {"Ray", "Turtle", "Crab", "Jellyfish"})
        self.assertEqual(len(commands(tasks, models)), 1)

    def test_model_family_and_explicit_addition(self):
        tasks, models = selection({"tools/crustaceans.py"}, {"Whale"})
        self.assertEqual(models, {"Crab", "Shrimp", "Lobster", "Hermit", "Whale"})
        self.assertNotIn("verify-fauna", tasks)

    def test_mixed_change_preserves_boundaries(self):
        tasks, _ = selection(
            {
                "assets/audio/voices/Ray.wav",
                "web/touch.js",
                "pwa/sw.js",
                "tools/bundle.py",
            },
            set(),
        )
        self.assertTrue(
            {"verify-voices", "verify-mobile", "verify-pwa", "verify-app"} <= tasks
        )
        self.assertNotIn("verify-fauna", tasks)

    def test_full_suites_subsume_samples_and_isolate_benchmark(self):
        tasks, models = selection(
            {
                "assets/fauna.json",
                "src/companion.odin",
                "web/voices.js",
                "src/ocean.wgsl",
            },
            {"Ray"},
            also=("verify",),
        )
        self.assertEqual(models, set())
        self.assertEqual(
            tasks, {"verify", "verify-web", "verify-fauna", "verify-mobile"}
        )
        jobs = commands(tasks, models)
        self.assertEqual(jobs[-1], ["mise", "run", "verify"])
        self.assertEqual(len(jobs), 2)

    def test_test_only_and_new_game_file(self):
        self.assertEqual(selection({"src/game_test.odin"}, set())[0], {"test"})
        self.assertEqual(selection({"src/new.odin"}, set())[0], {"test", "smoke"})
        self.assertIn("verify-build", selection({"tools/incremental.py"}, set())[0])

    def test_git_includes_staged_unstaged_renamed_and_new(self):
        def git(*args: str) -> None:
            subprocess.run(["git", *args], check=True, stdout=subprocess.DEVNULL)

        with TemporaryDirectory() as root, chdir(root):
            git("init", "--quiet")
            Path("old").write_text("one")
            Path("unstaged").write_text("two")
            git("add", "old", "unstaged")
            # A tree is sufficient. No commits, hooks, identity or signing.
            base = subprocess.check_output(["git", "write-tree"], text=True).strip()
            git("mv", "old", "renamed")
            Path("unstaged").write_text("changed")
            Path("new file").touch()
            self.assertEqual(
                changed_files(base), {"old", "renamed", "unstaged", "new file"}
            )


if __name__ == "__main__":
    unittest.main()
