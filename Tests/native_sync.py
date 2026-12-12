#!/usr/bin/env python3
"""Exercise the native Mac client against two real SQLite workspaces and a loopback fault proxy."""
import argparse
import json
import socket
import subprocess
import sys
import time
import uuid
from pathlib import Path
from urllib.request import Request, urlopen
from urllib.error import URLError
from acceptance import ROOT, Client, active, get_session, stop, wait_for


def port():
    with socket.socket() as s:
        s.bind(("127.0.0.1",0))
        return s.getsockname()[1]


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--products",type=Path,default=ROOT/".build/ux22/Derived/Build/Products")
    ap.add_argument("--cooldown",action="store_true",help="also wait for the real five-minute recovery probe")
    args=ap.parse_args()
    exe=args.products.resolve()/"Acceptance/FocusGarden.app/Contents/MacOS/FocusGarden"
    base=ROOT/".build/ux22"/("native-"+uuid.uuid4().hex[:10])
    base.mkdir(parents=True)
    results=[]
    processes=[]
    def record(test, **sample):
        results.append(dict(test=test,**sample))
        (base/"checks.json").write_text(json.dumps(results,ensure_ascii=False,indent=2))
        print("PASS",test,flush=True)
    def launch(argv,name):
        with (base/(name+".log")).open("a") as file:
            p=subprocess.Popen(argv,stdout=file,stderr=file)
        processes.append(p)
        return p
    def service(name):
        n=port()
        db=base/(name+".sqlite3")
        u=f"http://127.0.0.1:{n}"
        launch([sys.executable,str(ROOT/"Server/server.py"),"--port",str(n),"--db",str(db)],name)
        wait_for(lambda:ready(u),"ready")
        return u,db
    def ready(url):
        try:
            with urlopen(url+"/health/ready",timeout=1) as r:return r.status==200
        except OSError:return False
    def code(db):
        return subprocess.check_output([sys.executable,str(ROOT/"Server/manage.py"),"pair-code","--db",str(db)],text=True).strip()
    def token(url,db):
        with urlopen(Request(url+"/v1/pair",data=json.dumps({"code":code(db)}).encode()),timeout=3) as r:
            ident=json.load(r)
        return {"Authorization":"Bearer "+ident["token"],"X-Instance-ID":ident["identity"]["serverInstanceID"],
                "X-Library-ID":ident["identity"]["libraryID"]}
    def disk(c):
        return json.loads((c.directory/"studio.json").read_text())
    def plan(*rules):
        temp=base/"new-rules"
        temp.write_text(json.dumps(rules))
        temp.replace(base/"plan.json")
    def fault(method,path,**kwargs):return dict(method=method,path=path,**kwargs)
    def client(name,address):
        c=Client(base/name)
        p=launch([str(exe),"--verify","--profile",str(c.directory),"--endpoint",address],name)
        c.send("state")
        return c,p
    def sync(c):
        c.send("retry")
        return c.until(lambda r:r["pending"]==0 and r["connection"] in ("已同步","需处理冲突"))
    def start_proxy():
        p=launch([sys.executable,str(ROOT/"Server/contract_proxy.py"),"--port",str(proxyport),"--upstream",one,
                  "--plan",str(base/"plan.json"),"--audit"],"proxy")
        wait_for(lambda:ready(proxy),"proxy ready")
        return p
    print(base,flush=True)
    try:
        one,db=service("original")
        two,empty=service("empty")
        proxyport=port()
        proxy=f"http://127.0.0.1:{proxyport}"
        proxyproc=start_proxy()
        a,pa=client("A",one)
        b,pb=client("B",proxy)
        a.send("pair",code=code(db)); b.send("pair",code=code(db))
        a.send("create"); sync(a); b.until(lambda r:r["snapshot"]["projects"])
        a.send("start",seconds=2,task="并发收工")
        sid=active(a.send("state"))["id"]
        b.until(lambda r:get_session(r,sid))
        stop(proxyproc)
        b.until(lambda r:r["remaining"]==0)
        b.send("finish",id=sid,note="离线唯一文字一")
        b.send("edit",id=sid,note="离线唯一文字二",task="本地任务")
        a.send("finish",id=sid,note="远端唯一文字")
        sync(a)
        assert len(disk(b)["pending"])==2
        stop(pb);b,pb=client("B",proxy)
        assert len(disk(b)["pending"])==2
        proxyproc=start_proxy()
        sync(b)
        issue=next(i for i in b.send("state")["issues"] if i["key"]==sid and not i.get("resolved"))
        assert [op["session"]["note"] for op in issue["operations"]]==["离线唯一文字一","离线唯一文字二"]
        assert issue["remoteSession"]["note"]=="远端唯一文字" and issue["operations"][0]["baseSession"]["phase"]=="running"
        stop(pb);b,pb=client("B",proxy)
        b.send("resolve",id=issue["id"],local=True,note="双方确认的进展")
        sync(b)
        final=a.until(lambda r:get_session(r,sid).get("note")=="双方确认的进展")
        assert len(final["snapshot"]["rewards"])==1
        entries=[e["text"] for e in get_session(final,sid)["entries"]]
        assert all(t in entries for t in ["离线唯一文字一","离线唯一文字二","远端唯一文字"])
        record("并发收工与离线双版本恢复",notes=len(entries),rewards=1)
        stop(proxyproc)
        b.send("start",seconds=2,task="独立离线历史")
        local=active(b.send("state"))["id"]
        a.send("start",seconds=2,task="同一时段另一场")
        remote=active(a.send("state"))["id"]
        a.until(lambda r:r["remaining"]==0)
        a.send("finish",id=remote,note="服务端场次");sync(a)
        b.send("finish",id=local,note="离线整场保留")
        proxyproc=start_proxy();sync(b)
        hist=next(i for i in b.send("state")["issues"] if i["key"]==local)
        assert hist["reason"] in ("overlap_history","active_session") and len(hist["operations"])==2
        b.send("resolve",id=hist["id"],local=False)
        r=b.send("state")
        assert len(r["snapshot"]["rewards"])==2 and not get_session(r,local)
        assert next(i for i in r["issues"] if i["id"]==hist["id"])["operations"][-1]["session"]["note"]=="离线整场保留"
        record("重叠离线场次保留为独立历史",reason=hist["reason"])
        # Independent changes to the same note-bearing entity can be safely rebased using its saved base.
        stop(proxyproc)
        b.send("edit",id=sid,note="双方确认的进展",task="独立任务修改",tags="标签二")
        a.send("edit",id=sid,note="另一端改进展",task="本地任务");sync(a)
        proxyproc=start_proxy();sync(b)
        r=a.until(lambda r:get_session(r,sid).get("task")=="独立任务修改")
        assert get_session(r,sid)["note"]=="另一端改进展"
        record("独立字段基于原版本合并")
        plan(fault("POST","/v1/changes",dropAfter=True))
        b.send("create",name="回执丢失")
        b.until(lambda r:r["faults"]>=1)
        op=disk(b)["pending"][0]["id"]
        state=sync(b)
        assert sum(p["name"]=="回执丢失" for p in state["snapshot"]["projects"])==1
        import sqlite3
        with sqlite3.connect(db) as sql: assert sql.execute("SELECT COUNT(*) FROM applied WHERE id=?",(op,)).fetchone()==(1,)
        record("提交后断开并按原编号重放")
        change="/v1/changes"
        for rule,label in (({"status":401,"reason":"invalid_credential"},"401 保留队列"),
                           ({"status":403,"reason":"device_revoked"},"403 身份恢复保留队列"),
                           ({"status":429,"retryAfter":6},"429 遵守 Retry-After"),
                           ({"status":503},"5xx 有限退避"),
                           ({"malformed":True},"无效 JSON 保留队列"),
                           ({"delay":5.5},"超时后保留并重放")):
            plan(fault("POST",change,**rule))
            b.send("create",name=label)
            if rule.get("status") in (401,403):
                state=b.until(lambda r:r["connection"]=="需要重新配对" and r["pending"]==1)
                b.send("pair",code=code(db))
            else:
                state=b.until(lambda r:r["pending"]==1 and r["faults"]>=1)
                if rule.get("status")==429: assert state["retryIn"]>3
            result=sync(b)
            assert sum(p["name"]==label for p in result["snapshot"]["projects"])==1
            record(label)
        # Permanent error invalidates its chain only. Buffer independent entities offline first.
        stop(proxyproc)
        b.send("create",name="被隔离"); bad=disk(b)["recent"]
        b.send("start",seconds=30,task="依赖新项目")
        child=active(b.send("state"))["id"]
        b.send("finish",id=child,note="仍可恢复")
        b.send("create",name="独立合法项目")
        plan(fault("POST",change,status=400,reason="invalid_change"))
        proxyproc=start_proxy();sync(b)
        r=b.send("state")
        assert any(i["key"]==bad for i in r["issues"]) and any(i["key"]==child and len(i["operations"])==2 for i in r["issues"])
        assert any(p["name"]=="独立合法项目" for p in r["snapshot"]["projects"])
        record("永久错误隔离项目和依赖版本，其他实体继续")
        plan(fault("POST",change,status=403,reason="operation_forbidden"))
        b.send("create",name="永久禁止")
        denied=b.until(lambda r:any(i["reason"]=="operation_forbidden" for i in r["issues"]))
        assert denied["pending"]==0 and denied["connection"]!="需要重新配对"
        record("永久 403 保留输入并隔离操作")
        before=b.send("state")["snapshot"]
        with urlopen(one+"/v1/identity") as response: meta=json.load(response)
        plan(fault("GET","/v1/state",body={**meta,"sessions":[],"projects":[],"rewards":[]}))
        b.send("retry")
        held=b.until(lambda r:r["connection"]=="服务缺少已确认历史")
        assert held["snapshot"]==before
        sync(b)
        record("同一实例意外返回空库时保护历史")
        original_scope=b.send("state")["scope"]
        stop(proxyproc);b.send("create",name="换环境前未传")
        b.send("pair",address=two,code=code(empty),attach=False)
        r=b.send("state")
        assert r["scope"]!=original_scope and not r["snapshot"]["projects"] and not r["pending"]
        proxyproc=start_proxy()
        b.send("restore-space",id=original_scope);sync(b)
        r=a.until(lambda x:any(p["name"]=="换环境前未传" for p in x["snapshot"]["projects"]))
        assert len(r["snapshot"]["sessions"])==2
        record("空库隔离、切回原待传工作集")
        # A delayed response made before a workspace switch must never enter the new store.
        plan(fault("GET","/v1/state",delay=2))
        wait_for(lambda:(base/"plan.json").read_text().strip()=="[]","delayed request consumed")
        b.send("pair",address=two,code=code(empty),attach=False)
        time.sleep(2.3)
        assert not b.send("state")["snapshot"]["projects"]
        record("旧环境迟到响应隔离")
        stop(pa)
        # Test local write failure with a real non-file destination for atomic writes.
        f=b.directory/"studio.json"; preserved=b.directory/"intact-data.json"
        before=b.send("state")["snapshot"]
        f.rename(preserved);f.mkdir()
        try:
            res=b.send("create",name="不能假成功",expect_ok=False)
            assert not res["ok"] and res["snapshot"]==before
        finally:
            f.rmdir();preserved.rename(f)
        record("落盘失败保持原状态")
        # An unpaired workspace lets each write fail in isolation with no background acknowledgement.
        isolated,local_process=client("local-storage-failure",two)
        isolated.send("create")
        def reject(action,**values):
            f=isolated.directory/"studio.json"; copy=f.with_suffix(".bak")
            initial=isolated.send("state")
            f.rename(copy);f.mkdir()
            try:
                after=isolated.send(action,expect_ok=False,**values)
                assert not after["ok"] and initial["snapshot"]==after["snapshot"] and initial["pending"]==after["pending"], action
            finally:
                f.rmdir();copy.rename(f)
        reject("start",task="保留输入",seconds=90)
        isolated.send("start",task="保留输入",seconds=90)
        item=active(isolated.send("state"))["id"]
        reject("pause",id=item)
        isolated.send("pause",id=item)
        reject("finish",id=item,note="仍待补写")
        isolated.send("finish",id=item,note="仍待补写")
        reject("edit",id=item,note="未落盘文字")
        record("开工、暂停、收工和补写落盘失败时保留原状态及队列")
        intact=(isolated.directory/"studio.json").read_bytes()
        stop(local_process)
        broken=base/"damaged"
        broken.mkdir()
        (broken/"studio.json").write_bytes(b'{truncated')
        damaged,damaged_process=client("damaged",two)
        assert not damaged.send("create",expect_ok=False)["ok"] and (broken/"studio.json").read_bytes()==b'{truncated'
        (broken/"restore-input.json").write_bytes(intact)
        recovered=damaged.send("recover")
        assert recovered["snapshot"]==json.loads(intact)["snapshot"] and recovered["pending"]==len(json.loads(intact)["pending"])
        assert any(p.read_bytes()==b'{truncated' for p in broken.glob("before-restore-*.json"))
        record("坏文件保持只读，显式恢复后保全队列和原件")
        stop(damaged_process)
        old=base/"legacy";old.mkdir()
        legacy=json.loads(intact)
        legacy={key:legacy[key] for key in ("snapshot","pending","recent","endpoint")}
        original=json.dumps(legacy).encode()
        (old/"studio.json").write_bytes(original)
        upgraded,legacy_process=client("legacy",two)
        assert disk(upgraded)["schemaVersion"]==2 and next(old.glob("legacy-*.json")).read_bytes()==original
        assert disk(upgraded)["pending"]==legacy["pending"] and disk(upgraded)["snapshot"]==legacy["snapshot"]
        record("旧本机格式升级保全场次、操作编号和原件")
        stop(legacy_process)
        if args.cooldown:
            b.send("restore-space",id=original_scope);sync(b)
            plan(*[fault("POST",change,status=503) for _ in range(5)])
            b.send("create",name="自动冷却恢复")
            operation=disk(b)["pending"][0]["id"]
            start=time.monotonic()
            def read_if(predicate):
                value=b.send("state")
                return value if predicate(value) else None
            held=wait_for(lambda:read_if(lambda r:r["faults"]==5 and r["connection"]=="服务冷却中"),"five failed writes",85)
            assert held["pending"]==1 and held["retryIn"]>285
            started_probe=time.monotonic()
            print("Observed five consecutive failures; waiting for automatic probe",flush=True)
            while time.monotonic()-started_probe<325:
                time.sleep(5)
                resumed=b.send("state")
                if not resumed["pending"]:break
            assert resumed["pending"]==0 and resumed["faults"]==0
            with sqlite3.connect(db) as sql: assert sql.execute("SELECT COUNT(*) FROM applied WHERE id=?",(operation,)).fetchone()==(1,)
            record("连续五次失败后冷却，同网络无需操作自动重放",cooldown_seconds=round(time.monotonic()-started_probe,2),elapsed_seconds=round(time.monotonic()-start,2))
        auth=token(one,db)
        req=Request(one+"/v1/state",headers=auth)
        with urlopen(req) as response: assert len(json.load(response)["rewards"])==2
        print("PASS all",len(results),flush=True)
    finally:
        for process in reversed(processes):stop(process)


if __name__=="__main__":
    main()
