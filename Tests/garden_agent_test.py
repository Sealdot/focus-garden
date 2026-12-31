"""Exercise the adapter without launching a build, booting a device or touching the live queue."""
import fcntl
import io
import os
from pathlib import Path
import plistlib
import shlex
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Scripts import garden_agent as agent
from Scripts import garden_run as gate

BOOT = ["xcrun", "simctl", "boot", "0a032e8d-e634-48e4-8994-fdc321d1ca36"]
BUILD = ["xcodebuild", "-scheme", "Test Target", "-jobs", "4", "build"]
ON = {"garden.care.enabled": True, "garden.care.queue": True}
OFF = {**ON, "garden.care.queue": False}


def payload(tool, command):
    if tool == "Devin":
        return {"tool_name": "exec", "tool_input": {"command": command, "shell_id": "main"}}
    return {"toolCall": {"name": "run_command", "args": {"CommandLine": command}}}


class AgentTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.cwd = Path(tmp.name).resolve() / "Project" / "src"
        self.cwd.mkdir(parents=True)
        original = Path.cwd()
        self.addCleanup(os.chdir, original)
        os.chdir(self.cwd)

    def route(self, raw, tool, edition="preview"):
        argv = ["agent", "--edition", edition, "--route", tool, "--", *raw]
        # A successful exec never returns. Record the image and argument vector.
        with patch.object(sys, "argv", argv), patch.dict(os.environ, {}, clear=True), \
             patch.object(os, "execv", side_effect=SystemExit) as execute, self.assertRaises(SystemExit):
            agent.main()
        execute.assert_called_once()
        return execute.call_args.args

    def test_direct_only_and_quoting(self):
        command = "cd 'My App' && /usr/bin/xcodebuild -scheme 'Test Target' -jobs 4 build"
        new = agent.rewrite(command, "Devin", "mac")
        self.assertTrue(new.startswith("cd 'My App' && "))
        args = shlex.split(new.split(" && ", 1)[1])
        self.assertEqual(args[3:7], ["--edition", "mac", "--route", "Devin"])
        serial = agent.serial(args[8:])
        self.assertEqual(serial, ["xcodebuild", "-scheme", "Test Target", "build"])
        self.assertEqual(gate.command_for(serial)[0], "build")
        self.assertIsNone(agent.rewrite(new, "Devin", "mac"))
        self.assertEqual(agent.action(["xcrun", "xcodebuild", "build"]), ["xcodebuild", "build"])

    def test_queries_and_unrelated_work(self):
        for command in ["git status", "xcrun --find swiftc", "xcrun simctl list",
                        "xcodebuild -version", "xcodebuild -scheme A -showBuildSettings",
                        "xcodebuild -list -json", "echo xcodebuild", "echo hi\nxcodebuild",
                        "python3 garden_run.py --pet -- xcodebuild build", "xcodebuildx"]:
            self.assertIsNone(agent.rewrite(command, "Antigravity", "mac"))
            self.assertEqual(agent.hook(payload("Antigravity", command), "Antigravity", "mac"), {})
        self.assertEqual(agent.hook({"tool_name": "edit", "tool_input": {"command": "xcodebuild"}}, "Devin", "mac"), {})
        with patch.object(subprocess, "check_output", side_effect=AssertionError("read prefs for query")):
            for raw in (["xcodebuild", "-version"], ["xcrun", "simctl", "list"]):
                self.assertEqual(self.route(raw, "Codex"), ("/usr/bin/" + raw[0], raw))

    def test_off_preserves_original_exec(self):
        for tool in ("Codex", "Devin", "Antigravity"):
            for raw in (BUILD, ["xcrun", *BUILD], BOOT):
                with self.subTest(tool=tool, raw=raw), patch.object(
                        subprocess, "check_output", return_value=plistlib.dumps(OFF)):
                    self.assertEqual(self.route(raw, tool), ("/usr/bin/" + raw[0], raw))
        self.assertEqual(list(self.cwd.iterdir()), [])

    def test_hooks_off_do_not_rewrite(self):
        with patch.object(subprocess, "check_output", return_value=plistlib.dumps({})):
            for tool in ("Devin", "Antigravity"):
                for raw in (BUILD, ["xcrun", *BUILD], BOOT):
                    self.assertEqual(agent.hook(payload(tool, shlex.join(raw)), tool, "preview"), {})

    def test_on_routes_each_tool_once(self):
        for tool in ("Codex", "Devin", "Antigravity"):
            for raw in (BUILD, ["xcrun", *BUILD], BOOT):
                with self.subTest(tool=tool, raw=raw), patch.object(
                        subprocess, "check_output", return_value=plistlib.dumps(ON)):
                    image, args = self.route(raw, tool)
                    self.assertEqual(image, sys.executable)
                    self.assertEqual(args, [sys.executable, "-I", str(agent.HERE.with_name("garden_run.py")),
                                            "--pet", "--edition", "preview", "--tool", tool,
                                            "--", *agent.serial(agent.action(raw))])

    def test_hook_outputs_change_only_command(self):
        command = shlex.join(BOOT)
        for tool in ("Devin", "Antigravity"):
            with patch.object(subprocess, "check_output", return_value=plistlib.dumps(ON)):
                out = agent.hook(payload(tool, command), tool, "mac")
            new = agent.rewrite(command, tool, "mac")
            self.assertTrue(new.endswith(command))
            if tool == "Devin":
                self.assertEqual(out, {"hookSpecificOutput": {"hookEventName": "PreToolUse",
                                                              "updatedInput": {"command": new}}})
            else:
                self.assertEqual(out, {"overwrite": {"CommandLine": new}})
            self.assertEqual(agent.hook({}, tool, "mac"), {})

    def test_recheck_after_hook_and_switch_back(self):
        states = [ON, OFF, ON]
        with patch.object(subprocess, "check_output", side_effect=[plistlib.dumps(s) for s in states]):
            rewritten = agent.hook(payload("Devin", shlex.join(BUILD)), "Devin", "preview")
            command = rewritten["hookSpecificOutput"]["updatedInput"]["command"]
            forwarded = shlex.split(command)
            self.assertEqual(self.route(forwarded[forwarded.index("--")+1:], "Devin"), ("/usr/bin/xcodebuild", BUILD))
            self.assertIn("--pet", self.route(BUILD, "Devin")[1])

    def test_edition_and_care_settings(self):
        for edition, domain in (("mac", "studio.shijing.focusgarden"),
                                ("preview", "studio.shijing.focusgarden.waitpreview")):
            for values, enabled in [({}, False), ({"garden.care.enabled": True}, False),
                                    ({"garden.care.enabled": False, "garden.care.queue": True}, False),
                                    ({**ON, "garden.care.alertsPaused": True}, True)]:
                with patch.object(subprocess, "check_output", return_value=plistlib.dumps(values)) as read:
                    self.assertEqual(agent.coordination_enabled(edition), enabled)
                    self.assertEqual(read.call_args.args[0], ["/usr/bin/defaults", "export", domain, "-"])

    def test_off_explicit_route_still_holds_existing_project_lock(self):
        lock = self.cwd.parent / ".heavy-task.lock"
        lock.touch()

        def check_exec(image, args):
            self.assertEqual((image, args), ("/usr/bin/xcodebuild", BUILD))
            self.assertNotIn("FOCUS_GARDEN_CHILD", os.environ)
            with lock.open("r+") as other, self.assertRaises(BlockingIOError):
                fcntl.flock(other, fcntl.LOCK_EX | fcntl.LOCK_NB)

        with patch.object(subprocess, "check_output", return_value=plistlib.dumps(OFF)), \
             patch.object(os, "execv", side_effect=check_exec) as execute, \
             patch.object(sys, "argv", ["agent", "--route", "Codex", "--", *BUILD]), \
             patch.dict(os.environ, {}, clear=True):
            agent.main()
            execute.assert_called_once()
        with lock.open("r+") as other:
            fcntl.flock(other, fcntl.LOCK_EX | fcntl.LOCK_NB)

    def test_unreadable_settings_do_not_start_or_submit_a_job(self):
        for error in [subprocess.TimeoutExpired("defaults", 2), OSError(), plistlib.InvalidFileException()]:
            with patch.object(subprocess, "check_output", side_effect=error), \
                 patch.object(os, "execv") as execute, patch.object(sys, "stderr", io.StringIO()), \
                 patch.object(sys, "argv", ["agent", "--route", "Codex", "--", *BUILD]), \
                 self.assertRaises(SystemExit) as result:
                agent.cli()
            self.assertEqual(result.exception.code, 75)
            execute.assert_not_called()

    @unittest.skipUnless(sys.platform == "darwin", "uses macOS defaults")
    def test_live_preference_changes_without_reinstall(self):
        file = self.cwd / "test-switch.plist"
        with patch.dict(agent.DOMAINS, {"preview": str(file)}):
            for settings in (OFF, ON, OFF):
                file.write_bytes(plistlib.dumps(settings))
                for tool in ("Devin", "Antigravity"):
                    result = agent.hook(payload(tool, shlex.join(BOOT)), tool, "preview")
                    self.assertEqual(bool(result), settings["garden.care.queue"])
                self.assertEqual("--pet" in self.route(BUILD, "Codex")[1], settings["garden.care.queue"])


if __name__ == "__main__":
    unittest.main()
