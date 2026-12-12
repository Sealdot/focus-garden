#!/usr/bin/env python3
"""Run against built Acceptance apps, one dedicated iPhone simulator and an isolated SQLite database."""
import argparse
import filecmp
import json
import os
import plistlib
import signal
import socket
import subprocess
import sys
import time
import uuid
from datetime import datetime
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

ROOT = Path(__file__).resolve().parents[1]
BUNDLE = "studio.shijing.focusgarden.acceptance"


def wait_for(f, label, timeout=25):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        found = f()
        if found:
            return found
        time.sleep(0.15)
    raise AssertionError(f"timeout: {label}")


def sim(*args, check=True, timeout=90):
    result = subprocess.run(["xcrun", "simctl", *map(str, args)], timeout=timeout,
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    if check and result.returncode:
        raise RuntimeError(f"simctl {args[0]}: {result.stderr}")
    return result.stdout.strip()


def stop(proc):
    if proc and proc.poll() is None:
        proc.terminate()
        try:
            proc.wait(timeout=8)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait(timeout=8)


def install_phone(device, app):
    existing = sim("get_app_container", device, BUNDLE, "app", check=False)
    if existing:
        installed = Path(existing)
        files = [f.relative_to(app) for f in app.rglob("*") if f.is_file()]
        if all((installed / f).is_file() and filecmp.cmp(app / f, installed / f, shallow=False) for f in files):
            return
    # A new runtime may register its system apps and extensions during the first installation.
    sim("install", device, app, timeout=720)


class Client:
    def __init__(self, directory):
        self.directory = directory

    def send(self, action, *, expect_ok=True, **values):
        token = uuid.uuid4().hex
        self.directory.mkdir(parents=True, exist_ok=True)
        tmp = self.directory / "request.tmp"
        tmp.write_text(json.dumps(dict(action=action, token=token, **values)))
        tmp.replace(self.directory / "command.json")

        def read():
            file = self.directory / "response.json"
            if file.exists():
                result = json.loads(file.read_text())
                if result["token"] == token:
                    if expect_ok: assert result["ok"], (action, result)
                    return result
            return None
        return wait_for(read, f"{action} at {self.directory}", 60)

    def until(self, check):
        def read():
            value = self.send("state")
            return value if check(value) else None
        return wait_for(read, "client convergence", 50)


def get_session(state, sid):
    return next((s for s in state["snapshot"]["sessions"] if s["id"] == sid), {})

def garden_ui_targets(configuration):
    if "TestConfigurations" in configuration:
        targets = [t for c in configuration["TestConfigurations"] if c.get("IsEnabled",True) for t in c["TestTargets"]]
    else:
        targets = [v for k,v in configuration.items() if k != "__xctestrun_metadata__" and isinstance(v,dict)]
    return [t for t in targets if t.get("BlueprintName") == "GardenSystemUITests" or "GardenSystemUITests.xctest" in t.get("TestBundlePath","")]

def active(state):
    return next(s for s in state["snapshot"]["sessions"] if s["phase"] in ("running", "paused"))


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--device", required=True, help="UDID of a dedicated, shut down iPhone simulator")
    ap.add_argument("--runtime-only", action="store_true", help="Run the iOS binary without SpringBoard or screen capture")
    ap.add_argument("--ui-runner", type=Path, help="GardenPhone build-for-testing .xctestrun; defaults to the unique GardenPhone_*.xctestrun under --products")
    ap.add_argument("--products", type=Path, default=ROOT / ".build/ux22/Derived/Build/Products")
    args = ap.parse_args()
    if not args.runtime_only and args.ui_runner is None:
        plans = sorted(args.products.glob("GardenPhone_*.xctestrun"))
        if len(plans) == 1:
            args.ui_runner = plans[0]
    if not args.runtime_only and not (args.ui_runner and args.ui_runner.is_file()):
        ap.error("installed simulator verification needs --ui-runner <GardenPhone build-for-testing .xctestrun> to respond to SpringBoard")
    if not args.runtime_only:
        try:
            valid_ui_plan = bool(garden_ui_targets(plistlib.loads(args.ui_runner.read_bytes())))
        except (OSError,ValueError,TypeError,KeyError,plistlib.InvalidFileException) as err:
            ap.error("cannot read GardenPhone test plan: "+str(err))
        if not valid_ui_plan:
            ap.error("--ui-runner must contain the enabled GardenSystemUITests target")
    device = args.device
    products = args.products.resolve()
    mac_exe = products / "Acceptance/FocusGarden.app/Contents/MacOS/FocusGarden"
    phone_app = products / "Acceptance-iphonesimulator/FocusGarden.app"
    assert mac_exe.is_file() and phone_app.exists(), "Build both Acceptance products first"
    inventory = json.loads(sim("list", "devices", "-j"))["devices"]
    assert any(d["udid"] == device and d["state"] == "Shutdown" for group in inventory.values() for d in group), "Use a dedicated shut down simulator"
    profile = "run-" + uuid.uuid4().hex[:10]
    out = ROOT / ".build/acceptance" / profile
    out.mkdir(parents=True)
    report = out / "results.txt"

    def log(line):
        text = f"{datetime.now().isoformat(timespec='seconds')}  {line}"
        print(text, flush=True)
        with report.open("a") as file:
            file.write(text + "\n")

    server_proc = mac_proc = phone_proc = None
    mac = Client(out / "mac")
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    url = f"http://127.0.0.1:{port}"

    def start_server():
        nonlocal server_proc
        with (out / "server.log").open("a") as file:
            server_proc = subprocess.Popen([sys.executable, str(ROOT/"Server/server.py"), "--db", str(out/"test.sqlite3"),
                                             "--port", str(port)], stdout=file, stderr=file)
        def ready():
            try:
                with urlopen(url+"/health/ready", timeout=1) as response:
                    return response.status == 200
            except URLError:
                return False
        wait_for(ready, "server start")

    def start_mac():
        nonlocal mac_proc
        with (out / "mac.log").open("a") as file:
            mac_proc = subprocess.Popen([str(mac_exe), "--verify", "--profile", str(mac.directory), "--endpoint", url],
                                        stdout=file, stderr=file)
        mac.send("state")

    def start_phone():
        nonlocal phone_proc
        if args.runtime_only:
            with (out / "phone.log").open("a") as file:
                phone_proc = subprocess.Popen(["xcrun","simctl","spawn","--standalone",device,
                    str(phone_app / "FocusGarden"),"--standalone","--profile",str(phone.directory),"--endpoint",url],
                    start_new_session=True, stdout=file, stderr=file)
        else:
            sim("launch", device, BUNDLE, "--profile", profile, "--endpoint", url, "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN")

    def stop_phone():
        if args.runtime_only:
            if phone_proc and phone_proc.poll() is None:
                os.killpg(phone_proc.pid, signal.SIGTERM)
                stop(phone_proc)
        else:
            sim("terminate", device, BUNDLE)

    def pair_code():
        return subprocess.check_output([sys.executable, str(ROOT/"Server/manage.py"), "pair-code", "--db", str(out/"test.sqlite3")], text=True).strip()

    def replay(op, expected):
        request = Request(url + "/v1/changes", data=json.dumps(op).encode(), headers={**auth, "Content-Type":"application/json"})
        try:
            with urlopen(request, timeout=4) as reply:
                status, result = reply.status, json.load(reply)
        except HTTPError as err:
            status, result = err.code, json.load(err)
        assert status == expected, (status, result)
        return result

    try:
        if args.runtime_only:
            log(f"iOS 模拟运行时独立进程（无界面）；验收目录 {out}")
            phone = Client(out / "phone")
        else:
            log(f"启动后台模拟器 {device}；验收目录 {out}")
            sim("boot", device)
            sim("bootstatus", device, "-b", timeout=180)
            install_phone(device, phone_app)
            container = Path(sim("get_app_container", device, BUNDLE, "data"))
            phone = Client(container / "Documents" / profile)
        start_server()
        start_mac()
        start_phone()
        mac.send("pair", code=pair_code())
        phone.send("pair", code=pair_code())
        pair = Request(url+"/v1/pair", data=json.dumps({"code":pair_code()}).encode(), headers={"Content-Type":"application/json"})
        with urlopen(pair, timeout=5) as result:
            info = json.load(result)
        auth = {"Authorization":"Bearer "+info["token"], "X-Instance-ID":info["identity"]["serverInstanceID"],
                "X-Library-ID":info["identity"]["libraryID"]}
        phone.until(lambda x: x["connection"] == "已同步")
        mac.send("create")
        p = phone.until(lambda x: x["snapshot"]["projects"])["snapshot"]["projects"][0]
        assert (p["name"],p["cat"],p["coat"]) == ("开发见想","栗子","calico")
        mac.send("start", seconds=30, task="做截图导入", tags="开发，原型")
        a = active(mac.send("state"))
        sid = a["id"]
        b = phone.until(lambda x: get_session(x,sid).get("phase") == "running")
        m = mac.send("state")
        assert a["projectID"] == p["id"] and active(b) == a and abs(b["remaining"]-m["remaining"]) <= 1
        log(f"Mac 发起 30 秒 → iPhone 同场 {sid}，双方剩余 {m['remaining']}/{b['remaining']} 秒，项目、猫、任务、标签一致")
        mac.send("capture", view="studio")
        mac.send("capture", view="companion")
        if not args.runtime_only:
            sim("io", device, "screenshot", out/"iphone-running.png")
        phone.send("pause", id=sid)
        m = mac.until(lambda x: get_session(x,sid).get("phase") == "paused")
        frozen = m["remaining"]
        stop(server_proc)
        stop_phone()
        stop(mac_proc)
        time.sleep(1.2)
        start_mac()
        start_phone()
        for client in [mac, phone]:
            state = client.send("state")
            assert active(state)["phase"] == "paused" and state["remaining"] == frozen and state["recent"] == p["id"]
        log(f"iPhone 暂停 → Mac 收到；停服并杀掉两端进程，离线重开仍暂停在 {frozen} 秒")
        start_server()
        mac.send("resume", id=sid)
        state = phone.until(lambda x: get_session(x,sid).get("phase") == "running")
        before, t0 = state["remaining"], time.monotonic()
        stop_phone()
        time.sleep(2.1)
        start_phone()
        state = phone.send("state")
        delta = time.monotonic()-t0
        assert active(state)["phase"] == "running"
        assert abs(state["remaining"] - max(0, before - delta)) <= 1.4, (state["remaining"],before,delta)
        log(f"Mac 继续 → iPhone 运行中退出再开，实过 {delta:.1f} 秒，剩余 {before} → {state['remaining']} 秒")
        phone.until(lambda x: x["remaining"] == 0)
        note = "第一张截图进库了"
        phone.send("finish", id=sid, note=note)
        for c in [phone,mac]:
            state = c.until(lambda x: get_session(x,sid).get("phase") == "completed" and x["pending"] == 0)
            assert get_session(state,sid)["note"] == note and len(state["snapshot"]["rewards"]) == 1
        scene_hash = get_session(state,sid)["scenePhoto"]
        assert len(scene_hash)==64
        mac.send("fetch", id=scene_hash)
        log("iPhone 到时收工，两端各一条相同手记、一次奖励，Mac 下载并校验该场相片")
        mac.send("start", seconds=6, task="离线校对")
        sid2 = active(mac.send("state"))["id"]
        phone.until(lambda x: get_session(x,sid2).get("phase") == "running")
        stop(server_proc)
        phone.until(lambda x: x["remaining"] == 0 and x["connection"] == "离线")
        phone.send("finish", id=sid2, note="")
        saved = json.loads((phone.directory/"studio.json").read_text())
        pending_finish = next(op for op in saved["pending"] if op.get("session",{}).get("id") == sid2)
        stop_phone()
        start_phone()
        state = phone.until(lambda x: x["connection"] == "离线")
        assert state["pending"] == 1 and len(state["snapshot"]["rewards"]) == 2 and get_session(state,sid2)["phase"] == "completed"
        start_server()
        for c in [mac,phone]:
            state = c.until(lambda x: x["pending"] == 0 and get_session(x,sid2).get("phase") == "completed")
            assert len(state["snapshot"]["sessions"]) == len(state["snapshot"]["rewards"]) == 2
        for _ in range(2):
            snap = replay(pending_finish, 200)
            assert len(snap["sessions"]) == len(snap["rewards"]) == 2
        stale = dict(id=str(uuid.uuid4()), session=a)
        snap = replay(stale, 409)
        assert next(s for s in snap["sessions"] if s["id"] == sid)["phase"] == "completed"
        log("第二场 iPhone 离线无备注收工、杀进程重开、联网自动补传；重复提交两次均 200，迟到的旧版本 409，仍是两场两奖")
        phone.send("start", seconds=30)
        sid3 = active(phone.send("state"))["id"]
        mac.until(lambda x: get_session(x,sid3).get("phase") == "running")
        time.sleep(1.2)
        mac.send("pause", id=sid3)
        mac.send("finish", id=sid3, note="")
        state = phone.until(lambda x: get_session(x,sid3).get("phase") == "early")
        record = get_session(state,sid3)
        elapsed = record["ended"] - record["started"] - sum(p["end"]-p["start"] for p in record["pauses"])
        assert 1 <= elapsed < 30 and len(state["snapshot"]["rewards"]) == 2
        phone.send("edit", id=sid3, task="回归导入", tags="回归，回归，截图", note="补记成功")
        state = mac.until(lambda x: get_session(x,sid3).get("note") == "补记成功")
        assert get_session(state,sid3)["tags"] == ["回归","截图"] and get_session(state,sid3)["task"] == "回归导入"
        assert len(state["snapshot"]["sessions"]) == 3 and len(state["snapshot"]["rewards"]) == 2
        log(f"iPhone 发起，Mac 暂停后提前结束，实际投入 {elapsed:.2f} 秒；iPhone 后补任务、标签、手记同步至 Mac。最终 3 条记录 / 2 次奖励")
        if not args.runtime_only:
            sim("io", device, "screenshot", out/"iphone-finished.png")
        with urlopen(Request(url+"/v1/state",headers=auth), timeout=3) as reply:
            (out/"final-state.json").write_text(json.dumps(json.load(reply), ensure_ascii=False, indent=2))
        if not args.runtime_only:
            system = subprocess.run([sys.executable, str(ROOT / "Tests/system_bundle.py"), "--app", str(phone_app),
                                     "--device", device,"--resume-profile",profile,"--ui-runner",str(args.ui_runner),"--wait-seconds","90"],
                                    text=True, capture_output=True)
            (out/"system-entry.log").write_text(system.stdout+system.stderr)
            assert system.returncode == 0, "system entry check: "+system.stderr[-500:]
            log("已实际投递场次深链并检查共享容器")
        log("PASS")
    except Exception as error:
        log(f"FAIL · {type(error).__name__} · {error}")
        raise
    finally:
        stop(mac_proc)
        stop(server_proc)
        if args.runtime_only:
            stop_phone()
        else:
            sim("shutdown", device, check=False)
            def did_shutdown():
                inventory=json.loads(sim("list","devices","--json"))["devices"]
                return any(item["udid"]==device and item["state"]=="Shutdown" for group in inventory.values() for item in group)
            wait_for(did_shutdown,"dedicated simulator fully shut down",90)
            log("已核对专用模拟器状态为 Shutdown")
        log("已停止本次验收进程")


if __name__ == "__main__":
    main()
