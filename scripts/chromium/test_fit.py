#!/usr/bin/env python3
"""Tests of fit.sh: whether make dev knows from which code the engine is. The engine here is made up, and so is its build."""
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import unittest

HERE = pathlib.Path(__file__).resolve().parent
PATCH = "--- a/chrome/tabs.cc\n+++ b/chrome/tabs.cc\n@@ -1,3 +1,3 @@\n one\n-two\n+{}\n three\n"
# Says how much there is to do from a file, and notes each build.
SISO = '#!/bin/sh\nprintf "\\r 0.1s Build Succeeded: %s steps - 1/s\\n" "$(cat "$CHROMIUM_ROOT/steps")"\n'
NINJA = '#!/bin/sh\necho build >>"$CHROMIUM_ROOT/did"\n[ ! -e "$CHROMIUM_ROOT/broken" ] || { echo "tabs.cc:2: error: no"; exit 1; }\n'
GN = '#!/bin/sh\necho gn >>"$CHROMIUM_ROOT/did"\n'


# The scripts use what only macOS has, such as caffeinate.
@unittest.skipUnless(sys.platform == "darwin", "Chromium is only built on a Mac")
class Fit(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.repo, self.root = pathlib.Path(folder.name, "repo"), pathlib.Path(folder.name, "engine")
        self.source = self.root / "src"
        shutil.copytree(HERE, self.repo / "scripts/chromium")
        self.write(self.repo / "chromium/VERSION", "1.2.3.4\n")
        self.write(self.repo / "chromium/args/common.gn", "is_debug = false\n")
        self.write(self.repo / "chromium/selancar/hooks.h", "// ours\n")
        self.write(self.repo / "chromium/patches/chrome-tabs.cc.patch", PATCH.format("ours"))
        self.write(self.source / "chrome/VERSION", "MAJOR=1\nMINOR=2\nBUILD=3\nPATCH=4\n")
        self.write(self.source / "chrome/tabs.cc", "one\ntwo\nthree\n")
        self.write(self.source / "chrome/other.cc", "other\n")
        self.git(self.source)
        self.write(self.source / "third_party/ffmpeg/codec.c", "codec\n")
        self.git(self.source / "third_party/ffmpeg")
        self.write(self.source / "out/arm64/Chromium.app/here", "")
        self.write(self.source / "out/arm64/build.ninja", "")
        self.write(self.root / "steps", "3")
        self.write(self.root / "metal/metal", "", 0o755)
        for name, text in {"autoninja": NINJA, "gn": GN, "siso": SISO}.items():
            self.write(self.root / "depot_tools" / name, text, 0o755)

    def write(self, path, text, mode=0o644):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        path.chmod(mode)

    def git(self, folder):
        tell = ["git", "-C", str(folder), "-c", "user.name=nobody", "-c", "user.email=nobody@example.com", "-c", "commit.gpgsign=false"]
        subprocess.run([*tell[:3], "init", "-q"], check=True)
        subprocess.run([*tell, "add", "."], check=True)
        subprocess.run([*tell, "commit", "-qm", "one"], check=True)

    def run_script(self, name, *arguments, person=True):
        environment = {
            "PATH": os.environ["PATH"], "HOME": str(self.root), "CHROMIUM_ROOT": str(self.root), "METAL_TOOLS": str(self.root / "metal"),
            "SISO": str(self.root / "depot_tools/siso"), "MIN_FREE_WORK": "0", "MIN_FREE_SYSTEM": "0", "CONTINUE_ABOVE": "0",
            "PAUSE_BELOW": "0", **({"SELANCAR_BUILDS_ENGINE": "1"} if person else {})}
        done = subprocess.run(
            ["/bin/bash", str(self.repo / "scripts/chromium" / name), *arguments], env=environment, capture_output=True, text=True,
            stdin=subprocess.DEVNULL)
        return done.returncode, done.stdout + done.stderr

    def fit(self, **more):
        return self.run_script("fit.sh", "arm64", **more)

    def built(self):
        for script in ("patch.sh",), ("build.sh", "arm64"):
            code, said = self.run_script(*script)
            self.assertEqual(code, 0, said)
        (self.root / "did").unlink()

    def did(self):
        did = self.root / "did"
        return did.read_text().split() if did.exists() else []

    def change(self, word="newer"):
        self.write(self.repo / "chromium/patches/chrome-tabs.cc.patch", PATCH.format(word))

    def test_without_an_engine_the_app_goes_on_without_it(self):
        shutil.rmtree(self.source / "out")
        code, said = self.fit()
        self.assertEqual(code, 3)
        self.assertIn("There is no Chromium", said)

    def test_an_engine_from_this_code_is_used_without_a_word(self):
        self.built()
        self.assertEqual(self.fit(), (0, ""))
        self.assertEqual(self.did(), [])

    def test_an_engine_nobody_knows_the_code_of_is_not_used(self):
        self.built()
        (self.root / "put-in").unlink()
        code, said = self.fit()
        self.assertEqual((code, self.did()), (1, []))
        self.assertIn("edits that are not saved", said)

    def test_a_small_change_is_built_at_once_and_touches_only_what_differs(self):
        self.built()
        before = (self.source / "selancar/hooks.h").stat().st_mtime_ns
        self.change()
        code, said = self.fit()
        self.assertEqual((code, self.did()), (0, ["build"]), said)
        self.assertEqual(said.count("\n"), 1)
        self.assertIn("Building 3 parts", said)
        self.assertEqual((self.source / "chrome/tabs.cc").read_text(), "one\nnewer\nthree\n")
        self.assertEqual((self.source / "selancar/hooks.h").stat().st_mtime_ns, before)
        self.assertEqual(self.fit(), (0, ""))

    def test_a_patch_that_is_gone_gives_the_file_its_first_state_back(self):
        self.built()
        (self.repo / "chromium/patches/chrome-tabs.cc.patch").unlink()
        self.assertEqual(self.fit()[0], 0)
        self.assertEqual((self.source / "chrome/tabs.cc").read_text(), "one\ntwo\nthree\n")

    def test_a_large_change_is_never_begun(self):
        self.built()
        self.change()
        self.write(self.root / "steps", "40000")
        for _ in range(2):
            code, said = self.fit()
            self.assertEqual((code, self.did()), (1, []), said)
            self.assertIn("scripts/chromium/build.sh arm64", said)
            self.assertIn("--webkit", said)

    def test_another_version_or_other_settings_are_a_full_build(self):
        self.built()
        self.write(self.repo / "chromium/args/common.gn", "is_debug = true\n")
        code, said = self.fit()
        self.assertEqual((code, self.did()), (1, []))
        self.assertIn("settings", said)
        self.write(self.repo / "chromium/VERSION", "1.2.3.5\n")
        code, said = self.fit()
        self.assertEqual((code, self.did()), (1, []))
        self.assertIn("scripts/chromium/fetch.sh", said)

    def test_edits_in_the_source_are_never_written_over(self):
        self.built()
        self.write(self.source / "chrome/other.cc", "an hour of work\n")
        self.change()
        code, said = self.fit()
        self.assertEqual((code, self.did()), (1, []))
        self.assertIn("patch.sh --export", said)
        self.assertEqual((self.source / "chrome/other.cc").read_text(), "an hour of work\n")
        self.assertEqual((self.source / "chrome/tabs.cc").read_text(), "one\nours\nthree\n")

    def test_a_patch_that_does_not_fit_leaves_the_source_as_it_was(self):
        self.built()
        self.write(self.repo / "chromium/patches/chrome-other.cc.patch", PATCH.format("x").replace("tabs", "other"))
        code, said = self.fit()
        self.assertEqual((code, self.did()), (1, []))
        self.assertIn("CONFLICT: chrome-other.cc.patch", said)
        self.assertEqual((self.source / "chrome/tabs.cc").read_text(), "one\nours\nthree\n")

    def test_a_build_that_fails_is_said_and_the_engine_is_not_used(self):
        self.built()
        self.change()
        self.write(self.root / "broken", "")
        for _ in range(2):
            code, said = self.fit()
            self.assertEqual(code, 1)
            self.assertIn("tabs.cc:2: error: no", said)
        (self.root / "broken").unlink()
        self.assertEqual(self.fit()[0], 0)

    def test_nothing_is_touched_while_another_build_runs(self):
        self.built()
        self.change()
        self.write(self.root / "building", str(os.getpid()))
        code, said = self.fit()
        self.assertEqual((code, self.did()), (1, []))
        self.assertIn("being built right now", said)
        self.assertEqual(self.run_script("patch.sh", "--renew")[0], 1)
        self.assertEqual((self.source / "chrome/tabs.cc").read_text(), "one\nours\nthree\n")

    def test_a_script_or_an_ai_never_begins_a_build(self):
        self.built()
        self.change()
        code, said = self.fit(person=False)
        self.assertEqual((code, self.did()), (1, []))
        self.assertIn("Only a person", said)
        self.assertEqual((self.source / "chrome/tabs.cc").read_text(), "one\nours\nthree\n")


if __name__ == "__main__":
    unittest.main()
