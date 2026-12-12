#!/usr/bin/env python3
"""Exercise the settings form's save, conflict choices and reopen paths in two native clients."""
import argparse
import json
import sqlite3
import subprocess
import sys
import tempfile
import threading
from contextlib import closing
from pathlib import Path

from acceptance import Client, ROOT, stop
sys.path.insert(0, str(ROOT))
from Server import storage
from Server.server import make_server


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--products", type=Path, default=ROOT / ".build/ux22/Derived/Build/Products")
    parser.add_argument("--output", type=Path, help="write results and non-secret observed values as JSON")
    args = parser.parse_args()
    exe = args.products.resolve() / "Acceptance/FocusGarden.app/Contents/MacOS/FocusGarden"
    checks = []
    with tempfile.TemporaryDirectory(prefix="shijing-settings-") as tmp:
        root = Path(tmp)
        db = root / "service.sqlite"
        devices = {}
        with make_server(db, port=0) as api:
            thread = threading.Thread(target=api.serve_forever)
            thread.start()
            endpoint = f"http://127.0.0.1:{api.server_port}"

            def open_device(name, first=False):
                if name in devices:
                    stop(devices[name])
                client = Client(root / name)
                with (root / (name + ".log")).open("a") as log:
                    devices[name] = subprocess.Popen([str(exe), "--verify", "--profile", str(client.directory),
                                                       "--endpoint", endpoint], stdout=log, stderr=log)
                client.send("state")
                if first:
                    with closing(sqlite3.connect(db)) as conn, conn:
                        code = storage.new_code(conn)
                    client.send("pair", code=code)
                return client

            def project(state):
                return next((p for p in state["snapshot"]["projects"] if p["id"] == pid), {})

            def receive(client, **values):
                def matches(state):
                    p = project(state)
                    fields = {**p, **(p.get("preset") or {})}
                    return p and state["pending"] == 0 and all(fields.get(k) == v for k, v in values.items())
                return project(client.until(matches))

            def put(client, **edits):
                client.send("prefs-open", id=pid)
                client.send("prefs-edit", id=pid, **edits)
                return save(client, "saved")

            def save(client, result):
                state = client.send("prefs-save", id=pid)
                assert state["preferenceResult"] == result, (result, state)
                return state

            def record(label, **observed):
                checks.append(dict(test=label, observed=observed))
                print("PASS", label, flush=True)

            try:
                a, b = open_device("A", True), open_device("B", True)
                created = a.send("create", name="两端设置验收")
                pid = created["recent"]
                receive(b, cat="栗子")
                a.send("prefs-open", id=pid)
                a.send("prefs-edit", id=pid, cat="石榴")
                put(b, theme="night")
                observed = receive(a, theme="night", cat="栗子")
                save(a, "saved")
                synced = receive(b, theme="night", cat="石榴")
                assert synced["version"] == observed["version"] + 1
                a = open_device("A")
                receive(a, cat="石榴", theme="night")
                record("A 改伙伴名，B 先同步灯下主题，A 一次保存；两端及 A 重开保留两项",
                       after_remote=observed["version"], after_merge=synced["version"], cat=synced["cat"], theme=synced["preset"]["theme"])

                a.send("prefs-open", id=pid)
                a.send("prefs-edit", id=pid, seconds="900")
                put(b, sound=True)
                receive(a, sound=True)
                save(a, "saved")
                receive(b, sound=True, seconds=900, theme="night")
                record("同一 preset 的时长和音效可分别合并", seconds=900, sound=True)

                a.send("prefs-open", id=pid)
                a.send("prefs-edit", id=pid, cat="本机名字", theme="inherit")
                put(b, cat="远端名字", theme="dusk")
                remote = receive(a, cat="远端名字", theme="dusk")
                blocked = save(a, "conflicts")
                fields = {c["field"]:c for c in blocked["conflicts"]}
                assert set(fields) == {"cat","theme"}
                assert (fields["cat"]["original"], fields["cat"]["local"], fields["cat"]["remote"]) == ("石榴","本机名字","远端名字")
                assert (fields["theme"]["original"], fields["theme"].get("local"), fields["theme"]["remote"]) == ("night",None,"dusk")
                assert blocked["pending"] == 0 and project(blocked)["version"] == remote["version"]
                assert save(a, "conflicts")["conflicts"] == blocked["conflicts"]
                a.send("prefs-choose", id=pid, field="cat", choice="local")
                a.send("prefs-choose", id=pid, field="theme", choice="remote")
                a = open_device("A")
                reopened = a.send("prefs-open", id=pid)
                choices = {row["field"]:row.get("choice") for row in reopened["conflicts"]}
                assert choices == {"cat":"local","theme":"remote"}, choices
                assert reopened["draftCat"] == "本机名字"
                record("同字段显示原值和双方输入；重复保存不覆盖；重开保留每项选择",
                       conflicts=fields, choices=choices)

                put(b, cat="远端名字二")
                latest = receive(a, cat="远端名字二")
                blocked = save(a, "conflicts")
                fields = {c["field"]:c for c in blocked["conflicts"]}
                assert fields["cat"].get("choice") is None and fields["cat"]["remote"] == "远端名字二"
                assert fields["theme"]["choice"] == "remote"
                a.send("prefs-choose", id=pid, field="cat", choice="local")
                data_file = a.directory / "studio.json"
                intact = data_file.with_suffix(".bak")
                data_file.rename(intact)
                data_file.mkdir()
                try:
                    failed = save(a, "failed")
                    assert failed["pending"] == 0 and project(failed) == latest
                    assert not any(i.get("remoteProject",{}).get("cat") == "远端名字二" for i in failed["issues"])
                finally:
                    data_file.rmdir()
                    intact.rename(data_file)
                a = open_device("A")
                restored = a.send("prefs-open", id=pid)
                assert {c["field"]:c.get("choice") for c in restored["conflicts"]} == {"cat":"local","theme":"remote"}
                record("冲突决议写盘失败后保留双方和选择，重开可重试", pending=failed["pending"])
                save(a, "saved")
                final = receive(b, cat="本机名字", theme="dusk", seconds=900, sound=True)
                assert final["version"] == latest["version"] + 1
                a, b = open_device("A"), open_device("B")
                state = a.until(lambda x: project(x).get("version") == final["version"] and x["pending"] == 0)
                archived = next(i for i in state["issues"] if i.get("remoteProject",{}).get("cat") == "远端名字二" and i.get("resolved"))
                assert any(op.get("project",{}).get("cat") == "本机名字" and op.get("baseProject",{}).get("cat") == "石榴" for op in archived["operations"])
                assert receive(b, cat="本机名字", theme="dusk") == project(state)
                assert not a.send("prefs-open", id=pid)["conflicts"]
                with closing(sqlite3.connect(db)) as conn:
                    assert json.loads(conn.execute("SELECT body FROM projects WHERE id=?", (pid,)).fetchone()[0]) == final
                record("远端二次修改后仅该字段重新确认；选择结果、双方原件及 SQLite 回读",
                       version=final["version"], merged_cat=final["cat"], merged_theme=final["preset"]["theme"],
                       archived_local="本机名字", archived_remote="远端名字二")

                # Both forms commit against the same base. Release the real database writer
                # only after both native outboxes contain their operation.
                for c in (a,b): c.send("prefs-open", id=pid)
                a.send("prefs-edit", id=pid, seconds="1200")
                b.send("prefs-edit", id=pid, sound=False)
                with closing(sqlite3.connect(db)) as writer:
                    writer.execute("BEGIN IMMEDIATE")
                    for c in (a,b):
                        assert save(c, "saved")["pending"] == 1
                    writer.commit()
                merged = receive(a, seconds=1200, sound=False)
                assert merged == receive(b, seconds=1200, sound=False)
                issues = a.send("state")["issues"] + b.send("state")["issues"]
                assert any(i["reason"]=="version_conflict" and i.get("resolved") and i["key"]==pid for i in issues)
                record("两端同版本提交后真实 409 也保留独立预设字段", seconds=1200, sound=False, version=merged["version"])
                # The same form also creates personal defaults before a backing Project exists.
                for c in (a,b): c.send("prefs-open")
                a.send("prefs-edit", cat="个人伙伴")
                b.send("prefs-edit", theme="dusk")
                assert b.send("prefs-save")["preferenceResult"] == "saved"
                def personal(state):
                    return next((p for p in state["snapshot"]["projects"] if p["id"]=="__personal_defaults__"), {})
                a.until(lambda state: personal(state).get("preset",{}).get("theme") == "dusk")
                assert a.send("prefs-save")["preferenceResult"] == "saved"
                personal_final = personal(b.until(lambda state: personal(state).get("cat")=="个人伙伴"))
                assert personal_final["preset"]["theme"] == "dusk"
                assert receive(b, seconds=1200) == merged
                record("个人默认首次并发创建按字段合并，项目预设隔离", cat="个人伙伴", theme="dusk")
            finally:
                for proc in devices.values():
                    stop(proc)
                api.shutdown()
                thread.join()
    if args.output:
        args.output.write_text(json.dumps(checks, ensure_ascii=False, indent=2)+"\n")
    print(f"PASS all {len(checks)}", flush=True)


if __name__ == "__main__":
    main()
