import json
from pathlib import Path
import shlex
import subprocess
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Scripts import garden_agent as agent
from Scripts import garden_run as gate


class AgentTests(unittest.TestCase):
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
        self.assertEqual(agent.hook({"tool_name": "edit", "tool_input": {"command": "xcodebuild"}}, "Devin", "mac"), {})

    def test_hook_outputs_change_only_command(self):
        uuid = "0a032e8d-e634-48e4-8994-fdc321d1ca36"
        command = "xcrun simctl boot " + uuid
        samples = {"Devin": {"tool_name": "exec", "tool_input": {"command": command, "shell_id": "main"}},
                   "Antigravity": {"toolCall": {"name": "run_command", "args": {"CommandLine": command}}}}
        for tool, payload in samples.items():
            out = json.loads(subprocess.check_output(
                [sys.executable, "-I", str(agent.HERE), "--hook", tool],
                input=json.dumps(payload), text=True))
            new = agent.rewrite(command, tool, "mac")
            self.assertTrue(new.endswith(command))
            if tool == "Devin":
                self.assertEqual(out, {"hookSpecificOutput": {"hookEventName": "PreToolUse",
                                                              "updatedInput": {"command": new}}})
            else:
                self.assertEqual(out, {"overwrite": {"CommandLine": new}})
            self.assertEqual(agent.hook({}, tool, "mac"), {})


if __name__ == "__main__":
    unittest.main()
