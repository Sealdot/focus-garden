#!/usr/bin/env python3
"""Launch one already-authorized local build or simulator boot at low priority.

No daemon, no shell, no command forwarding. Use --local for resource checks
alone, or --pet to require a live, per-request scheduling permit as well.
"""
import argparse
import contextlib
import ctypes
import fcntl
import hashlib
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import time
import uuid
from dataclasses import dataclass
from pathlib import Path


@dataclass
class Sample:
    memory: int
    cpu: float
    writes: int
    disk: int


class Monitor:
    def __init__(self):
        self.lib = ctypes.CDLL("/usr/lib/libSystem.B.dylib")
        self.host = self.lib.mach_host_self()
        self.previous = self.ticks()

    def ticks(self):
        values = (ctypes.c_uint32 * 4)()
        count = ctypes.c_uint32(4)
        if self.lib.host_statistics(self.host, 3, values, ctypes.byref(count)) != 0:
            raise OSError("CPU unavailable")
        return list(values)

    def sample(self):
        current = self.ticks()
        delta = [(x - y) % (1 << 32) for x, y in zip(current, self.previous)]
        self.previous = current
        cpu = 1 - delta[2] / sum(delta) if sum(delta) else 1
        pressure = int(subprocess.check_output(["/usr/sbin/sysctl", "-n", "kern.memorystatus_vm_pressure_level"]))
        lines = subprocess.check_output(["/usr/bin/vm_stat"], text=True).splitlines()
        writes = next(int(row.split()[1].rstrip(".")) for row in lines if row.startswith("Swapouts:"))
        return Sample(pressure, cpu, writes * os.sysconf("SC_PAGE_SIZE"), shutil.disk_usage(".").free)


class Stability:
    def __init__(self, adaptive=False):
        self.adaptive = adaptive
        self.cpu_window = []
        self.previous = None
        self.since = None
        self.quiet_since = None
        self.recovering = False

    def observe(self, sample, now):
        previous = self.previous
        self.previous = (now, sample.writes)
        elapsed = now - previous[0] if previous else 0
        if previous and (not 0 < elapsed <= 10 or sample.writes < previous[1]):
            # A sleep or reset breaks the observation window. Start a new baseline.
            self.since = self.quiet_since = None
            previous = None
            self.cpu_window.clear()
        rate = (sample.writes - previous[1]) / elapsed / 1024**2 if previous else 0
        warning = sample.memory == 2
        # Preview jobs use a short rolling load window. A spike defers this
        # attempt, without losing the whole observation window.
        self.cpu_window = [(t, v) for t, v in self.cpu_window if now - t < 10]
        self.cpu_window.append((now, sample.cpu))
        busy = sum(v for _, v in self.cpu_window) / len(self.cpu_window)
        cpu = busy if self.adaptive else sample.cpu
        reason = None
        if sample.memory not in (1, 2, 4):
            reason = "unknown"
        elif sample.memory == 4:
            reason = "memory"
        elif sample.disk < 10_000_000_000:
            reason = "disk"
        elif cpu >= (0.85 if self.adaptive else (0.75 if self.recovering else 0.90)):
            reason = "cpu"
        elif rate >= 8:
            reason = "paging"
        if reason:
            self.since = self.quiet_since = None
            self.recovering = not self.adaptive or reason in ("memory", "disk", "unknown") or self.recovering
            return reason

        # Yellow can persist on an otherwise responsive Mac. Require headroom
        # throughout the observation window, including the short lock recheck.
        if self.adaptive and sample.cpu >= 0.90:
            return "cpu"
        if cpu >= (0.85 if self.adaptive else 0.75) or rate >= 2:
            self.quiet_since = None
            if warning:
                self.since = None
                return "paging" if rate >= 2 else "cpu"
        elif self.quiet_since is None:
            self.quiet_since = now
        if self.since is None:
            self.since = now
        if warning and now - self.quiet_since < (10 if self.adaptive else 30):
            return "settling"
        return "ready" if now - self.since >= (60 if self.recovering else 3) else "settling"


def command_for(args):
    if not args:
        raise ValueError("expected xcodebuild or xcrun simctl boot <device UUID>")
    if args[0] == "xcodebuild":
        if any(a.startswith(("-jobs", "-parallelizeTargets", "-parallel-testing-enabled",
                             "SWIFT_COMPILATION_MODE=", "SWIFT_ENABLE_BATCH_MODE=",
                             "SWIFT_NUM_THREADS=", "OTHER_SWIFT_FLAGS=")) for a in args[1:]):
            raise ValueError("let garden-run set the compiler concurrency")
        return "build", ["/usr/bin/xcodebuild", *args[1:], "-jobs", "1",
                         "-parallel-testing-enabled", "NO", "SWIFT_COMPILATION_MODE=incremental",
                         "SWIFT_ENABLE_BATCH_MODE=NO", "OTHER_SWIFT_FLAGS=$(inherited) -j1 -num-threads 1"]
    if len(args) == 4 and args[:3] == ["xcrun", "simctl", "boot"]:
        return "simulator", ["/usr/bin/xcrun", "simctl", "boot", str(uuid.UUID(args[3]))]
    raise ValueError("only direct xcodebuild and xcrun simctl boot <device UUID> are supported")


def private_folder(path):
    path.mkdir(parents=True, exist_ok=True, mode=0o700)
    attrs = path.lstat()
    if attrs.st_uid != os.getuid() or not stat.S_ISDIR(attrs.st_mode) or attrs.st_mode & 0o077:
        raise OSError("unsafe queue directory")
    return path


def workspace_lock(cwd):
    for parent in [cwd, *cwd.parents]:
        candidate = parent / ".heavy-task.lock"
        if candidate.is_file():
            return candidate
    return None


@contextlib.contextmanager
def locks(paths):
    with contextlib.ExitStack() as stack:
        held = []
        acquired = True
        for path in paths:
            if not path:
                continue
            fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_NOFOLLOW, 0o600)
            stack.callback(os.close, fd)
            try:
                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                held.append(fd)
            except BlockingIOError:
                acquired = False
                break
        yield tuple(held) if acquired else None


# The launcher knows the command. Export only a short display name and fixed
# categories, never a path, device ID, command line or arbitrary build setting.
GENERIC = {"src", "sources", "source", "code", "源码", "源代码", "代码", "工程",
           "app", "apps", "apple", "macos", "ios", "mac", "client", "build",
           "output", "release", "project", "projects", "workspace", "windows"}
VERSION = re.compile(r"^(.+?)[ _-]+[vV]?(\d+(?:\.\d+){1,3})$")


def option(args, key):
    for i, arg in enumerate(args[:-1]):
        if arg == key and not args[i+1].startswith("-"):
            return args[i+1]
    return ""


def display_project(cwd, args):
    def safe(value):
        name = "".join(c if c.isalpha() or c.isdecimal() or c in " ._-" else "_"
                       for c in value).strip(" ._-")
        if not name or name.casefold() in GENERIC:
            return ""
        version = VERSION.match(name)
        if version and version[1].casefold() not in GENERIC:
            return version[1].rstrip(" _-") + " " + version[2]
        return name

    # Only ascend through known source containers. Do not name a task after
    # the user, their home, or a system staging directory.
    root = cwd
    stop = {Path.home(), Path.home() / "Documents", Path.home() / "Desktop",
            Path.home() / "Downloads", Path("/"), Path("/Users"), Path("/tmp"),
            Path("/private/tmp"), Path("/Volumes")}
    for _ in range(2):
        if root in stop or root.name.casefold() not in GENERIC:
            break
        root = root.parent
    folder = "" if root in stop or root.name.startswith(".") else safe(root.name)
    project = ""
    for key, suffix in [("-workspace", ".xcworkspace"), ("-project", ".xcodeproj")]:
        part = Path(option(args, key))
        if part.suffix.casefold() == suffix:
            project = safe(part.stem)
            if project:
                break
    # Versioned deliveries commonly contain a generic leaf and an English
    # Xcode name. Prefer the delivery label, e.g. 星河-3.2.5/源码.
    if folder and VERSION.match(folder):
        name = folder
    else:
        name = project or folder or safe(Path(option(args, "-scheme")).name)
    if not name:
        return "UnknownProject"
    return name if len(name) <= 36 else name[:21] + "..." + name[-12:]


def build_detail(args):
    config = {"release": "release", "debug": "debug"}.get(option(args, "-configuration").casefold())
    destination = option(args, "-destination")
    match = re.search(r"(?:^|[,/])\s*platform=([^,]+)", destination)
    platform = {"macos": "mac", "ios": "ios", "ios simulator": "iosSimulator",
                "watchos simulator": "watchSimulator", "tvos simulator": "tvSimulator",
                "visionos simulator": "visionSimulator"}.get(match.group(1).strip().casefold()) if match else None
    if not destination:
        platform = {"macosx": "mac", "iphonesimulator": "iosSimulator",
                    "iphoneos": "ios"}.get(option(args, "-sdk").casefold())
    # Do not confuse a scheme named "test" or a path named "archive" with an action.
    values = {"-scheme", "-destination", "-workspace", "-configuration", "-project", "-target",
              "-derivedDataPath", "-archivePath", "-sdk", "-resultBundlePath", "-xcconfig",
              "-testPlan", "-exportPath", "-exportOptionsPlist", "-clonedSourcePackagesDirPath"}
    actions = {a for i, a in enumerate(args) if not i or args[i-1] not in values}
    kinds = [("-exportArchive", "export"), ("archive", "archive"), ("test", "test"),
             ("test-without-building", "testOnly"), ("build-for-testing", "prepareTests"),
             ("analyze", "analyze"), ("-resolvePackageDependencies", "packages"),
             ("build", "compile"), ("clean", "clean")]
    work = next((kind for command, kind in kinds if command in actions), "compile")
    return {"work": work, "configuration": config, "platform": platform}


class Ticket:
    def __init__(self, folder, tool, action, cwd, args=(), automatic=False):
        self.root = folder
        self.id = str(uuid.uuid4())
        self.file = folder / (self.id + ".job") if folder else None
        name = display_project(cwd, args)
        self.base = dict(id=self.id, tool=tool, action=action, project=name,
                         folder=hashlib.sha256(os.fsencode(cwd)).hexdigest(), created=time.time())
        if action == "build" and args:
            self.base["detail"] = build_detail(args)
        self.automatic = automatic
        self.blocked_since = None
        if automatic:
            self.base["schedule"] = "automatic"
        self.last = None

    def observe_wait(self, reason, now):
        # Latch a decision on the original request, even across app restarts.
        if not self.automatic or self.base["schedule"] != "automatic":
            return
        if reason in ("ready", "lock"):
            self.blocked_since = None
            return
        if self.blocked_since is None:
            self.blocked_since = now
        if reason == "memory" or now - self.blocked_since >= 300:
            self.base["schedule"] = "critical" if reason == "memory" else "prolonged"

    def report(self, stage, reason):
        if self.last != (stage, reason):
            print("garden-run", self.id[:8], stage, reason, file=sys.stderr, flush=True)
            self.last = (stage, reason)
        if self.file:
            with tempfile.NamedTemporaryFile(dir=self.root, mode="w", delete=False) as target:
                json.dump(dict(self.base, stage=stage, reason=reason, updated=time.time()), target)
            os.replace(target.name, self.file)

    def decision(self):
        if not self.file:
            return "go"
        try:
            with (self.root / "reply.json").open("rb") as f:
                state = json.loads(f.read(4096))
            now = time.time()
            if not (isinstance(state["permit"], list) and isinstance(state["cancel"], list)):
                return "hold"
            if not now < state["until"] <= now + 8:
                return "hold"
            if self.id.upper() in state["cancel"]:
                return "cancel"
            if state["permit"] == [self.id.upper()]:
                return "go"
        except (OSError, ValueError, KeyError, TypeError):
            pass
        return "hold"


def run(ticket, command, paths, timeout, monitor):
    deadline = time.monotonic() + timeout
    stability = Stability(adaptive=ticket.automatic)
    ticket.report("waiting", "settling")
    if ticket.automatic:
        print("时景 · 自动排队，电脑稳定后启动。需要决定时请查看桌宠信封。", file=sys.stderr, flush=True)
    elif ticket.file:
        print("时景 · 在「照看电脑 → 安排重任务」确认。未获许可时保持等待，到期不启动。",
              file=sys.stderr, flush=True)
    while True:
        time.sleep(2)
        if time.monotonic() >= deadline:
            ticket.report("expired", "approval")
            return 75
        if ticket.decision() == "cancel":
            ticket.report("returned", "approval")
            return 75
        sample = monitor.sample()
        now = time.monotonic()
        reason = stability.observe(sample, now)
        ticket.observe_wait(reason, now)
        if reason != "ready":
            ticket.report("waiting", reason)
            continue
        ticket.report("waiting", "ready")
        if ticket.decision() != "go":
            continue
        with locks(paths) as acquired:
            if acquired is None:
                ticket.report("waiting", "lock")
                continue
            # No locks held while waiting on the user or a prolonged recovery.
            time.sleep(0.35)
            reason = stability.observe(monitor.sample(), time.monotonic())
            if reason == "memory":
                ticket.observe_wait(reason, time.monotonic())
            final = ticket.decision()
            if final == "cancel":
                ticket.report("returned", "approval")
                return 75
            if reason != "ready" or final != "go" or time.monotonic() >= deadline:
                ticket.report("waiting", reason)
                continue
            proc = subprocess.Popen(command, pass_fds=acquired)
            while True:
                try:
                    ticket.report("running", "ready")
                except OSError:
                    pass  # Keep ownership until the original command actually exits.
                try:
                    result = proc.wait(timeout=5)
                    break
                except subprocess.TimeoutExpired:
                    continue
            try:
                ticket.report("done" if result == 0 else "failed", "ready")
            except OSError:
                print("garden-run: completion receipt unavailable", file=sys.stderr)
            return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--local", action="store_true", help="resource checks only")
    mode.add_argument("--pet", action="store_true", help="require a live Chestnut scheduling permit")
    parser.add_argument("--edition", choices=["preview", "mac"], default="preview")
    parser.add_argument("--tool", choices=["Codex", "Devin", "Antigravity", "RunSlip", "Terminal"], default="Terminal")
    parser.add_argument("--timeout", type=int, default=1200, help="seconds to wait, up to 1 hour")
    parser.add_argument("command", nargs=argparse.REMAINDER)
    options = parser.parse_args()
    if not 1 <= options.timeout <= 3600:
        parser.error("timeout must be 1...3600 seconds")
    args = options.command
    args = args[1:] if args[:1] == ["--"] else args
    action, command = command_for(args)
    os.nice(12)
    cwd = Path.cwd().resolve()
    base = private_folder(Path.home() / "Library/Application Support/FocusGarden/WorkGate")
    folder = private_folder(base / options.edition) if options.pet else None
    if folder:
        for path in folder.glob("*.job"):
            try:
                if str(uuid.UUID(path.stem)) == path.stem and time.time() - path.lstat().st_mtime > 180:
                    path.unlink()
            except (OSError, ValueError):
                continue
    automatic = (options.pet and options.edition == "preview" and
                 os.environ.get("FOCUS_GARDEN_CHILD") == "1" and
                 options.tool in ("Codex", "Devin", "Antigravity"))
    ticket = Ticket(folder, options.tool, action, cwd, args, automatic=automatic)
    try:
        return run(ticket, command, [base / "heavy.lock", workspace_lock(cwd)], options.timeout, Monitor())
    except (OSError, ValueError, StopIteration, subprocess.SubprocessError):
        ticket.report("failed", "unknown")
        raise


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, StopIteration, subprocess.SubprocessError) as error:
        print("garden-run:", error, file=sys.stderr)
        sys.exit(75)
