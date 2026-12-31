"""Isolated pressure, crossing-lock and no-relaunch checks. No real compiles."""
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Scripts import garden_run as gate


class GateTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.ok = gate.Sample(1, .35, 0, 30_000_000_000)

    def test_automatic_spikes_pressure_and_review(self):
        check = gate.Stability(adaptive=True)
        for t in range(0, 1200, 2):
            load = .80 if t % 30 == 28 else .50
            status = check.observe(gate.Sample(2, load, 0, self.ok.disk), t)
            if t >= 10:
                self.assertEqual(status, "ready")
        self.assertEqual(check.observe(gate.Sample(2, .99, 0, self.ok.disk), 1200), "cpu")
        self.assertEqual(check.observe(gate.Sample(2, .5, 0, self.ok.disk), 1202), "ready")
        for t in range(1204, 1240, 2):
            self.assertEqual(check.observe(gate.Sample(2, .98, 0, self.ok.disk), t), "cpu")
        self.assertEqual(check.observe(gate.Sample(4, .1, 0, self.ok.disk), 1240), "memory")
        self.assertEqual(check.observe(gate.Sample(1, .1, 0, 1), 1242), "disk")
        self.assertEqual(check.observe(gate.Sample(2, .1, 20*1024**2, self.ok.disk), 1244), "paging")
        ticket = gate.Ticket(self.root, "Codex", "build", self.root, automatic=True)
        for reason, t in [("cpu", 0), ("lock", 299), ("paging", 300), ("settling", 599)]:
            ticket.observe_wait(reason, t)
            self.assertEqual(ticket.base["schedule"], "automatic")
        ticket.observe_wait("cpu", 600)
        ticket.observe_wait("ready", 620)
        ticket.report("waiting", "ready")
        self.assertEqual(json.loads(ticket.file.read_text())["schedule"], "prolonged")
        self.assertEqual(ticket.decision(), "hold")
        ticket = gate.Ticket(self.root, "Codex", "simulator", self.root, automatic=True)
        ticket.observe_wait("memory", 0)
        ticket.observe_wait("ready", 10)
        self.assertEqual(ticket.base["schedule"], "critical")
        self.assertNotIn("schedule", gate.Ticket(self.root, "Terminal", "build", self.root).base)

    def test_recovery_resets_even_on_brief_rebound(self):
        guard = gate.Stability()
        for t in range(0, 61, 2):
            self.assertEqual(guard.observe(gate.Sample(4, .2, 100, self.ok.disk), t), "memory")
        for t in range(62, 122, 2):
            self.assertEqual(guard.observe(self.ok, t), "settling")
        self.assertEqual(guard.observe(gate.Sample(1, .85, 0, self.ok.disk), 122), "cpu")
        for t in range(124, 184, 2):
            self.assertEqual(guard.observe(self.ok, t), "settling")
        self.assertEqual(guard.observe(self.ok, 184), "ready")
        self.assertEqual(guard.observe(self.ok, 200), "settling")
        for t, (reason, value) in enumerate([("disk", (1,.1,0,5)), ("cpu",(1,.99,0,self.ok.disk)),
                              ("paging",(1,.2,30*1024**2,self.ok.disk)), ("memory",(4,.1,0,self.ok.disk)),
                              ("unknown",(0,.1,0,self.ok.disk))], start=201):
            self.assertEqual(guard.observe(gate.Sample(*value), t), reason)

    def test_quiet_warning_and_rebound(self):
        guard = gate.Stability()
        def read(t, cpu=.35, mb=5000, memory=2):
            return guard.observe(gate.Sample(memory, cpu, mb * 1024**2, self.ok.disk), t)
        for t in range(0, 30, 2):
            self.assertEqual(read(t), "settling")
        self.assertEqual(read(30), "ready")
        self.assertEqual(read(30.35, mb=5001), "paging")  # 1 MiB during lock recheck
        self.assertEqual(read(32, mb=5001), "settling")
        self.assertEqual(read(34, cpu=.75, mb=5001), "cpu")
        self.assertEqual(read(36, mb=5017), "paging")
        for t in range(38, 98, 2):
            self.assertEqual(read(t, mb=5017), "settling")
        self.assertEqual(read(98, mb=5017), "ready")
        self.assertEqual(read(100, mb=10), "settling")  # reset counter
        self.assertEqual(read(140, mb=10), "settling")  # sleep
        self.assertEqual(read(142, mb=10, memory=4), "memory")
        for t in range(144, 204, 2):
            self.assertEqual(read(t, mb=10), "settling")
        self.assertEqual(read(204, mb=10), "ready")

    def test_warning_needs_quiet_history_and_lock_recheck(self):
        guard = gate.Stability()
        for t in range(0, 40, 2):
            guard.observe(gate.Sample(1, .8, 0, self.ok.disk), t)
        yellow = gate.Sample(2, .3, 0, self.ok.disk)
        self.assertEqual(guard.observe(yellow, 40), "settling")
        for last, expected in [(yellow, 0), (gate.Sample(4, .3, 0, self.ok.disk), 75)]:
            ticket = gate.Ticket(self.root, "Codex", "build", self.root)
            with patch.object(gate.time, "sleep"), patch.object(gate.time, "monotonic", side_effect=range(200)), \
                 patch.object(ticket, "decision", return_value="go"), \
                 patch.object(gate.Monitor, "sample", side_effect=[yellow]*16 + [last]*10), \
                 patch.object(gate.subprocess, "Popen") as launch:
                launch.return_value.wait.return_value = 0
                result = gate.run(ticket, ["fixture"], [self.root/"heavy"], 40, object.__new__(gate.Monitor))
                self.assertEqual(result, expected)
                self.assertEqual(launch.call_count, int(expected == 0))

    def test_concurrency_and_direct_only(self):
        action, cmd = gate.command_for(["xcodebuild","-scheme","GardenMac","build"])
        self.assertEqual(action,"build")
        self.assertEqual(cmd[cmd.index("-jobs")+1],"1")
        self.assertIn("-j1 -num-threads 1",cmd[-1])
        for bad in [["bash","-c","echo bad"],["xcodebuild","-jobs","8"],["xcodebuild","OTHER_SWIFT_FLAGS=-j8"], ["xcrun","simctl","erase","all"]]:
            with self.assertRaises(ValueError):
                gate.command_for(bad)

    def test_explains_release_without_exporting_command(self):
        path = Path("/fake/private/output/星河-3.2.5/源码")
        args = ["xcodebuild", "-project", "apple/Star.xcodeproj", "-scheme", "StarMac",
                "-configuration", "Release", "-destination", "generic/platform=macOS",
                "-derivedDataPath", "/secret/build", "TOKEN=hidden", "build"]
        ticket = gate.Ticket(self.root, "Codex", "build", path, args)
        ticket.report("waiting", "memory")
        raw = ticket.file.read_text()
        row = json.loads(raw)
        self.assertEqual(row["project"], "星河 3.2.5")
        self.assertEqual(row["detail"], {"work": "compile", "platform": "mac", "configuration": "release"})
        for value in ["/fake", "/secret", "hidden", "TOKEN", "StarMac", "apple/", "xcodebuild"]:
            self.assertNotIn(value, raw)

    def test_project_and_work_fallbacks(self):
        self.assertEqual(gate.display_project(Path("/Demo/src"), []), "Demo")
        self.assertEqual(gate.display_project(Path("/repo/src"), ["-project", "sub/Notes.xcodeproj"]), "Notes")
        self.assertEqual(gate.display_project(Path("/"), ["-workspace", "/tmp/Reader.xcworkspace"]), "Reader")
        self.assertEqual(gate.display_project(Path.home() / "src", []), "UnknownProject")
        self.assertEqual(gate.display_project(Path("/"), ["-scheme", "Mini"]), "Mini")
        self.assertTrue(gate.display_project(Path("/" + "A"*60 + "-1.2.3/src"), []).endswith("1.2.3"))
        for action, kind in [("test", "test"), ("archive", "archive"), ("clean", "clean"),
                             ("build-for-testing", "prepareTests"), ("test-without-building", "testOnly"),
                             ("-resolvePackageDependencies", "packages"), ("build", "compile")]:
            details = gate.build_detail(["xcodebuild", "-scheme", "archive", "-configuration",
                                         "Debug", "-destination", "platform=iOS Simulator,name=Private", action])
            self.assertEqual(details, dict(work=kind, platform="iosSimulator", configuration="debug"))
        self.assertEqual(gate.build_detail(["xcodebuild", "-scheme", "test", "-configuration", "secret"]),
                         dict(work="compile", configuration=None, platform=None))

    def test_receipt_privacy_and_freshness(self):
        t=gate.Ticket(self.root,"RunSlip","build",self.root)
        t.report("waiting","ready")
        self.assertNotIn(str(self.root),t.file.read_text())
        self.assertEqual(t.decision(),"hold")
        for until,permit,cancel,expected in [(9,True,False,"hold"),(15,False,False,"hold"),(15,True,False,"go"),(15,True,True,"cancel")]:
            reply=dict(until=until,permit=[t.id.upper()] if permit else [],cancel=[t.id.upper()] if cancel else [])
            (self.root/"reply.json").write_text(json.dumps(reply))
            with patch.object(gate.time,"time",return_value=10):
                self.assertEqual(t.decision(),expected)

    def test_locks(self):
        files=[self.root/"global",self.root/".heavy-task.lock"]
        with gate.locks(files) as acquired:
            self.assertTrue(acquired)
            self.assertEqual(gate.workspace_lock(self.root),files[1])
            with gate.locks(files[::-1]) as second:
                self.assertFalse(second)
        with gate.locks(files) as acquired:
            self.assertTrue(acquired)

    def test_cancel_between_lock_and_start(self):
        t=gate.Ticket(self.root,"Devin","simulator",self.root)
        with patch.object(gate.time,"sleep"), patch.object(gate.time,"monotonic",side_effect=range(100)), \
             patch.object(t,"decision",side_effect=["go","go","go","go","cancel"]), \
             patch.object(gate.subprocess,"Popen") as popen, patch.object(gate.Monitor,"sample",return_value=self.ok):
            self.assertEqual(gate.run(t,["/usr/bin/false"],[self.root/"heavy"],60,object.__new__(gate.Monitor)),75)
            self.assertEqual(t.last[0],"returned")
            popen.assert_not_called()

    def test_driver_thread_count(self):
        if not sys.platform.startswith("darwin"):
            self.skipTest("macOS driver only")
        import subprocess
        src = Path(__file__).resolve().parents[1] / "App"
        _, args = gate.command_for(["xcodebuild","build"])
        flags=args[-1].split()[1:]
        commands=subprocess.check_output(["xcrun","swiftc","-###",*flags,"-c",str(src/"FeatureTips.swift"),str(src/"ComputerCare.swift")],text=True)
        self.assertEqual(commands.count("-num-threads 1"),2)
        self.assertNotIn("-num-threads 8",commands)

    def test_wait_and_launch(self):
        class Clock:
            now=0
            def sleep(self,seconds): self.now+=seconds
            def monotonic(self): return self.now
        clock=Clock()
        t=gate.Ticket(self.root,"Codex","build",self.root)
        marker=self.root/"started"
        class Read:
            def sample(reader):
                if clock.now < 12:
                    return gate.Sample(2,.3,0,self.ok.disk)
                return self.ok
        def respond():
            self.assertFalse(marker.exists())
            return "go" if clock.now >= 80 else "hold"
        with patch.object(gate.time,"sleep",clock.sleep), patch.object(gate.time,"monotonic",clock.monotonic):
            with patch.object(t,"decision",respond):
                self.assertEqual(gate.run(t,["/usr/bin/touch",str(marker)],[self.root/"heavy"],120,Read()),0)
            self.assertTrue(marker.is_file())
            self.assertEqual(json.loads(t.file.read_text())["stage"],"done")
            for decision in ("hold","cancel"):
                another=gate.Ticket(self.root,"Devin","build",self.root)
                with patch.object(another,"decision",return_value=decision):
                    self.assertEqual(gate.run(another,["/usr/bin/false"],[],9,Read()),75)
                    self.assertEqual(another.last[0],"returned" if decision=="cancel" else "expired")


if __name__ == "__main__":
    unittest.main()
