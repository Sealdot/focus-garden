#!/usr/bin/env python3
"""Opt-in local adapter. Preserve the agent's own permission and execution path.

A pre-tool hook only proposes a new command line. It never executes input,
approves a request, contacts the app, or stores arguments. The agent runs the
adapter in the original working directory if its own policies permit it.
"""
import argparse
import json
import os
from pathlib import Path
import re
import shlex
import sys

HERE = Path(__file__).resolve()
QUERIES = {"-version", "-help", "-usage", "-list", "-showsdks",
           "-showBuildSettings", "-showdestinations", "-showBuildSettingsForIndex",
           "-showTestPlans", "-enumerate-tests", "-checkFirstLaunchStatus"}
# Keep the command tail byte-for-byte, including quoting and redirections.
# Accept at most one leading directory change. Do not parse a shell program.
DIRECT = re.compile(
    r"""^(?P<cd>[ \t]*(?:cd[ \t]+(?:[^\s;&|<>'"`$\\]+|'[^'\n]+'|"[^"\n]+")[ \t]*&&[ \t]*)?)"""
    r"""(?P<exe>(?:/usr/bin/)?(?:xcodebuild|xcrun))(?P<args>[ \t].*|)$"""
)


def action(args):
    if args[:2] == ["xcrun", "xcodebuild"]:
        args = args[1:]
    if args[:1] == ["xcodebuild"] and not QUERIES.intersection(args):
        return args
    if args[:3] == ["xcrun", "simctl", "boot"] and len(args) == 4:
        return args
    return None


def rewrite(command, tool, edition):
    if not isinstance(command, str) or "\n" in command:
        return None
    match = DIRECT.fullmatch(command)
    if not match:
        return None
    exe = os.path.basename(match["exe"])
    tail = match["args"]
    try:
        if not action([exe] + shlex.split(tail)):
            return None
    except ValueError:
        return None
    prefix = shlex.join(["/usr/bin/python3", "-I", str(HERE), "--edition", edition,
                         "--route", tool, "--", exe])
    return match["cd"] + prefix + tail


def hook(data, tool, edition):
    if not isinstance(data, dict):
        return {}
    if tool == "Devin" and data.get("tool_name") == "exec":
        inputs = data.get("tool_input")
        new = rewrite(inputs.get("command"), tool, edition) if isinstance(inputs, dict) else None
        if new:
            return {"hookSpecificOutput": {"hookEventName": "PreToolUse",
                                           "updatedInput": {"command": new}}}
    if tool == "Antigravity":
        call = data.get("toolCall")
        if isinstance(call, dict) and call.get("name") == "run_command":
            args = call.get("args")
            if isinstance(args, dict):
                for key in ("CommandLine", "command_line", "command"):
                    new = rewrite(args.get(key), tool, edition)
                    if new:
                        return {"overwrite": {key: new}}
    return {}


def serial(args):
    # A cooperating caller may already set -jobs. The launcher supplies 1.
    out = []
    i = 0
    while i < len(args):
        if args[i] == "-jobs" and i+1 < len(args) and args[i+1].isdecimal():
            i += 2
        elif args[i] == "-parallel-testing-enabled" and args[i+1:i+2] == ["NO"]:
            i += 2
        else:
            out.append(args[i])
            i += 1
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--edition", choices=["mac", "preview"], default="mac")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--hook", choices=["Antigravity", "Devin"])
    mode.add_argument("--route", choices=["Codex", "Devin", "Antigravity"])
    parser.add_argument("command", nargs=argparse.REMAINDER)
    opts = parser.parse_args()
    if opts.hook:
        try:
            print(json.dumps(hook(json.load(sys.stdin), opts.hook, opts.edition)))
        except (ValueError, UnicodeError):
            print("{}")
        return
    raw = opts.command[1:] if opts.command[:1] == ["--"] else opts.command
    if not raw or raw[0] not in ("xcodebuild", "xcrun"):
        parser.error("expected xcodebuild or xcrun")
    args = action(raw)
    if not args:
        os.execv("/usr/bin/" + raw[0], raw)
    os.environ["FOCUS_GARDEN_CHILD"] = "1"
    os.execv(sys.executable, [sys.executable, "-I", str(HERE.with_name("garden_run.py")),
                              "--pet", "--edition", opts.edition, "--tool", opts.route,
                              "--", *serial(args)])


if __name__ == "__main__":
    main()
