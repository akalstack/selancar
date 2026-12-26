#!/usr/bin/env python3
"""Runs the tests that a change needs, or all of them, and says shortly how it went.

    run.py                    what the change touches, compared with origin/main, with files that are not committed
    run.py --only NAME        a group, a test file, or a part of a test's name, or several with commas
    run.py --all              everything, once before a push. Remembers when exactly this code has passed
    run.py --plan             only says what it would run
    run.py --check-map        fails when a test file or a source folder is missing in map.ini
    run.py --screen COMMAND   runs a command that needs the screen for itself, such as a measurement

For .github/workflows/ci.yml:
    run.py --needs COMMIT     which of its jobs the changes since then need. All of them when nobody can tell

Which tests belong to which files is in map.ini. How to use all this is in docs/testing.md.
"""
import argparse
import configparser
import ctypes
import datetime
import difflib
import fcntl
import fnmatch
import glob
import hashlib
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import threading
import time

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "../.."))
LOGS = os.path.join(ROOT, ".build/test")
# The same for all checkouts of this person, and never the temporary folder of one terminal.
SHARED = f"/tmp/selancar-tests-{os.getuid()}"
# A test that says nothing for so long hangs. Tests with a window have a limit of their own that is shorter.
SILENCE = int(os.environ.get("SELANCAR_TEST_SILENCE", "180"))
# How long macOS may take to say what a silent program does. Now and then its "sample" hangs itself.
LOOK = 40
WAIT = int(os.environ.get("SELANCAR_TEST_WAIT", "2400"))
SWIFT_GROUPS = ("rules", "window", "movement", "ai")
# As many processes test windows at the same time. There are as many places for the screen, for all checkouts together.
# Window tests mostly wait, so half the cores is enough for each: three on a small Mac and on GitHub, five with ten cores.
LANES = int(os.environ.get("SELANCAR_LANES") or min(6, max(3, (os.cpu_count() or 6) // 2)))
# What did not run, because the display stays dark.
LEFT = []
APP_GROUPS = ("window", "movement", "ai")
# Changes no test can see. Everything else counts for "this code has passed".
WORDS_ONLY = ("docs/", "website/", ".github/ISSUE_TEMPLATE/")


# What the compiler calls the folder of a checkout, see scripts/swift.sh.
MAPPED = "/^src/"


def short(text):
    """Paths as somebody here would write them."""
    return text.replace(ROOT + "/", "").replace(MAPPED, "")


class Problem(Exception):
    """Something that is not a failed test, such as a name nobody knows."""


def say(text=""):
    print(text, flush=True)


def git(*args):
    done = subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True)
    return done.stdout if done.returncode == 0 else None


def plural(count, word):
    return f"{count} {word}" + ("" if count == 1 else "s")


# ---------------------------------------------------------------- Map


class Map:
    def __init__(self, path=None, root=ROOT):
        self.root = root
        read = configparser.ConfigParser(delimiters=("=",), comment_prefixes=("#",), interpolation=None, allow_no_value=True)
        read.optionxform = str
        with open(path or os.path.join(os.path.dirname(__file__), "map.ini")) as file:
            read.read_file(file)
        self.groups = {name: value.split() for name, value in read["groups"].items()}
        self.named = dict(read["only by name"])
        self.changes = {path: value.split() for path, value in read["changes"].items()}
        self.alone = set(read["alone"])
        self.pairs = set(read["in pairs"])
        self.awake = [name.strip() for name in read["awake"]]
        self.quarantine = dict(read["quarantine"])

    def files(self, group):
        """The test files of a group, as paths."""
        found = []
        for name in self.groups[group]:
            if "/" in name:
                kind = "*.rs" if name.startswith("core/") else "*.swift"
                folder = name[:-2] if name.startswith("core/") else f"Tests/{name[:-2]}"
                found += glob.glob(os.path.join(self.root, folder, kind))
            else:
                found += glob.glob(os.path.join(self.root, "Tests/*", name + ".swift"))
        return sorted(os.path.relpath(path, self.root) for path in found)

    def group_of(self, path):
        return next((group for group in self.groups if path in self.files(group)), None)

    def needs(self, path):
        """The groups a changed file needs, the ones to suggest, and why."""
        if path.startswith("Tests/"):
            group = self.group_of(path)
            # A helper is used by any of them.
            return ([group], [], "a test itself") if group else (list(APP_GROUPS), [], "a helper of the window tests")
        if path.endswith(".md"):
            return [], [], "only words"
        match = max((key for key in self.changes if path == key or key.endswith("/") and path.startswith(key)), key=len, default=None)
        if match is None:
            return list(self.groups), [], "used by everything"
        names = self.changes[match]
        groups = list(self.groups) if "everything" in names else [name for name in names if name in self.groups]
        return groups, [name for name in names if name in self.named], match

    def problems(self):
        found = []
        known = set(self.groups) | set(self.named) | {"everything", "nothing"}
        for path, names in self.changes.items():
            found += [f"[changes] {path} names the group {name}, which is not there" for name in names if name not in known]
            if not os.path.exists(os.path.join(self.root, path)):
                found.append(f"[changes] {path} is gone")
        for group, names in self.groups.items():
            for name in names:
                if "/" not in name and not glob.glob(os.path.join(self.root, "Tests/*", name + ".swift")):
                    found.append(f"[groups] {group} names {name}, which is gone")
        for name in sorted(self.alone | self.pairs):
            if not glob.glob(os.path.join(self.root, "Tests/*", name + ".swift")):
                found.append(f"[alone] {name} is gone")
        for name in self.awake:
            suite, _, test = name.partition("/")
            files = glob.glob(os.path.join(self.root, "Tests/*", suite + ".swift"))
            if not files or test and f"`{test}`" not in open(files[0]).read():
                found.append(f"[awake] {name} is gone")
        tests = glob.glob(os.path.join(self.root, "Tests/*/*.swift"))
        for path in sorted(tests):
            path = os.path.relpath(path, self.root)
            count = sum(path in self.files(group) for group in self.groups)
            if count > 1:
                found.append(f"[groups] {path} is in more than one group")
            with open(os.path.join(self.root, path)) as file:
                if count == 0 and "@Test" in file.read():
                    found.append(f"[groups] {path} belongs to no group, so nothing would run it")
        folders = glob.glob(os.path.join(self.root, "Sources/*/")) + glob.glob(os.path.join(self.root, "Sources/Selancar/*/"))
        for folder in sorted(folders):
            folder = os.path.relpath(folder, self.root) + "/"
            if folder not in self.changes:
                found.append(f"[changes] {folder} is missing")
        return found


# ---------------------------------------------------------------- What tests there are


class Tests:
    """The names of all tests, read from their files, so a name can be checked before anything is built."""

    def __init__(self, tests_map):
        self.swift, self.rust = [], []
        for path in sorted(glob.glob(os.path.join(ROOT, "Tests/*/*.swift"))):
            path = os.path.relpath(path, ROOT)
            with open(os.path.join(ROOT, path)) as file:
                text = file.read()
            suite = None
            for found in re.finditer(r"(?:struct|class|enum) (\w+Tests)\b|@Test\b(?:(?!@Test\b).)*?\bfunc (`[^`]+`|\w+)", text, re.S):
                if found[1]:
                    suite = found[1]
                else:
                    self.swift.append((path, suite or os.path.basename(path)[:-6], found[2].strip("`")))
        for path in sorted(glob.glob(os.path.join(ROOT, "core/tests/it/*.rs")) + glob.glob(os.path.join(ROOT, "core/src/**/*.rs"), recursive=True)):
            path = os.path.relpath(path, ROOT)
            with open(os.path.join(ROOT, path)) as file:
                text = file.read()
            inside = path.split("core/tests/it/")[-1] if "/it/" in path else path.split("core/src/")[-1]
            module = "::".join(part for part in inside[:-3].split("/") if part != "mod")
            if "/it/" not in path and not module.endswith("tests"):
                module += "::tests"
            for found in re.finditer(r"#\[(?:tokio::)?test[^\]]*\][^\n]*\n(?:\s*#[^\n]*\n)*\s*(?:async )?fn (\w+)", text):
                self.rust.append((path, module, found[1]))
        self.map = tests_map

    def find_all(self, names):
        """The same for several names with commas between them, so they share one build and one app."""
        found = [self.find(name.strip()) for name in names.split(",") if name.strip()]
        if len(found) == 1:
            return found[0]
        if not found or any(choice.named for choice in found):
            raise Problem(f"{names}: only tests and groups can be put together, not engine or updates.")
        swift, rust = [], []
        for choice in found:
            if choice.is_part:
                swift += choice.swift or []
                rust += choice.rust or []
            else:
                files = {path for group in choice.groups for path in self.map.files(group)}
                swift += [test for test in self.swift if test[0] in files]
                rust += self.rust if "core" in choice.groups else []
        groups = {group for choice in found for group in choice.groups}
        return Choice([group for group in self.map.groups if group in groups], swift=list(dict.fromkeys(swift)), rust=list(dict.fromkeys(rust)))

    def find(self, name):
        """What a name stands for: groups, or single tests."""
        if name in self.map.groups:
            return Choice([name])
        if name in self.map.named:
            return Choice([], named=[name])
        plain = name.replace("`", "").strip()
        swift = [t for t in self.swift if plain in (t[1], os.path.basename(t[0])[:-6])]
        rust = [t for t in self.rust if plain == t[1] or t[1].startswith(plain + "::") or t[1] == plain + "::tests"]
        if not swift and not rust:
            low = plain.lower()
            swift = [t for t in self.swift if low in f"{t[1]}/{t[2]}".lower()]
            low = low.replace(" ", "_")
            rust = [t for t in self.rust if low in f"{t[1]}::{t[2]}".lower()]
        if not swift and not rust:
            names = [*self.map.groups, *self.map.named, *{t[1] for t in self.swift}, *{t[1].split("::")[0] for t in self.rust}]
            near = difflib.get_close_matches(plain, names, 3, 0.4)
            raise Problem(f"No test is called {name}." + (f" Did you mean {' or '.join(near)}?" if near else ""))
        groups = []
        for path, _, _ in swift:
            group = self.map.group_of(path)
            if group is None:
                raise Problem(f"{path} belongs to no group. Add it to scripts/testing/map.ini.")
            groups.append(group)
        groups += ["core"] if rust else []
        return Choice([group for group in self.map.groups if group in groups], swift=swift, rust=rust)


class Choice:
    def __init__(self, groups, named=(), swift=None, rust=None):
        self.groups, self.named, self.swift, self.rust = groups, list(named), swift, rust
        self.is_part = swift is not None or rust is not None


# ---------------------------------------------------------------- Locks


class Lock:
    """One of several places, or all of them. macOS takes it back by itself when the process is gone, however that ended."""

    def __init__(self, paths, what, takes_all=False):
        self.paths, self.what, self.takes_all, self.files = paths, what, takes_all, {}

    def take(self, path):
        file = open(path, "a+")
        try:
            fcntl.flock(file, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            file.seek(0)
            holder = file.read().strip() or "somebody"
            file.close()
            return holder
        file.truncate(0)
        file.write(f"process {os.getpid()} in {ROOT}, since {datetime.datetime.now():%H:%M}")
        file.flush()
        self.files[path] = file
        return None

    def __enter__(self):
        for path in self.paths:
            os.makedirs(os.path.dirname(path), exist_ok=True)
        start, said = time.time(), False
        while True:
            holders = []
            for path in self.paths:
                if path not in self.files:
                    holder = self.take(path)
                    if holder:
                        holders.append(holder)
                        if self.takes_all:
                            # In order, or two that want all would each hold what the other waits for.
                            break
                if self.files and not self.takes_all:
                    return self
            if not holders:
                return self
            if not said:
                say(f"… waiting for {self.what}. In use by {' and by '.join(holders)}. Gives up after {WAIT // 60} minutes.")
                said = True
            if time.time() - start > WAIT:
                self.__exit__()
                raise Problem(f"{self.what} was in use for {WAIT // 60} minutes, by {' and by '.join(holders)}. Look whether that still works, then run this again.")
            time.sleep(0.5)

    def __exit__(self, *_):
        for file in self.files.values():
            file.truncate(0)
            file.close()
        self.files = {}


def screen(alone=False):
    """As many processes as LANES may test windows at the same time, of one checkout or of several. What measures needs the Mac for itself."""
    ends = ["", *(f"-{place}" for place in range(2, max(LANES, 6) + 1))]
    return Lock([f"{SHARED}/screen{end}.lock" for end in (ends if alone else ends[:LANES])], "the screen", takes_all=alone)


# ---------------------------------------------------------------- Running programs

running = set()


def stop_all(*_):
    for process in list(running):
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass


def program(command, log, silence=SILENCE, env=None, beat=(), waits=False):
    """Runs it with everything it says in a log. Ends it, and all it started, after a long silence.

    beat: other files that show it is alive, as patterns, because they can appear later.
    waits: it hardly computes and mostly waits for short times. With the priority of a build macOS lets a wait of 20 ms
    take 150 ms, and with "nice" what a test measures depends on what else runs.
    Returns how it ended, or None when it was silent for too long."""
    first = [] if waits else [os.path.join(ROOT, "scripts/gently.sh")]
    with open(log, "ab") as out:
        process = subprocess.Popen(
            [*first, *command], cwd=ROOT, stdin=subprocess.DEVNULL, stdout=out, stderr=subprocess.STDOUT, start_new_session=True,
            env={**os.environ, **(env or {})})
    running.add(process)

    def size():
        total = 0
        for path in [log, *(path for pattern in beat for path in glob.glob(pattern))]:
            try:
                total += os.path.getsize(path)
            except FileNotFoundError:
                pass
        return total

    last, since = size(), time.time()
    try:
        while True:
            try:
                return process.wait(0.2)
            except subprocess.TimeoutExpired:
                now = size()
                if now != last:
                    last, since = now, time.time()
                elif time.time() - since > silence:
                    where_it_hangs(process.pid, f"{os.path.splitext(log)[0]}-hangs.txt")
                    return None
    finally:
        # Also helpers that stayed behind, and what has a group of its own.
        for one in all_started_by(process.pid)[1:] if process.poll() is None else []:
            try:
                os.kill(one, signal.SIGKILL)
            except (ProcessLookupError, PermissionError):
                pass
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except (ProcessLookupError, PermissionError):
            pass
        process.wait()
        running.discard(process)


def all_started_by(first):
    """It and everything below it. "swift test" gives the process with the tests a group of its own."""
    listed = subprocess.run(["ps", "-axo", "pid=,ppid="], capture_output=True, text=True).stdout.splitlines()
    parents = [tuple(map(int, line.split())) for line in listed]
    found = [first]
    for one in found:
        found += [pid for pid, parent in parents if parent == one]
    return found


def where_it_hangs(first, path):
    """What the tests of a silent run are doing, for its log. Afterwards nobody can find out any more."""
    all = all_started_by(first)
    # The last one is what all the others wait for, unless that is a server the tests have started.
    named = subprocess.run(["ps", "-o", "pid=,comm=", "-p", ",".join(map(str, all))], capture_output=True, text=True).stdout.splitlines()
    tests = [line.split()[0] for line in named if line.endswith("swiftpm-testing-helper")]
    if shutil.which("sample"):
        try:
            subprocess.run(["sample", str((tests or all)[-1]), "1", "-file", path], capture_output=True, timeout=LOOK)
        except subprocess.TimeoutExpired:
            pass


def fresh(name):
    path = os.path.join(LOGS, name)
    if os.path.exists(path):
        os.remove(path)
    return path


# ---------------------------------------------------------------- Results


class Failure:
    def __init__(self, name, place="", lines=(), again="", more=""):
        self.name, self.place, self.lines, self.again, self.more = name, place, list(lines), again, more


class Result:
    def __init__(self, name, count="", seconds=0.0, failures=(), log="", note=""):
        self.name, self.count, self.seconds, self.failures = name, count, seconds, list(failures)
        self.log, self.note = log, note

    def show(self):
        mark = "FAILED" if self.failures else "ok"
        say(f"{mark:<7}{self.name:<9} {self.count:<22}{self.seconds:7.1f} s{'  ' + self.note if self.note else ''}")


def tail(log, lines=25):
    with open(log, errors="replace") as file:
        return [line.rstrip() for line in file.readlines()[-lines:]]


def compiler_errors(log):
    """The errors of Swift and Rust with their place. Without any, the last lines."""
    with open(log, errors="replace") as file:
        lines = [re.sub(r"\x1b\[[0-9;]*m", "", line.rstrip()) for line in file]
    found = []
    for index, line in enumerate(lines):
        if re.search(r"\.swift:\d+:\d+: error:", line):
            found.append(short(line))
        elif re.match(r"macro expansion .*: error:", line):
            # The place is in the line below.
            found += [short(l.lstrip("`- ")) for l in [line, *lines[index + 1 : index + 2]]]
        elif re.match(r"error: SwiftCompile .* failed with a nonzero exit code", line):
            continue
        elif re.match(r"(error|Diff)[\[: ]", line):
            found += [line] + [l for l in lines[index + 1 : index + 3] if "-->" in l]
    return list(dict.fromkeys(found))[:20] or tail(log)


def simple(name, command, again, count="", env=None, waits=False):
    """A check that is fine when it says nothing bad."""
    start, log = time.time(), fresh(f"{name}.log")
    code = program(command, log, silence=900, env=env, waits=waits)
    failures = []
    if code != 0:
        failures = [Failure(name if code is not None else f"{name} hangs", lines=compiler_errors(log), again=again)]
    return Result(name, count, time.time() - start, failures, log)


# ---------------------------------------------------------------- Swift


def swift_version():
    text = subprocess.run(["swift", "--version"], capture_output=True, text=True).stdout
    found = re.search(r"Swift version (\d+)\.(\d+)", text)
    return text.strip(), (int(found[1]), int(found[2])) if found else (0, 0)


def swift_again(test_id):
    found = re.match(r"\w+\.(?:AppTests/)?(?:(\w+)/)?`?([^`(]+)", test_id or "")
    return f'make test ONLY="{found[1]}/{found[2]}"' if found and found[1] else "make test"


def read_events(path):
    """What Swift Testing wrote about a run: tests with their time, failures by test, those without an end, and whether it ended."""
    started, tests, failures, ended = {}, {}, {}, False
    if not os.path.exists(path):
        return tests, failures, [], False
    with open(path, errors="replace") as file:
        for line in file:
            try:
                record = json.loads(line)
            except ValueError:
                continue
            if record.get("kind") != "event":
                continue
            event = record["payload"]
            kind, name = event["kind"], event.get("testID")
            is_test = bool(name) and ".swift:" in name
            if kind == "testStarted" and is_test:
                started[name] = event["instant"]["absolute"]
            elif kind in ("testEnded", "testSkipped") and name in started:
                tests[name] = event["instant"]["absolute"] - started.pop(name)
            elif kind == "issueRecorded":
                issue = event.get("issue", {})
                if issue.get("isKnown") or issue.get("isFailure") is False or issue.get("severity") == "warning":
                    continue
                failures.setdefault(name or "somewhere", []).append(event)
            elif kind == "runEnded":
                ended = True
    return tests, failures, list(started), ended


def file_of(test_id):
    found = re.search(r"([\w+]+\.swift):", test_id)
    return found and found[1]


def swift_failure(test_id, events, log):
    found, place = [], ""
    for event in events:
        at = event.get("issue", {}).get("sourceLocation") or {}
        where = f"{short(at.get('filePath', ''))}:{at.get('line', '')}" if at else ""
        place = place or where
        texts = [message["text"] for message in event.get("messages", [])]
        found.append((f"{where}  {texts[0] if texts else 'failed'}", *[f"    {text}"[:600] for text in texts[1:7]]))
    # In a loop the same thing often fails many times. Once is enough to read.
    lines, different = [], list(dict.fromkeys(found))
    for first, *rest in different[:6]:
        times = found.count((first, *rest))
        lines += [first + (f"  ({times} times)" if times > 1 else ""), *rest]
    if len(different) > 6:
        lines.append(f"and {len(different) - 6} more")
    name = re.sub(r"^\w+\.(AppTests/)?|/[\w+]+\.swift:.*$", "", test_id).replace("`", "")
    return Failure(name, place, lines, swift_again(test_id), f"log: {os.path.relpath(log, ROOT)}")


def races(log):
    """Swift only warns when code of the main thread runs elsewhere, and the test goes on as if nothing was."""
    if not os.path.exists(log):
        return []
    with open(log, errors="replace") as file:
        found = [line.strip() for line in file if "data race detected" in line]
    return [Failure("Code of the main thread ran on another one", lines=list(dict.fromkeys(found))[:5], again="make test", more=f"log: {os.path.relpath(log, ROOT)}")] if found else []


def swift_filter(files, choice):
    """files: paths of test files. choice: what somebody asked for by name."""
    if choice and choice.swift is not None:
        chosen = [t for t in choice.swift if t[0] in files]
        whole = {t[1] for t in chosen if all(o in chosen for o in choice.all if o[1] == t[1])}
        parts = {f"/{re.escape(suite)}/|\\.{re.escape(suite)}/" for suite in whole}
        parts |= {f"{re.escape(t[1])}/`?{re.escape(t[2])}`?\\(" for t in chosen if t[1] not in whole}
        return "|".join(sorted(parts))
    if all(path.startswith("Tests/SelancarCoreTests/") for path in files):
        return "^SelancarCoreTests\\."
    names = [re.escape(os.path.basename(path)) for path in files]
    return f"/({'|'.join(names)}):"


TIMES = threading.Lock()


def past_times():
    """How long each test file took the last time, in seconds."""
    try:
        with open(os.path.join(LOGS, "times.json")) as file:
            return json.load(file)
    except (OSError, ValueError):
        return {}


def lanes(files, times, count=LANES):
    """Deals the files out so that each lane takes about as long. One that never ran here counts as a middle one."""
    known = sorted(times[path] for path in files if path in times)
    usual = known[len(known) // 2] if known else 1.0
    dealt, sums = [[] for _ in range(count)], [0.0] * count
    for path in sorted(files, key=lambda path: (-times.get(path, usual), path)):
        shortest = sums.index(min(sums))
        dealt[shortest].append(path)
        sums[shortest] += times.get(path, usual)
    return [sorted(lane) for lane in dealt if lane]


def merged(results, groups):
    """One line for each group, also when its tests ran in several lanes."""
    whole = []
    for group in groups:
        parts = [result for result in results if result.name == group]
        if parts:
            tests = sum(int(part.count.split()[0]) for part in parts)
            whole.append(Result(group, plural(tests, "test"), sum(part.seconds for part in parts), [f for part in parts for f in part.failures], parts[0].log))
    return whole


def without_screen(tests_map, files):
    """While the display sleeps, pictures of a window are empty, whatever the code does. So films are left
    out and named at the end, instead of minutes for failures that say nothing. Returns the files that can run, and the
    single tests to leave out of them."""
    if not is_dark():
        return files, []
    name = lambda path: os.path.basename(path).removesuffix(".swift")
    here = {name(path) for path in files}
    away = [entry for entry in tests_map.awake if entry.split("/")[0] in here]
    LEFT.extend(away)
    return [path for path in files if name(path) not in away], [entry for entry in away if "/" in entry]


def run_app(tests_map, groups, choice, scratch):
    """Some processes side by side for what looks at the outcome. Then two for what counts work, and one for what measures."""
    wanted = [path for group in groups for path in tests_map.files(group)]
    if choice and choice.swift is not None:
        asked = {test[0] for test in choice.swift}
        wanted = [path for path in wanted if path in asked]
    if wanted:
        keep_awake()
    wanted, skips = without_screen(tests_map, wanted)
    if not wanted:
        return []
    name = lambda path: os.path.basename(path).removesuffix(".swift")
    measures = [path for path in wanted if name(path) in tests_map.alone]
    pairs = [path for path in wanted if name(path) in tests_map.pairs]
    calm = [path for path in wanted if path not in measures and path not in pairs]

    def lane(name, files):
        folder = os.path.join(scratch, name)
        os.makedirs(folder)
        mine = [group for group in groups if any(path in files for path in tests_map.files(group))]
        with screen():
            return run_swift(tests_map, mine, choice, folder, name, files, skips)

    results = []
    for title, files, count in (("app", calm, LANES), ("app-pair", pairs, 2 if LANES > 3 else 1)):
        dealt = lanes(files, past_times(), count)
        results += side_by_side([lambda name=f"{title}-{index + 1}", files=files: lane(name, files) for index, files in enumerate(dealt)], quiet=True)
    if measures:
        results += lane("app-alone", measures)
    return merged(results, groups)


def developer_folder():
    return subprocess.run(["xcode-select", "-p"], capture_output=True, text=True).stdout.strip()


def test_command(bundle, chosen, events, skips=()):
    """What `swift test` starts for the tests of one bundle, and what it sets for them. Without `swift test` around it a
    run begins 4 s earlier, and the other bundle need not be built.

    None when it is not where it is with Swift 6.4. Then `swift test` finds it."""
    products = os.path.join(ROOT, ".build/out/Products/Debug")
    binary = os.path.join(products, f"{bundle}.xctest/Contents/MacOS/{bundle}")
    xcode = developer_folder()
    helper = os.path.join(xcode, "Toolchains/XcodeDefault.xctoolchain/usr/libexec/swift/pm/swiftpm-testing-helper")
    platform = os.path.join(xcode, "Platforms/MacOSX.platform/Developer")
    if not os.path.exists(binary) or not os.path.exists(helper):
        return None
    # Set by "env" and not for the whole run: macOS takes DYLD_ away from what passes through its own programs, as sh.
    return [
        "/usr/bin/env", f"DYLD_FRAMEWORK_PATH={platform}/Library/Frameworks:{platform}/Library/PrivateFrameworks",
        f"DYLD_LIBRARY_PATH={products}:{platform}/usr/lib", f"SDKROOT={platform}/SDKs/MacOSX.sdk", "NO_COLOR=1",
        helper, "--test-bundle-path", binary, "--filter", chosen, *skips, "--event-stream-output-path", events, binary, "--testing-library", "swift-testing",
    ]


def run_swift(tests_map, groups, choice, scratch, name, files, without=()):
    log, events = fresh(f"{name}.log"), fresh(f"{name}.jsonl")
    # Those of the last runs stay, so that running a test again does not take away what there was to see.
    pictures = os.path.join(LOGS, "pictures", f"{datetime.datetime.now():%m%d-%H%M%S}")
    os.makedirs(pictures, exist_ok=True)
    # What Swift says itself comes in blocks, minutes apart when tests are slow, so its events show that it is alive.
    # `swift test` of Swift 6.4 writes them into the temporary folder and only brings them to their place at the end. That
    # of 6.3 writes them to their place at once.
    live = f"{glob.escape(scratch)}/swiftpm-test-output-*/event-stream-*.jsonl"
    # A test with many films says nothing for minutes, so each film writes a line here.
    alive = fresh(f"{name}-alive.log")
    env = {"TMPDIR": scratch + "/", "SELANCAR_TEST_PICTURES": pictures, "SELANCAR_SOURCES": ROOT, "SELANCAR_TEST_ALIVE": alive}
    chosen, start = swift_filter(files, choice), time.time()
    skips = [part for entry in without for part in ("--skip", re.escape(entry.replace("/", "/`", 1)))]
    direct = test_command("SelancarCoreTests" if groups == ["rules"] else "SelancarTests", chosen, events, skips)
    whole = ["swift", "test", "--skip-build", "--disable-keychain", "--filter", chosen, *skips, "--event-stream-output-path", events]
    code = program(direct or whole, log, beat=[glob.escape(events), live, glob.escape(alive)], waits=name != "rules", env=env)
    took = time.time() - start
    if not os.path.exists(events) and glob.glob(live):
        # It was ended or died. The events so far say in which test.
        shutil.copy(max(glob.glob(live), key=os.path.getmtime), events)
    tests, failures, unfinished, ended = read_events(events)
    results = []
    for group in groups:
        names = {os.path.basename(path) for path in tests_map.files(group)}
        mine = {t: s for t, s in tests.items() if file_of(t) in names}
        bad = [swift_failure(t, e, log) for t, e in failures.items() if file_of(t) in names]
        for test in unfinished:
            if file_of(test) in names:
                why = f"It hangs: nothing happened for {SILENCE} s." if code is None else "The test process ended in the middle of it, so the tests after it did not run."
                bad.append(Failure(swift_failure(test, [], log).name, lines=[why, *tail(log, 6)], again=swift_again(test), more=f"log: {os.path.relpath(log, ROOT)}"))
        results.append(Result(group, plural(len(mine), "test"), sum(mine.values()) if len(groups) > 1 else took, bad, log))
    for failure in [f for result in results for f in result.failures]:
        picture = os.path.join(pictures, re.sub(r"\W+", "-", failure.place.split("/")[-1]) + ".png")
        if failure.place and os.path.exists(picture):
            failure.more += f"\n    picture: {os.path.relpath(picture, ROOT)}"
    if not any(result.failures for result in results):
        # Never call something fine that did not run or did not end well.
        if code != 0 or not ended:
            results[-1].failures.append(Failure("The test process did not end well", lines=tail(log), again="make test ONLY=" + groups[-1]))
        elif not tests or any(result.count.startswith("0 ") for result in results):
            results[-1].failures.append(Failure("Nothing ran", lines=["No test fits. Is the name in scripts/testing/map.ini right?"]))
    results[-1].failures += races(log)
    for old in sorted(glob.glob(os.path.join(LOGS, "pictures/*")))[:-5]:
        shutil.rmtree(old, ignore_errors=True)
    slow = sorted(((s, t) for t, s in tests.items()), reverse=True)[:10]
    with open(os.path.join(LOGS, f"{name}-slowest.txt"), "w") as file:
        file.writelines(f"{seconds:7.1f} s  {test}\n" for seconds, test in slow)
    # Of a file that ran only in part this says nothing.
    whole = [p for p in files if not choice or choice.swift is None or all(t in choice.swift for t in choice.all if t[0] == p)]
    if ended:
        with TIMES:
            times = {path: round(sum(s for t, s in tests.items() if file_of(t) == os.path.basename(path)), 1) for path in whole}
            times = {**past_times(), **times}
            with open(os.path.join(LOGS, "times.json"), "w") as file:
                json.dump(times, file, indent=1, sort_keys=True)
    return results


def check_mac():
    """Window tests mean nothing on a Mac that cannot show a window or does not know its person. Says so, once."""
    if subprocess.run(["id", "-un"], capture_output=True, text=True).stdout.strip().isdigit():
        raise Problem("macOS does not know who is logged in (its directory service does not answer), and web pages cannot load. Restart the Mac. The window tests did not run.")
    if subprocess.run(["pgrep", "-x", "WindowServer"], capture_output=True).returncode != 0:
        raise Problem("There is no window server, so no window can open. The window tests did not run.")


# ---------------------------------------------------------------- AI core


def run_core(choice):
    """Its tests. They are built already."""
    start, log = time.time(), fresh("core.log")
    names = []
    if choice and choice.rust is not None:
        names = ["--", "--exact", *[f"{module}::{test}" for _, module, test in choice.rust]]
    code = program(["scripts/core.sh", "--test", *names], log)
    with open(log, errors="replace") as file:
        text = file.read()
    done = re.findall(r"^test (\S+) \.\.\. (ok|FAILED|ignored)", text, re.M)
    failures = []
    for test in [name for name, end in done if end == "FAILED"]:
        said = re.search(rf"^---- {re.escape(test)} stdout ----\n(.*?)(?=^---- |^failures:|\Z)", text, re.M | re.S)
        lines = [line for line in (said[1] if said else "").splitlines() if line.strip() and "RUST_BACKTRACE" not in line][:14]
        place = re.search(r"panicked at ([\w/.]+:\d+)", "\n".join(lines))
        short = test.replace("::tests::", "::")
        failures.append(Failure(test, f"core/{place[1]}" if place else "", lines, f'make test ONLY="{test}"', f"log: {os.path.relpath(log, ROOT)}"))
    count = sum(end != "ignored" for _, end in done)
    if not failures and code is None:
        failures = [Failure("A test of the AI core hangs", lines=tail(log, 12), again="make test ONLY=core")]
    elif not failures and (code != 0 or count == 0):
        failures = [Failure("The tests of the AI core did not run", lines=compiler_errors(log), again="make test ONLY=core")]
    return Result("core", plural(count, "test"), time.time() - start, failures, log)


# ---------------------------------------------------------------- Has this code passed already?


def code_files():
    listed = (git("ls-files", "-co", "--exclude-standard") or "").splitlines()
    return sorted({path for path in listed if not path.endswith(".md") and not path.startswith(WORDS_ONLY)})


def snapshot():
    """All sources, each with a hash of what is in it."""
    files = {}
    for path in code_files():
        full = os.path.join(ROOT, path)
        if os.path.isfile(full):
            with open(full, "rb") as file:
                files[path] = f"{'x' if os.access(full, os.X_OK) else '-'}{hashlib.sha256(file.read()).hexdigest()}"
    return files


def tools():
    """What builds the sources, this macOS, and the AI apps some tests use."""
    rust = subprocess.run(["scripts/core.sh", "--version"], cwd=ROOT, capture_output=True, text=True).stdout
    system = ["sw_vers"] if sys.platform == "darwin" else ["uname", "-a"]
    macos = subprocess.run(system, capture_output=True, text=True).stdout
    # In fixed folders, because PATH is another one in each terminal. The names behind the links carry the versions.
    folders = [os.path.expanduser(folder) for folder in ("~/.local/bin", "~/.opencode/bin", "/opt/homebrew/bin", "/usr/local/bin")]
    places = [os.path.join(folder, name) for folder in folders for name in ("claude", "codex", "opencode")]
    apps = [f"{os.path.realpath(place)} {os.path.getmtime(place):.0f}" for place in places if os.path.exists(place)]
    return hashlib.sha256("\n".join([swift_version()[0], rust, macos, os.uname().machine, *apps]).encode()).hexdigest()


def fingerprint(files=None):
    whole = "\n".join(f"{path}\0{content}" for path, content in sorted((snapshot() if files is None else files).items()))
    return hashlib.sha256(f"{whole}\n{tools()}".encode()).hexdigest()[:32]


def passed_file(code):
    # Shared by all worktrees of this clone.
    return os.path.join(os.path.abspath(os.path.join(ROOT, (git("rev-parse", "--git-common-dir") or ".git").strip())), "selancar-tests-passed", code)


def remember(known, text, files):
    os.makedirs(os.path.dirname(known), exist_ok=True)
    with open(known, "w") as file:
        file.write(f"{text}\n{json.dumps({'tools': tools(), 'files': files}, sort_keys=True)}\n")


def passes():
    """All full runs that passed with these tools: when, and the files as they were."""
    found, now = [], None
    for path in glob.glob(passed_file("*")):
        try:
            with open(path) as file:
                text, kept = file.readline().strip(), json.loads(file.readline())
        except (OSError, ValueError):
            continue  # from before the files were kept
        now = now or tools()
        if kept["tools"] == now:
            found.append((text, kept["files"]))
    return found


def since_pass(changed, now, passed):
    """What is new since a full run that already had some of this work, which is what matters after a merge.

    changed: what differs from origin/main. now: the files as they are. passed: see passes().
    None when no full run had any of it. Then only the comparison with origin/main says something."""
    best = None
    for text, files in passed:
        if any(path in now | files and now.get(path) == files.get(path) for path in changed):
            new = sorted(path for path in now | files if now.get(path) != files.get(path))
            if best is None or len(new) < len(best[1]):
                best = text, new
    return best


# ---------------------------------------------------------------- What to run


def changed_files():
    base = (git("merge-base", "origin/main", "HEAD") or "").strip()
    if not base:
        raise Problem("There is no origin/main to compare with. Run: git fetch origin main, or make test-all")
    changed = (git("diff", "--name-only", "--no-renames", base) or "").splitlines()
    return sorted({*changed, *(git("ls-files", "-o", "--exclude-standard") or "").splitlines()})


def choose(tests_map):
    """The groups for the change, with the reason for each, and the full run that had the rest of it, if there is one."""
    reasons, suggested = {}, {}
    files = changed_files()
    before = since_pass(files, snapshot(), passes()) if files else None
    if before:
        files = before[1]
    for path in files:
        groups, named, why = tests_map.needs(path)
        for group in groups:
            reasons.setdefault(group, []).append(path)
        for name in named:
            suggested.setdefault(name, path)
    return files, reasons, suggested, before and before[0]


def needs_since(tests_map, base):
    """For CI: the jobs that the changes since a commit need. A commit nobody knows, or a change of CI itself, needs all."""
    changed = git("diff", "--name-only", "--no-renames", base, "HEAD") if base.strip("0") else None
    if changed is None or any(path.startswith(".github/") for path in changed.splitlines()):
        groups = set(tests_map.groups)
    else:
        groups = {group for path in changed.splitlines() for group in tests_map.needs(path)[0]}
    return {"rules": "rules" in groups, "core": "core" in groups, "app": bool(groups & set(APP_GROUPS))}


def short_list(paths):
    return paths[0] + (f" and {len(paths) - 1} more" if len(paths) > 1 else "")


# ---------------------------------------------------------------- Main


def side_by_side(jobs, quiet=False):
    """Runs them at the same time. Shows each as it ends, unless quiet, and gives the results back in order."""
    results, problems = [None] * len(jobs), []

    def work(index, job):
        try:
            made = job()
            results[index] = made if isinstance(made, list) else [made]
            for result in results[index] if not quiet else []:
                result.show()
        except Exception as problem:  # shown by the main thread
            problems.append(problem)

    threads = [threading.Thread(target=work, args=pair, daemon=True) for pair in enumerate(jobs)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()
    if problems:
        raise problems[0]
    return [result for made in results for result in made]


def quick_checks(is_all, files):
    swift = [path for path in files if path.endswith(".swift") and os.path.exists(os.path.join(ROOT, path))]
    lint = ["swift", "format", "lint", "--strict", "--recursive"]
    jobs = []
    if is_all:
        jobs.append(lambda: simple("lint", [*lint, "Sources", "Tests", "Tools", "Package.swift"], "make format, then look at what is left", "all files"))
    elif swift:
        jobs.append(lambda: simple("lint", [*lint, *swift], "make format, then look at what is left", plural(len(swift), "file")))
    jobs.append(lambda: simple("layers", ["scripts/check.sh", "--layers"], "scripts/check.sh --layers"))
    jobs.append(lambda: simple("scripts", ["scripts/check.sh", "--scripts"], "scripts/check.sh --scripts"))
    return jobs


def build(name, command, again):
    result = simple(f"build {name}", command, again)
    if result.failures or result.seconds >= 1:
        result.show()
    return result


def swift_build(product, before=""):
    """Builds only what one bundle of tests needs. Before Swift 6.4 there is no product for one."""
    parts = ["--product", product] if swift_version()[1] >= (6, 4) else ["--build-tests"]
    return ["sh", "-c", f'scripts/core.sh {before} && scripts/swift.sh "$@"', "sh", *parts]


class Beside:
    """Checks that run while something else is built. They only read the sources."""

    def __init__(self, checks):
        self.results, self.problem = [], None
        self.thread = threading.Thread(target=self.work, args=(checks,), daemon=True)
        self.thread.start()

    def work(self, checks):
        try:
            self.results = side_by_side(checks) if checks else []
        except Exception as problem:  # shown by the main thread
            self.problem = problem

    def end(self):
        self.thread.join()
        if self.problem:
            raise self.problem
        return self.results


def run_groups(tests_map, groups, choice, scratch, checks, is_all=False):
    """Quick things first. Stops where going on would say nothing new."""
    beside, results, build_times = Beside(checks), [], 0.0

    def goes_on():
        """Style is no reason to wait for what the tests say. It still fails at the end."""
        failed = [result.name for result in beside.end() + results if result.failures]
        return not failed or not is_all and failed == ["lint"]

    def end(*more):
        return beside.end() + results + list(more), build_times

    if "rules" in groups:
        # Without the app and without the core, that is much less to build.
        built = build("rules", swift_build("SelancarCoreTests", "--resolve"), "make test ONLY=rules")
        build_times += built.seconds
        if built.failures:
            return end(built)
        results += side_by_side([lambda: run_swift(tests_map, ["rules"], choice, scratch, "rules", tests_map.files("rules"))])
        if not goes_on():
            return end()
    if "core" in groups:
        steps = ["--test-build"] if choice and choice.is_part else ["--lint"]
        built = build("core", ["scripts/core.sh", *steps], "make test ONLY=core")
        build_times += built.seconds
        if built.failures:
            return end(built)
    app = [group for group in groups if group in APP_GROUPS]
    if app:
        check_mac()
        built = build("app", swift_build("SelancarTests"), "make check")
        build_times += built.seconds
        if built.failures:
            return end(built)
    if not goes_on():
        return end()
    jobs = [lambda: run_core(choice)] if "core" in groups else []
    if app:
        jobs.append(lambda: run_app(tests_map, app, choice, scratch))
    results += side_by_side(jobs) if jobs else []
    return end()


def run_named(name):
    if name == "updates":
        result = simple(name, ["scripts/try-update.sh"], "make test ONLY=updates")
    else:
        app = next((a for a in ("build/chromium-arm64/Selancar.app", "build/Selancar.app") if os.path.isdir(os.path.join(ROOT, a))), None)
        if not app:
            raise Problem("The engine is checked in a built app. Run make build first.")
        built = datetime.datetime.fromtimestamp(os.path.getmtime(os.path.join(ROOT, app, "Contents/MacOS/Selancar")))
        say(f"Checks {app} as it was built on {built:%Y-%m-%d at %H:%M}")
        check_mac()
        with screen(alone=True):
            result = simple(name, ["scripts/check-engine.sh", "engine"], "make test ONLY=engine", env={"APP": app, "CHECK_PORT": str(free_port())}, waits=True)
    result.show()
    return [result]


def free_port():
    import socket

    with socket.socket() as probe:
        probe.bind(("127.0.0.1", 0))
        return probe.getsockname()[1]


def is_dark():
    """The display sleeps. macOS then hands out empty pictures of all windows. A locked screen alone changes nothing."""
    try:
        screen = ctypes.CDLL("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics")
        return bool(screen.CGDisplayIsAsleep(screen.CGMainDisplayID()))
    except (OSError, AttributeError):
        return False


def keep_awake():
    """Turns the display on, and keeps it on until this run is over. It stays locked if it was."""
    if not shutil.which("caffeinate"):
        return
    subprocess.Popen(["caffeinate", "-d", "-w", str(os.getpid())], stdin=subprocess.DEVNULL)
    if is_dark():
        subprocess.Popen(["caffeinate", "-u", "-t", "5"], stdin=subprocess.DEVNULL)
        end = time.time() + 5
        while is_dark() and time.time() < end:
            time.sleep(0.1)


def report(results, quarantine, start):
    failures = [(result, failure) for result in results for failure in result.failures]
    real = [pair for pair in failures if pair[1].name.split("(")[0] not in quarantine]
    for _, failure in failures:
        if failure.name.split("(")[0] in quarantine:
            say(f"\nKNOWN TO FAIL NOW AND THEN  {failure.name}: {quarantine[failure.name.split('(')[0]]}")
            continue
        say(f"\nFAILED  {failure.name}")
        for line in failure.lines:
            say(f"    {line}")
        if failure.again:
            say(f"    again: {failure.again}")
        if failure.more:
            say(f"    {failure.more}")
    if LEFT:
        say("\nNOT RUN, because the display stays dark and macOS then has no picture of any window:")
        for name in LEFT:
            say(f"    {name}")
        say(f'    when it is on: make test ONLY="{",".join(LEFT)}"')
    say()
    return not real


def clean_leftovers():
    """Folders of runs that were killed."""
    for folder in glob.glob(f"{SHARED}/run-*"):
        try:
            os.kill(int(folder.rsplit("-", 1)[1]), 0)
        except (ProcessLookupError, ValueError):
            shutil.rmtree(folder, ignore_errors=True)
        except PermissionError:
            pass


def main():
    options = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    options.add_argument("--only")
    options.add_argument("--all", action="store_true")
    options.add_argument("--force", action="store_true", help="also when exactly this code has passed already")
    options.add_argument("--plan", action="store_true")
    options.add_argument("--check-map", action="store_true")
    options.add_argument("--needs", metavar="COMMIT")
    options.add_argument("--screen", nargs=argparse.REMAINDER)
    asked = options.parse_args()
    tests_map = Map()
    if asked.check_map:
        problems = tests_map.problems()
        for problem in problems:
            say(f"error: scripts/testing/map.ini: {problem}")
        return 1 if problems else 0
    if asked.needs is not None:
        for job, is_needed in needs_since(tests_map, asked.needs).items():
            say(f"{job}={str(is_needed).lower()}")
        return 0
    if asked.screen:
        with screen(alone=True):
            return subprocess.run(asked.screen, cwd=ROOT).returncode

    start = time.time()
    choice, files, suggested, code, before = None, [], {}, None, None
    if asked.only:
        tests = Tests(tests_map)
        choice = tests.find_all(asked.only)
        choice.all = tests.swift
        groups = choice.groups
        if choice.is_part:
            count = len(choice.swift or []) + len(choice.rust or [])
            say(f"Only {asked.only}: {plural(count, 'test')} in {', '.join(groups)}")
    elif asked.all:
        groups = list(tests_map.groups)
        sources = snapshot()
        code = fingerprint(sources)
        known = passed_file(code)
        if os.path.exists(known) and not asked.force and not asked.plan:
            with open(known) as file:
                say(f"Exactly this code already passed everything: {file.readline().strip()}\nNothing to run. To run it again anyway: make test-all FORCE=1")
            return 0
        say("Everything")
    else:
        files, reasons, suggested, before = choose(tests_map)
        groups = [group for group in tests_map.groups if group in reasons]
        say(f"{plural(len(files), 'file')} changed since {f'everything passed {before}' if before else 'origin/main'}")
        for group in groups:
            say(f"  {group:<9} because of {short_list(reasons[group])}")
        left = [group for group in tests_map.groups if group not in groups]
        if left:
            say(f"  not needed: {', '.join(left)}")
    if asked.plan:
        return 0

    os.makedirs(LOGS, exist_ok=True)
    clean_leftovers()
    scratch = f"{SHARED}/run-{os.getpid()}"
    os.makedirs(scratch)
    try:
        with Lock([os.path.join(LOGS, "run.lock")], "the tests of this checkout"):
            if choice and choice.named:
                results, built = run_named(choice.named[0]), 0.0
            else:
                checks = quick_checks(asked.all, files) if files or asked.all else []
                results, built = run_groups(tests_map, groups, choice, scratch, checks, asked.all)
    finally:
        stop_all()
        shutil.rmtree(scratch, ignore_errors=True)

    is_fine = report(results, tests_map.quarantine, start)
    took = f"{time.time() - start:.0f} s" + (f", {built:.0f} of them building" if built >= 1 else "")
    skipped = [group for group in groups if group not in {result.name for result in results}] if not choice or not choice.named else []
    if not is_fine:
        say(f"FAILED in {took}." + (f" Not run because of that: {', '.join(skipped)}." if skipped else ""))
        return 1
    if asked.all:
        if LEFT:
            say(f"The rest passed in {took}. It is not remembered as a full run without those above.")
            return 1
        if any(result.failures for result in results):
            say(f"Passed in {took}, but a quarantined test failed, so this is not remembered.")
        elif fingerprint() != code:
            say(f"Passed in {took}, but files changed meanwhile. Run it again for the code as it is now.")
            return 1
        else:
            remember(known, f"on {datetime.datetime.now():%Y-%m-%d at %H:%M}, in {took}", sources)
            say(f"Everything passed in {took}. This exact code can be pushed.")
        return 0
    # What did not change passed in that full run.
    say(f"Passed in {took}{', without those above' if LEFT else ''}." + ("" if LEFT or asked.only or not before else f" The rest passed {before}, so this can be pushed."))
    for name, path in suggested.items():
        say(f"Not tested here: {path} also needs make test ONLY={name} ({tests_map.named[name]}).")
    return 0


def ended(number, _):
    stop_all()
    shutil.rmtree(f"{SHARED}/run-{os.getpid()}", ignore_errors=True)
    os._exit(128 + number)


if __name__ == "__main__":
    os.chdir(ROOT)
    for number in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(number, ended)
    try:
        sys.exit(main())
    except Problem as problem:
        say(f"error: {problem}")
        sys.exit(2)
