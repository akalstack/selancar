#!/usr/bin/env python3
"""Tests of the test runner itself. Runs with make test, in about a second."""
import contextlib
import datetime
import glob
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(1, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import rights
import kept_build
import run

NAME = "NuaTests.AppTests/TabsAndSplitTests/`a page moves`()/TabsAndSplitTests.swift:78:10"


def event(kind, test=None, at=1.0, **more):
    return json.dumps({"kind": "event", "payload": {"kind": kind, "testID": test, "instant": {"absolute": at}, "messages": [], **more}})


class Rights(unittest.TestCase):
    """When the app gets its own part of the Keychain. The profile and the team are made up."""
    now = datetime.datetime(2027, 1, 1)
    usual = {"com.apple.security.device.camera": True}

    def profile(self, **changes):
        return {
            "ExpirationDate": datetime.datetime(2030, 1, 1), "DeveloperCertificates": [b"mine"], "ProvisionsAllDevices": True,
            "Entitlements": {
                "com.apple.application-identifier": "MADEUPTEAM.com.akalstack.selancar",
                "com.apple.developer.team-identifier": "MADEUPTEAM", "keychain-access-groups": ["MADEUPTEAM.*"],
            }, **changes}

    def test_a_profile_that_fits_gives_the_part_and_keeps_the_usual_rights(self):
        found = rights.rights(self.profile(), b"mine", "com.akalstack.selancar", self.usual, self.now)
        self.assertEqual(
            found["keychain-access-groups"],
            ["MADEUPTEAM.com.akalstack.selancar.sign-in", "MADEUPTEAM.com.akalstack.selancar.webauthn"])
        self.assertEqual(found["com.apple.application-identifier"], "MADEUPTEAM.com.akalstack.selancar")
        self.assertTrue(found["com.apple.security.device.camera"])

    def test_macos_would_not_start_these_so_the_app_goes_without(self):
        fits = (self.profile(), b"mine", "com.akalstack.selancar")
        for profile, certificate, bundle in [
            (self.profile(ExpirationDate=self.now), *fits[1:]), (fits[0], b"another", fits[2]),
            (fits[0], fits[1], "com.example.other"), (self.profile(ProvisionsAllDevices=False), *fits[1:]),
            (self.profile(Entitlements={**fits[0]["Entitlements"], "keychain-access-groups": ["MADEUPTEAM.else"]}), *fits[1:]),
        ]:
            with self.assertRaises(ValueError):
                rights.rights(profile, certificate, bundle, self.usual, self.now)


class Failures(unittest.TestCase):
    def test_the_same_failure_is_shown_once(self):
        def failure(text):
            return {"issue": {"sourceLocation": {"filePath": "A.swift", "line": 7}}, "messages": [{"text": text}]}

        lines = run.swift_failure(NAME, [failure("no")] * 300 + [failure("never")], "app.log").lines
        self.assertEqual(lines, ["A.swift:7  no  (300 times)", "A.swift:7  never"])


    def test_errors_of_the_compiler_are_found_in_color_and_in_macros(self):
        with tempfile.NamedTemporaryFile("w", suffix=".log") as log:
            log.write(
                "error: SwiftCompile normal arm64 A.swift failed with a nonzero exit code. Command line: swift\n"
                "/a/B.swift:3:4: \x1b[1;31merror: \x1b[1;39mcannot find 'x'\x1b[0;0m\n"
                "macro expansion #expect:2:3: error: call can throw\n`- /a/C.swift:9:1: note: expanded code originates here\n"
            )
            log.flush()
            found = run.compiler_errors(log.name)
        self.assertEqual(found[0], "/a/B.swift:3:4: error: cannot find 'x'")
        self.assertIn("/a/C.swift:9:1", found[2])
        self.assertEqual(len(found), 3)


class Choosing(unittest.TestCase):
    map = run.Map()

    def needs(self, path):
        return self.map.needs(path)[0]

    def test_what_nobody_knows_runs_everything(self):
        for path in ["Package.swift", "Makefile", "scripts/core.sh", "scripts/testing/run.py", "new/folder.txt", "Sources/New/File.swift"]:
            self.assertEqual(self.needs(path), list(self.map.groups), path)

    def test_the_longest_match_counts(self):
        self.assertEqual(self.needs("Sources/NuaCore/TabList.swift"), ["rules", "window", "ai"])
        self.assertEqual(self.needs("Sources/NuaCore/Import/ZipFile.swift"), ["rules", "window"])

    def test_a_test_needs_itself_and_a_helper_all_who_use_it(self):
        self.assertEqual(self.needs("Tests/NuaTests/MovementTests.swift"), ["movement"])
        self.assertEqual(self.needs("Tests/NuaCoreTests/TabListTests.swift"), ["rules"])
        self.assertEqual(self.needs("Tests/NuaTests/PretendAI.swift"), ["window", "movement", "ai"])

    def test_words_need_nothing(self):
        self.assertEqual(self.needs("README.md"), [])
        self.assertEqual(self.needs("docs/roadmap.md"), [])

    def test_a_built_app_is_only_suggested(self):
        groups, suggested, _ = self.map.needs("scripts/sign.sh")
        self.assertEqual((groups, suggested), ([], ["updates"]))

    def test_the_check_finds_what_is_missing(self):
        with tempfile.TemporaryDirectory() as root:
            for path in ["Tests/NuaTests/NewTests.swift", "Sources/Nua/New/View.swift"]:
                os.makedirs(os.path.dirname(os.path.join(root, path)))
                with open(os.path.join(root, path), "w") as file:
                    file.write("@Test func works() {}")
            problems = "\n".join(run.Map(root=root).problems())
        self.assertIn("NewTests.swift belongs to no group", problems)
        self.assertIn("Sources/Nua/New/ is missing", problems)
        self.assertIn("MovementTests, which is gone", problems)


class Names(unittest.TestCase):
    tests = run.Tests(run.Map())

    def test_several_names_are_one_run(self):
        both = self.tests.find_all("RoutineTests, TabsAndSplitTests/a page moves by its address")
        self.assertEqual(both.groups, ["window", "ai"])
        self.assertEqual(len(both.swift), len(self.tests.find("RoutineTests").swift) + 1)
        with_group = self.tests.find_all("rules,RoutineTests")
        self.assertEqual({test[0] for test in with_group.swift if "Core" in test[0]}, set(self.tests.map.files("rules")) & {test[0] for test in self.tests.swift})
        self.assertRaises(run.Problem, self.tests.find_all, "RoutineTests,updates")

    def test_a_name_can_be_a_group_a_file_or_words(self):
        self.assertEqual(self.tests.find("window").groups, ["window"])
        self.assertEqual(self.tests.find("RoutineTests").groups, ["ai"])
        self.assertEqual(self.tests.find("hostile").groups, ["core"])
        self.assertEqual(self.tests.find("updates").named, ["updates"])
        one = self.tests.find("TabsAndSplitTests/a page moves by its address")
        self.assertEqual((one.groups, len(one.swift)), (["window"], 1))

    def test_no_test_is_overlooked(self):
        written = 0
        for folder in ("NuaCoreTests", "NuaTests"):
            for path in glob.glob(os.path.join(run.ROOT, "Tests", folder, "*.swift")):
                with open(path) as file:
                    written += len(re.findall(r"^\s*@Test\b", file.read(), re.M))
        self.assertEqual(len(self.tests.swift), written)

    def test_a_wrong_name_fails_and_gives_an_idea(self):
        with self.assertRaisesRegex(run.Problem, "RoutineTests"):
            self.tests.find("RoutinTest")


class Reading(unittest.TestCase):
    def read(self, *lines):
        with tempfile.NamedTemporaryFile("w", suffix=".jsonl") as file:
            file.write("\n".join(lines) + "\n")
            file.flush()
            return run.read_events(file.name)

    def test_a_good_run(self):
        tests, failures, unfinished, ended = self.read(event("testStarted", NAME, 1), event("testEnded", NAME, 3), event("runEnded"))
        self.assertEqual((tests, failures, unfinished, ended), ({NAME: 2}, {}, [], True))

    def test_a_process_that_died_leaves_its_test_open(self):
        _, _, unfinished, ended = self.read(event("testStarted", NAME, 1), '{"cut')
        self.assertEqual((unfinished, ended), ([NAME], False))

    def test_a_failure_says_where_what_and_how_to_run_it_again(self):
        place = {"filePath": run.ROOT + "/Tests/NuaTests/TabsAndSplitTests.swift", "line": 80}
        issue = json.loads(event("issueRecorded", NAME, issue={"isFailure": True, "sourceLocation": place}))["payload"]
        issue["messages"] = [{"text": "Expectation failed: a == b"}, {"text": "a → 1"}]
        failure = run.swift_failure(NAME, [issue], os.path.join(run.LOGS, "app.log"))
        self.assertEqual(failure.name, "TabsAndSplitTests/a page moves()")
        self.assertEqual(failure.place, "Tests/NuaTests/TabsAndSplitTests.swift:80")
        self.assertIn("a → 1", "\n".join(failure.lines))
        self.assertEqual(failure.again, 'make test ONLY="TabsAndSplitTests/a page moves"')


    def test_a_data_race_fails_the_run_although_swift_only_warns(self):
        warning = "warning: data race detected: @MainActor function at Nua/Theme.swift:122 was not called on the main thread"
        with tempfile.NamedTemporaryFile("w", suffix=".log") as log:
            self.assertEqual(run.races(log.name), [])
            log.write(f"Test run started.\n{warning}\n{warning}\n")
            log.flush()
            self.assertEqual([failure.lines for failure in run.races(log.name)], [[warning]])


class Lanes(unittest.TestCase):
    def test_each_takes_about_as_long_and_nothing_is_lost(self):
        times = {"a": 60, "b": 30, "c": 20, "d": 10}
        self.assertEqual(run.lanes([*"abcd"], times, 2), [["a"], ["b", "c", "d"]])
        self.assertEqual(sorted(sum(run.lanes([*"abcdefg"], times, 3), [])), [*"abcdefg"])
        self.assertEqual(run.lanes(["new"], {}, 3), [["new"]])

    def test_new_times_come_to_the_old_ones(self):
        with tempfile.TemporaryDirectory() as folder, mock.patch.object(run, "LOGS", folder):
            run.keep_times({"a": 1.0, "b": 2.0})
            run.keep_times({"b": 3.0})
            self.assertEqual(run.past_times(), {"a": 1.0, "b": 3.0})
            self.assertEqual(os.listdir(folder), ["times.json"])

    def test_a_group_is_one_line_with_the_failures_of_all_lanes(self):
        one, two = run.Result("window", "2 tests", 3, ["bad"]), run.Result("window", "1 test", 4)
        result, ai = run.merged([run.Result("ai", "1 test", 5), one, two], ["window", "movement", "ai"])
        self.assertEqual((result.count, result.seconds, result.failures, ai.name), ("3 tests", 7, ["bad"], "ai"))

    def pretend(self, tests_map, ran, is_dark):
        def pretend(tests_map, groups, choice, scratch, name, files, without):
            ran.append((name, files))
            return [run.Result(group, "1 test") for group in groups]

        with tempfile.TemporaryDirectory() as folder, mock.patch.object(run, "run_swift", pretend), mock.patch.object(run, "is_dark", lambda: is_dark), mock.patch.object(run, "keep_awake", lambda: None), \
                mock.patch.object(run, "screen", contextlib.nullcontext), mock.patch.object(run, "LEFT", []) as left:
            run.run_app(tests_map, list(run.APP_GROUPS), None, folder)
            return left

    def test_with_a_dark_display_what_needs_it_is_named_and_not_run(self):
        tests_map, open_map, ran = run.Map(), [], []
        self.assertEqual(self.pretend(tests_map, open_map, is_dark=False), [])
        self.assertEqual(self.pretend(tests_map, ran, is_dark=True), tests_map.awake)
        every, some = ({path for _, files in lanes for path in files} for lanes in (open_map, ran))
        self.assertEqual({os.path.basename(path).removesuffix(".swift") for path in every - some}, {n for n in tests_map.awake if "/" not in n})

    def test_every_test_runs_in_one_lane_and_what_measures_runs_last(self):
        tests_map, ran = run.Map(), []

        self.pretend(tests_map, ran, is_dark=False)
        self.assertEqual(sorted(path for _, files in ran for path in files), sorted(path for group in run.APP_GROUPS for path in tests_map.files(group)))
        self.assertEqual({os.path.basename(path).removesuffix(".swift") for path in ran[-1][1]}, tests_map.alone)
        pairs = [[path for path in files if os.path.basename(path).removesuffix(".swift") in tests_map.pairs] for _, files in ran]
        pairs = [files for files in pairs if files]
        self.assertEqual({os.path.basename(path).removesuffix(".swift") for files in pairs for path in files}, tests_map.pairs)
        self.assertEqual(len(pairs), run.PAIRS)
        self.assertEqual(len(ran), run.LANES + 1)


class KeptBuild(unittest.TestCase):
    """What a build on GitHub may take from the one before."""

    def test_only_what_is_the_same_to_the_last_byte_gets_its_old_time(self):
        with tempfile.TemporaryDirectory() as root:
            def write(path, text, time):
                os.makedirs(os.path.dirname(os.path.join(root, path)), exist_ok=True)
                with open(os.path.join(root, path), "w") as file:
                    file.write(text)
                os.utime(os.path.join(root, path), ns=(time, time))

            time = lambda path: os.stat(os.path.join(root, path)).st_mtime_ns
            header = "core/NuaAI/NuaAIFFI.xcframework/a.h"
            subprocess.run(["git", "init", "-q", root], check=True)
            for path in ("Sources/a.swift", "Sources/b.swift", header):
                write(path, "one", 1_000)
            subprocess.run(["git", "-C", root, "add", "Sources"], check=True)
            self.assertEqual(kept_build.give_back_times(root), (0, 3))
            # A new checkout, with one changed file, one new one, and a header that is older than the kept build.
            write("Sources/a.swift", "one", 5_000)
            write("Sources/b.swift", "two", 5_000)
            write("Sources/c.swift", "one", 5_000)
            write(header, "two", 500)
            subprocess.run(["git", "-C", root, "add", "Sources"], check=True)
            self.assertEqual(kept_build.give_back_times(root), (1, 3))
            self.assertEqual(time("Sources/a.swift"), 1_000)
            self.assertTrue(all(time(path) > 5_000 for path in ("Sources/b.swift", "Sources/c.swift", header)))


class Engine(unittest.TestCase):
    """How the parts of the engine check are shared between starts of the app."""

    def test_every_part_runs_once_and_what_measures_runs_after_the_others(self):
        tests_map = run.Map()
        beside, alone = run.engine_starts(tests_map, {})
        parts = [part.split(":")[0] for start in beside + alone for part in start]
        self.assertEqual(set(parts), set(run.engine_parts()) - set(tests_map.engine["by name"]))
        self.assertEqual({part for part in parts if parts.count(part) > 1}, {"language"})
        self.assertEqual({part for start in alone for part in start}, set(tests_map.engine["measures"]))
        for part in tests_map.engine["own start"]:
            self.assertTrue(all(len(start) == 1 for start in beside if start[0].split(":")[0] == part), part)

    def test_the_longest_start_begins_first(self):
        beside, _ = run.engine_starts(run.Map(), {"bitwarden": 900})
        self.assertEqual(beside[0], ["bitwarden"])

    def test_a_part_can_be_asked_for_by_its_name(self):
        tests = run.Tests(run.Map())
        self.assertEqual(tests.find("engine/peek+links").named, ["engine", "peek", "links"])
        self.assertEqual(run.engine_starts(run.Map(), {}, ["peek"]), ([["peek"]], []))
        self.assertEqual(run.engine_starts(run.Map(), {}, ["realsites"]), ([["realsites"]], []))
        with self.assertRaisesRegex(run.Problem, "nothere"):
            tests.find("engine/nothere")


class Quiet(unittest.TestCase):
    """Nothing of a run reaches the person, and nothing of it stays."""

    def window(self, number, owner, level=0, process=1):
        return {"kCGWindowNumber": number, "kCGWindowOwnerName": owner, "kCGWindowOwnerPID": process, "kCGWindowLayer": level,
                "kCGWindowAlpha": 1.0, "kCGWindowBounds": {"Width": 260.0, "Height": 268.0}}

    def watched(self, before, after, log):
        with open(log, "w") as file:
            file.write("part proxy begins\nok       a page comes through the proxy (x)\n")
        shown, process = list(before), mock.Mock(pid=1)
        with mock.patch.dict(run.running, {process: (log, None)}, clear=True):
            watch = run.Watch(look=lambda: shown, started=lambda: {7: process})
            shown += after
            watch.once()
            watch.once()
        return watch.failures

    def test_a_message_of_macos_is_seen_also_before_a_check_has_begun(self):
        with tempfile.TemporaryDirectory() as folder, mock.patch.dict(run.running, {}, clear=True):
            log = os.path.join(folder, "core.log")
            open(log, "w").close()
            watch = run.Watch(look=list)
            watch.look = lambda: [self.window(1, "UserNotificationCenter", 8)]
            with mock.patch.dict(run.running, {mock.Mock(pid=1): (log, None)}):
                watch.once()
            self.assertEqual(len(watch.failures), 1)

    def test_a_message_of_macos_is_a_failure_that_names_the_check(self):
        with tempfile.TemporaryDirectory() as folder:
            log = os.path.join(folder, "engine-proxy.log")
            found = self.watched([], [self.window(1, "UserNotificationCenter", 8)], log)
            self.assertEqual(len(found), 1)
            self.assertIn("engine-proxy: in the part proxy, after the check \"a page comes through the proxy (x)\"", found[0].lines)
            # The person had this one open before, that is another app, and that is ours behind the desktop.
            self.assertEqual(self.watched([self.window(1, "UserNotificationCenter", 8)], [], log), [])
            self.assertEqual(self.watched([], [self.window(2, "Mail"), self.window(3, "Nua", -2147483643, 7)], log), [])
            self.assertEqual(len(self.watched([], [self.window(4, "Nua", 0, 7)], log)), 1)

    def test_the_windows_of_this_mac_can_be_read(self):
        if sys.platform == "darwin":
            self.assertTrue(all("kCGWindowNumber" in window for window in run.windows_on_screen()))

    def test_a_folder_goes_with_all_that_works_in_it(self):
        with run.own_folder() as (folder, _):
            left = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(60)", folder], start_new_session=True)
        self.assertNotEqual(left.wait(5), 0)
        self.assertFalse(os.path.exists(folder))

    def test_what_a_killed_run_left_goes_with_the_next_one(self):
        gone = subprocess.Popen(["true"])
        gone.wait()
        with tempfile.TemporaryDirectory() as folder, mock.patch.object(run, "temporary", lambda: folder), mock.patch.object(run, "SHARED", folder):
            mine, old = (os.path.join(folder, f"{run.FOLDERS}{number}-1") for number in (os.getpid(), gone.pid))
            os.makedirs(mine), os.makedirs(old)
            run.clean_leftovers()
            self.assertEqual((os.path.exists(mine), os.path.exists(old)), (True, False))

    def test_with_little_memory_one_runs_after_the_other(self):
        for memory, most in [(1 * run.GB, 1), (9 * run.GB, 3)]:
            places, now, seen = run.Places(3, memory=lambda memory=memory: memory, look_again=0.01), [], []

            def work():
                with places:
                    now.append(1)
                    seen.append(len(now))
                    time.sleep(0.05)
                    now.pop()

            run.side_by_side([lambda: (work(), run.Result("x"))[1]] * 6, quiet=True)
            self.assertEqual(max(seen), most)

    def test_every_failure_stands_at_the_end(self):
        with tempfile.TemporaryDirectory() as folder, mock.patch.object(run, "LOGS", folder), mock.patch.object(run, "say") as say:
            many = [run.Result("engine-a", failures=[run.Failure(f"check {number}") for number in range(30)]), run.Result("engine-b", failures=[run.Failure("the last")])]
            run.last_words(many, {})
        said = [call.args[0] for call in say.call_args_list]
        self.assertEqual(sum("check " in line for line in said), 30)
        self.assertEqual(said[-1], "  31. engine-b: the last")

    def test_after_a_part_that_crashes_the_app_starts_again_for_the_rest(self):
        asked = []

        def program(command, log, **_):
            parts = command[command.index("--parts") + 1].split(",")
            asked.append(parts)
            with open(log, "w") as file:
                for part in parts:
                    file.write(f"part {part} begins\n")
                    if part == "links":
                        return 133
                    file.write(f"part {part} took 1.0 s\n")
                file.write("2 of 2 checks passed\n")
            return 0

        with tempfile.TemporaryDirectory() as folder, mock.patch.object(run, "LOGS", folder), mock.patch.object(run, "program", program), \
                mock.patch.object(run, "say"), mock.patch.object(run, "engine_starts", lambda *_: ([["peek", "links", "input"]], [])), \
                mock.patch.object(run, "free_ports", lambda: 1), mock.patch.object(run, "own_folder", lambda: contextlib.nullcontext(("", {}))):
            results = run.run_engine(run.Map(), "app")
        self.assertEqual(asked, [["peek", "links", "input"], ["input"]])
        self.assertEqual([failure.name for result in results for failure in result.failures], ["It ended in the part links"])


class Remembering(unittest.TestCase):
    def test_after_a_merge_only_what_came_in_is_new(self):
        passed = [("on Monday", {"mine": "1", "theirs": "1", "gone": "1"})]
        after = {"mine": "1", "theirs": "2", "new": "1"}
        self.assertEqual(run.since_pass(["mine"], after, passed), ("on Monday", ["gone", "new", "theirs"]))
        # A conflict in one of mine counts as new too.
        self.assertEqual(run.since_pass(["mine", "other"], {**after, "other": "2"}, passed)[1], ["gone", "new", "other", "theirs"])

    def test_a_full_run_that_had_nothing_of_this_work_says_nothing(self):
        self.assertIsNone(run.since_pass(["mine"], {"mine": "2", "theirs": "1"}, [("on Monday", {"mine": "1", "theirs": "1"})]))
        self.assertIsNone(run.since_pass(["docs/words.md"], {"mine": "1"}, [("on Monday", {"mine": "1"})]))
        self.assertIsNone(run.since_pass(["mine"], {"mine": "1"}, []))

    def test_what_is_written_down_can_be_read_again(self):
        with tempfile.TemporaryDirectory() as folder, mock.patch.object(run, "passed_file", lambda code: os.path.join(folder, code)):
            run.remember(run.passed_file("a"), "on Monday", {"mine": "1"})
            with open(run.passed_file("old"), "w") as file:
                file.write("on Sunday, in 5 s")
            self.assertEqual(run.passes(), [("on Monday", {"mine": "1"})])
            with mock.patch.object(run, "tools", lambda: "other tools"):
                self.assertEqual(run.passes(), [])

    def test_the_same_code_is_the_same_in_every_terminal(self):
        known, path = run.fingerprint(), os.environ["PATH"]
        try:
            os.environ["PATH"] = ":".join(reversed([part for part in path.split(":") if "opencode" not in part]))
            self.assertEqual(run.fingerprint(), known)
        finally:
            os.environ["PATH"] = path

    def test_a_new_file_makes_it_other_code_and_words_do_not(self):
        known = run.fingerprint()
        for name, is_same in [("new.md", True), ("new.swift", False)]:
            # At the top, where nothing builds or checks it meanwhile.
            path = os.path.join(run.ROOT, f"fingerprint-{os.getpid()}-{name}")
            try:
                open(path, "w").close()
                self.assertEqual(run.fingerprint() == known, is_same, name)
            finally:
                os.remove(path)


class Programs(unittest.TestCase):
    def test_one_that_only_writes_events_is_alive(self):
        # Swift writes them in a folder that it makes itself, and brings them to their place at the end.
        with tempfile.TemporaryDirectory() as folder, tempfile.NamedTemporaryFile() as log:
            work = f'mkdir "{folder}/out-1"; for i in 1 2 3 4 5 6 7 8; do echo $i >> "{folder}/out-1/events.jsonl"; sleep 0.25; done'
            self.assertEqual(run.program(["sh", "-c", work], log.name, silence=1, beat=[f"{folder}/out-*/events.jsonl"]), 0)

    def test_the_events_of_each_swift_show_that_tests_are_alive(self):
        """Swift 6.4 writes them into the temporary folder first, 6.3 to their place at once. Both say so little else that
        slow tests would count as hanging."""
        with tempfile.TemporaryDirectory() as folder:
            for place in ("logs/app-1.jsonl", "tmp/swiftpm-test-output-1/event-stream-1.jsonl"):
                seen = []

                def pretend(command, log, beat=(), **_):
                    path = os.path.join(folder, place)
                    os.makedirs(os.path.dirname(path), exist_ok=True)
                    with open(path, "w"):
                        seen.extend(found for pattern in beat for found in glob.glob(pattern))
                    os.remove(path)
                    return 0

                os.makedirs(f"{folder}/logs", exist_ok=True)
                with mock.patch.object(run, "LOGS", f"{folder}/logs"), mock.patch.object(run, "program", pretend), \
                        mock.patch.object(run, "test_command", lambda *_: None), mock.patch.object(run, "read_events", side_effect=InterruptedError):
                    with self.assertRaises(InterruptedError):
                        run.run_swift(run.Map(), ["window"], None, f"{folder}/tmp", "app-1", ["Tests/NuaTests/ThemeTests.swift"])
                self.assertEqual(seen, [os.path.join(folder, place)])

    def test_one_that_hangs_is_ended_with_all_it_started(self):
        with tempfile.NamedTemporaryFile() as log, mock.patch.object(run, "LOOK", 2):
            start = time.time()
            self.assertIsNone(run.program(["sh", "-c", "sleep 61.7 & echo started; wait"], log.name, silence=0.5))
            self.assertLess(time.time() - start, 10)
            left = lambda: subprocess.run(["pgrep", "-f", "sleep 61.7"], capture_output=True).returncode == 0
            while left() and time.time() - start < 10:
                time.sleep(0.05)
            self.assertFalse(left())

    def test_how_it_ended_is_kept(self):
        with tempfile.NamedTemporaryFile() as log:
            self.assertEqual(run.program(["sh", "-c", "exit 3"], log.name), 3)

    def test_a_lock_is_free_again_when_its_process_was_killed(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "lock")
            code = f"import sys,time;sys.path.insert(0,{os.path.dirname(run.__file__)!r});import run;run.Lock([{path!r}],'it').__enter__();print('has',flush=True);time.sleep(60)"
            other = subprocess.Popen([sys.executable, "-B", "-c", code], stdout=subprocess.PIPE, text=True)
            self.assertEqual(other.stdout.readline().strip(), "has")
            other.kill()
            other.wait()
            other.stdout.close()
            start = time.time()
            with run.Lock([path], "it"):
                self.assertLess(time.time() - start, 5)

    def test_two_may_test_windows_and_what_measures_is_alone(self):
        with tempfile.TemporaryDirectory() as folder, mock.patch.object(run, "WAIT", 0), mock.patch.object(run, "say"):
            places = [os.path.join(folder, name) for name in ("one", "two")]
            one, two, three = (run.Lock(places, "it") for _ in range(3))
            alone, also_alone = (run.Lock(places, "it", takes_all=True) for _ in range(2))
            one.__enter__()
            self.assertRaises(run.Problem, alone.__enter__)
            two.__enter__()
            self.assertRaises(run.Problem, three.__enter__)
            one.__exit__()
            two.__exit__()
            with alone:
                self.assertRaises(run.Problem, three.__enter__)
                self.assertRaises(run.Problem, also_alone.__enter__)
            with three:
                pass


if __name__ == "__main__":
    unittest.main(verbosity=0)
