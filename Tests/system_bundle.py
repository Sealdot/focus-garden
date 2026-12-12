#!/usr/bin/env python3
"""Check a compiled widget bundle or deliver a real deep link to an installed simulator profile."""
import argparse
import hashlib
import json
import os
import platform
import plistlib
import re
import signal
import subprocess
import tempfile
import time
import uuid
from contextlib import contextmanager, nullcontext
from datetime import datetime
from pathlib import Path
from urllib.parse import urlencode
from acceptance import Client, ROOT, garden_ui_targets


def verify(label, ok):
    if not ok:
        raise AssertionError(label)
    print("PASS " + label, flush=True)


def info(bundle):
    return plistlib.loads((bundle / "Info.plist").read_bytes())


def metadata(bundle, term):
    folder = bundle / "Metadata.appintents"
    files = [f for f in folder.rglob("*") if f.is_file()]
    return any(term.encode() in f.read_bytes() for f in files)

def entitlements(bundle, values):
    exe = str(bundle / values["CFBundleExecutable"])
    if values.get("DTPlatformName") == "iphonesimulator":
        # Simulator signs ad hoc and embeds simulated permissions in a Mach-O section.
        architectures = subprocess.check_output(["lipo","-archs",exe],text=True).split()
        arch = platform.machine() if platform.machine() in architectures else architectures[0]
        table = subprocess.check_output(["otool","-arch",arch,"-X","-s","__TEXT","__entitlements",exe],text=True)
        raw = bytearray()
        for line in table.splitlines():
            columns = line.split()
            if columns and re.fullmatch(r"[0-9a-fA-F]{8,16}",columns[0]):
                for little_endian_word in columns[1:]:
                    raw.extend(bytes.fromhex(little_endian_word)[::-1])
        return plistlib.loads(bytes(raw))
    signature = subprocess.run(["codesign","-d","--xml","--entitlements","-",exe],check=True,capture_output=True)
    return plistlib.loads(signature.stdout)

def sim(*args):
    proc = subprocess.run(["xcrun", "simctl", *map(str,args)], capture_output=True, text=True, timeout=75)
    if proc.returncode:
        raise RuntimeError(proc.stderr)
    return proc.stdout.strip()

@contextmanager
def confirmation_test(plan, device, apps_directory, profile, task):
    probe = str(uuid.uuid4())
    out = ROOT / ".build/acceptance" / profile / ("system-ui-" + probe[:8])
    out.mkdir(parents=True)
    result_bundle = out / "navigation.xcresult"
    log_path = out / "system-ui.log"
    print(f"System UI artifacts: {out}", flush=True)
    configuration = plistlib.loads(plan.read_bytes())
    ui = garden_ui_targets(configuration)
    verify("built test plan includes GardenSystemUITests", bool(ui))
    values = {"GARDEN_PROBE":probe,"GARDEN_EXPECTED_TASK":task}
    for target in ui:
        target.setdefault("EnvironmentVariables",{}).update(values)
    # Keep __TESTROOT__ relative to the actual products while leaving the built plan intact.
    with tempfile.NamedTemporaryFile(dir=plan.parent,suffix=".xctestrun") as staged, log_path.open("w") as log:
        staged.write(plistlib.dumps(configuration))
        staged.flush()
        env = dict(os.environ, **{"TEST_RUNNER_"+k:v for k,v in values.items()})
        cmd = ["xcodebuild","test-without-building","-xctestrun",staged.name,"-destination","platform=iOS Simulator,id="+device,
               "-parallel-testing-enabled","NO","-maximum-concurrent-test-simulator-destinations","1","-jobs","2",
               "-only-testing:GardenSystemUITests","-resultBundlePath",str(result_bundle)]
        child = subprocess.Popen(cmd,env=env,stdout=log,stderr=subprocess.STDOUT)
        try:
            deadline = time.monotonic() + 180
            while time.monotonic() < deadline:
                if any(apps_directory.glob("*/Documents/"+probe+".ready")):
                    print("PASS isolated UI runner ready on the same device",flush=True)
                    break
                if child.poll() is not None:
                    raise AssertionError(f"UI runner exited before readiness ({child.returncode}); see {log_path}")
                time.sleep(0.25)
            else:
                raise AssertionError(f"UI runner did not signal readiness; see {log_path}")
            yield
            verify("real system confirmation and displayed record passed XCTest", child.wait(timeout=90) == 0)
            subprocess.run(["xcrun","xcresulttool","export","attachments","--path",str(result_bundle),
                            "--output-path",str(out/"attachments")],check=True,timeout=30)
        finally:
            if child.poll() is None:
                child.send_signal(signal.SIGINT)
                try:
                    child.wait(timeout=15)
                except subprocess.TimeoutExpired:
                    child.kill()
                    child.wait()

def confirm_route(folder, device, scheme, scope, sid, wait):
    ack = folder / "acceptance-route.json"
    prior = ack.stat().st_mtime_ns if ack.exists() else None
    url = scheme + "://open?" + urlencode({"space":scope,"session":sid})
    sim("openurl",device,url)
    print("Requested system URL; waiting for the application's navigation receipt.",flush=True)
    until = time.monotonic() + wait
    while time.monotonic() < until:
        if ack.exists() and ack.stat().st_mtime_ns != prior and json.loads(ack.read_text()) == {"id":sid,"scope":scope}:
            print("PASS URL routed from SpringBoard into the installed app for an existing session",flush=True)
            return
        time.sleep(0.25)
    raise AssertionError("no matching navigation receipt after openurl; inspect the SpringBoard confirmation and device log")

def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--app", required=True, type=Path)
    ap.add_argument("--device", help="an already booted, dedicated acceptance simulator")
    ap.add_argument("--resume-profile", help="relaunch the installed Acceptance app using an existing run profile, without changing its endpoint")
    ap.add_argument("--wait-seconds", type=int, default=35, help="allow time for the system Open confirmation and actual navigation")
    ap.add_argument("--ui-runner", type=Path, help="GardenPhone xctestrun from build-for-testing, for real system confirmation and editor UI verification")
    ap.add_argument("--evidence", type=Path, help="write the compiled-bundle record to this JSON file")
    args = ap.parse_args()
    if args.resume_profile and (not args.device or not re.fullmatch(r"run-[a-f0-9]{10}",args.resume_profile)):
        ap.error("--resume-profile requires --device and an existing run-xxxxxxxxxx identifier")
    if not 5 <= args.wait_seconds <= 300:
        ap.error("--wait-seconds must be between 5 and 300")
    if args.ui_runner and (not args.resume_profile or not args.ui_runner.is_file()):
        ap.error("--ui-runner requires an existing xctestrun file and --resume-profile")
    app = args.app
    ext = app / "PlugIns" / "GardenWidget.appex"
    parent, widget = info(app), info(ext)
    identifier = parent["CFBundleIdentifier"]
    verify("extension is embedded in the client", ext.is_dir() and widget["CFBundleIdentifier"] == identifier + ".widget")
    verify("WidgetKit extension registration", widget["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension")
    group = parent["GardenAppGroup"]
    request_schemes = [scheme for declaration in parent.get("CFBundleURLTypes",[])
                       for scheme in declaration.get("CFBundleURLSchemes",[])]
    verify("widget and host have the same resolved group and URL scheme",
           re.fullmatch(r"group\.[A-Za-z0-9.-]+", group) and group == widget["GardenAppGroup"]
           and widget["GardenURLScheme"] == parent["GardenURLScheme"] and widget["GardenURLScheme"] in request_schemes)
    for label,bundle,values in [("host",app,parent),("widget",ext,widget)]:
        verify(label+" executable includes the shared App Group entitlement",
               group in entitlements(bundle,values).get("com.apple.security.application-groups",[]))
    verify("Focus filter metadata compiled in containing app", metadata(app,"GardenFocusFilter"))
    verify("widget configuration intent metadata compiled in extension", metadata(ext,"GardenWidgetConfiguration"))
    if args.evidence:
        args.evidence.parent.mkdir(parents=True,exist_ok=True)
        binaries = [bundle/values["CFBundleExecutable"] for bundle,values in [(app,parent),(ext,widget)]]
        for bundle in [app,ext]:
            binaries.extend(bundle.glob("*.debug.dylib"))
        manifest = {str(p.relative_to(app)):hashlib.sha256(p.read_bytes()).hexdigest() for p in binaries}
        result = {"requirements":["FOCUS-F07"],"gate":"G05","type":"actual_local_bundle","exit_code":0,
                  "time":datetime.now().astimezone().isoformat(),"bundleID":identifier,"platform":parent["DTPlatformName"],
                  "version":parent["CFBundleShortVersionString"],"build":parent["CFBundleVersion"],
                  "group":group,"urlScheme":parent["GardenURLScheme"],"executable_sha256":manifest,
                  "verified":["embedded extension","WidgetKit registration","matching URL scheme and App Group",
                              "both executable entitlements","Focus metadata","Widget configuration metadata"],
                  "scope":"Bundle inspection. On-device installation, profile authorization and system callbacks require runtime verification."}
        args.evidence.write_text(json.dumps(result,indent=2,ensure_ascii=False)+"\n")
    if not args.device:
        return
    verify("device check is scoped to Acceptance", identifier.endswith(".acceptance"))
    device = args.device
    installed = Path(sim("get_app_container",device,identifier,"app"))
    verify("installed app identifier and build", info(installed)["CFBundleIdentifier"] == identifier
           and info(installed)["CFBundleVersion"] == parent["CFBundleVersion"])
    folder = Path(sim("get_app_container",device,identifier,group)) / "SystemEntries"
    state = json.loads((folder / "display.json").read_text())
    verify("App Group contains the installed app's display projection",
           state["schemaVersion"] == 1 and state["projects"] and state.get("lastSyncedAt") is not None and state["revision"] > 0)
    sid = state.get("latestId") or state.get("sessionId")
    verify("navigable session exists in the shared projection", bool(sid))
    host = Path(sim("get_app_container",device,identifier,"data"))
    case = nullcontext()
    if args.resume_profile:
        storage = host / "Documents" / args.resume_profile
        verify("existing on-device business profile is present", (storage/"studio.json").is_file())
        history = json.loads((storage/"studio.json").read_text())["snapshot"]["sessions"]
        record = next((row for row in history if row["id"] == sid), None)
        verify("target is an existing on-device record", record is not None)
        if args.ui_runner:
            verify("UI target is a finished record with an expected task", record["phase"] in ("completed","early") and bool(record["task"]))
            case = confirmation_test(args.ui_runner.resolve(),device,host.parent,args.resume_profile,record["task"])
    with case:
        if args.resume_profile:
            sim("launch","--terminate-running-process",device,identifier,"--profile",args.resume_profile,
                "-AppleLanguages","(zh-Hans)","-AppleLocale","zh_CN")
            resumed = Client(storage).send("state")
            verify("published scope and session match the live existing profile",
                   state["scope"] == hashlib.sha256(resumed["scope"].encode()).hexdigest()
                   and any(s["id"] == sid for s in resumed["snapshot"]["sessions"]))
        confirm_route(folder,device,parent["GardenURLScheme"],state["scope"],sid,args.wait_seconds)


if __name__ == "__main__":
    main()
