#!/usr/bin/env python3
"""Run the display, Focus and deep link contracts without a booted device or GUI."""
import hashlib
import json
import platform
import subprocess
import tempfile
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROJECTION = ["Shared/LibraryProfile.swift", "System/Shared/SystemProjection.swift"]
SOURCES = [*PROJECTION, "System/App/FocusFilter.swift", "Tests/system_entries.swift"]
WIDGET = [*PROJECTION, "Widget/GardenWidget.swift"]
RENDER = "Tests/system_widget_render.swift"


def command(args):
    result = subprocess.run(args, cwd=ROOT, text=True, capture_output=True)
    if result.returncode:
        raise RuntimeError(result.stdout + result.stderr)
    return result.stdout.strip()


def main():
    evidence = ROOT / "release/evidence"
    evidence.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="shijing-entry-") as tmp:
        exe = str(Path(tmp) / "system-check")
        command(["xcrun","swiftc","-D","ACCEPTANCE",*SOURCES,"-o",exe])
        log = command([exe,"--profile",str(Path(tmp)/"qa")])
        print(log)
        sdk = command(["xcrun","--sdk","iphonesimulator","--show-sdk-path"])
        command(["xcrun","--sdk","iphonesimulator","swiftc","-swift-version","5","-target",
                 "arm64-apple-ios17.0-simulator","-sdk",sdk,"-typecheck",*WIDGET])
        print("PASS iOS Simulator SDK widget + AppIntent configuration typecheck")
        render = str(Path(tmp) / "render")
        command(["xcrun","swiftc","-D","WIDGET_RENDER_CHECK",*WIDGET,RENDER,"-o",render])
        previews = evidence / "widget-previews"
        rendered = command([render,str(previews)])
        print(rendered)
    digest = {s:hashlib.sha256((ROOT/s).read_bytes()).hexdigest() for s in sorted(set(SOURCES + WIDGET))}
    result = {"requirements":["FOCUS-F07"],"gate":["G01","G04","G05"],"type":"actual_local","time":datetime.now().astimezone().isoformat(),
              "environment":platform.platform(),"sdk":command(["xcrun","--sdk","iphonesimulator","--show-sdk-version"]),
              "command":"python3 Tests/system_check.py","exit_code":0,"sample":"2 projects, 1 active and 1 historical session, 20 s running, 15 s frozen",
              "source_sha256":digest,"results":log.splitlines()+["Widget source iOS SDK typecheck PASS"],
              "coverage":"Actual shared projection and SetFocusFilterIntent.perform invoked by a local test. System transition and physical device interaction remain separate checks."}
    (evidence/"system-contract.json").write_text(json.dumps(result,indent=2,ensure_ascii=False)+"\n")
    picture_result = {
        "requirements":["FOCUS-F07"],"gate":["G01","G04"],"type":"actual_local_offscreen","time":datetime.now().astimezone().isoformat(),
        "environment":platform.platform(),"command":"python3 Tests/system_check.py","exit_code":0,
        "renderer":"SwiftUI ImageRenderer, host macOS, 164×164 and 348×164 pt, 2x",
        "source_sha256":{s:hashlib.sha256((ROOT/s).read_bytes()).hexdigest() for s in WIDGET + [RENDER]},
        "results":rendered.splitlines(),
        "pictures":[{"path":str(p.relative_to(ROOT)),"sha256":hashlib.sha256(p.read_bytes()).hexdigest()}
                    for p in sorted(previews.glob("widget-*.png"))],
        "coverage":"Compiled production widget layout. Real WidgetKit scheduling, editing on SpringBoard and Focus switching have separate device checks."
    }
    (evidence/"system-render.json").write_text(json.dumps(picture_result,indent=2,ensure_ascii=False)+"\n")


if __name__ == "__main__":
    main()
