#!/usr/bin/env python3
"""Single-user local sync service for 时景. Requires only Python's standard library."""
import argparse
import json
import math
import os
import ssl
import tempfile
import time
import uuid
import sqlite3
from contextlib import closing
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

if __package__:
    from . import storage
    from .config import load_config
else:
    import storage
    from config import load_config

SCHEMA = storage.SCHEMA
ACTIVE = {"running", "paused"}
TERMINAL = {"completed", "early"}


def snapshot(db):
    return {
        "projects": [json.loads(r[0]) for r in db.execute("SELECT body FROM projects ORDER BY rowid")],
        "sessions": [json.loads(r[0]) for r in db.execute("SELECT body FROM sessions ORDER BY rowid")],
        "rewards": [dict(sessionID=r[0], projectID=r[1]) for r in db.execute("SELECT sessionID,projectID FROM rewards")],
    }


def require(ok, message):
    if not ok:
        raise ValueError(message)


def timestamp(value):
    return type(value) in (int, float) and math.isfinite(value)


COATS = {"honey", "smoke", "calico"}
THEMES = {"daylight", "dusk", "night"}


def validate_project(db, item):
    require(all(isinstance(item[k], str) and item[k].strip() for k in ("name", "cat"))
            and item["coat"] in COATS, "invalid project")
    preset = item.get("preset")
    if preset is not None:
        require(isinstance(preset, dict), "invalid project preset")
        seconds = preset.get("seconds")
        require(seconds is None or type(seconds) is int and 1 <= seconds <= 86400, "invalid preset duration")
        require(preset.get("theme") is None or preset["theme"] in THEMES, "invalid theme")
        for k in ("motion","sound"):
            require(preset.get(k) is None or isinstance(preset[k],bool), "invalid preference")
    for key in ("continuationSessionID","pinnedSessionID"):
        if item.get(key) is None:
            continue
        require(isinstance(item[key], str), "invalid session reference")
        row = db.execute("SELECT body FROM sessions WHERE id=?", (item[key],)).fetchone()
        session = json.loads(row[0]) if row else None
        phases = {"completed"} if key == "pinnedSessionID" else TERMINAL
        require(session and session["projectID"] == item["id"] and session["phase"] in phases,
                "session reference unavailable or belongs to another project")


def validate_session(item, old):
    phase = item["phase"]
    require(phase in ACTIVE | TERMINAL and type(item["duration"]) is int and
            1 <= item["duration"] <= 86400, "invalid phase or duration")
    require(isinstance(item["task"], str) and isinstance(item["note"], str)
            and isinstance(item["tags"], list) and all(isinstance(t, str) for t in item["tags"]), "invalid metadata")
    require(item.get("countUp") is None or (item["countUp"] is True and item["duration"] == 86400),
            "invalid count-up limit")
    require(item.get("outcome") is None or (phase in TERMINAL and
            item["outcome"] in ("done", "progress", "interrupted")), "invalid task outcome")
    require(item.get("nextStep") is None or isinstance(item["nextStep"],str), "invalid next step")
    entries = item.get("entries")
    require(entries is None or isinstance(entries,list), "invalid progress entries")
    seen_ids = set()
    for entry in entries or []:
        require(isinstance(entry,dict) and isinstance(entry["id"],str) and entry["id"] and
                entry["id"] not in seen_ids and isinstance(entry["text"],str) and timestamp(entry["created"]),
                "invalid or repeated progress entry")
        seen_ids.add(entry["id"])
    if old:
        confirmed = old.get("entries") or []
        require((entries or [])[:len(confirmed)] == confirmed, "confirmed progress entry changed")
    scene = item.get("scene")
    if scene is not None:
        require(isinstance(scene,dict) and all(isinstance(scene[k],str) for k in ("projectName","cat"))
                and scene["theme"] in THEMES and scene["coat"] in COATS
                and all(type(scene[k]) is int and scene[k]>=0 for k in ("projectRevision","personalRevision","previousPhotos")),
                "invalid scene snapshot")
    start = item["started"]
    require(timestamp(start) and isinstance(item["pauses"], list), "invalid timer")
    cursor, idle = start, 0
    for index, interval in enumerate(item["pauses"]):
        left, right = interval["start"], interval.get("end")
        require(timestamp(left) and left >= cursor, "invalid pause start")
        if right is None:
            require(index == len(item["pauses"]) - 1 and phase == "paused", "unexpected open pause")
            cursor = left
        else:
            require(timestamp(right) and right >= left, "invalid pause end")
            cursor, idle = right, idle + right - left
    ended = item.get("ended")
    if phase == "paused":
        require(item["pauses"] and item["pauses"][-1].get("end") is None, "missing open pause")
    if phase in ACTIVE:
        require(ended is None, "active session has end")
    else:
        require(timestamp(ended) and ended >= cursor, "invalid end")
        work = ended - start - idle
        require(work >= -0.0001 and work <= item["duration"] + 0.0001, "invalid elapsed time")
        if phase == "completed":
            require(abs(work - item["duration"]) < 0.0001, "timer has not expired")
        else:
            require(work < item["duration"], "timer already expired")
    exclusions = item.get("exclusions", [])
    require(isinstance(exclusions, list), "invalid credited intervals")
    cursor = start
    for interval in exclusions:
        require(isinstance(interval, dict), "invalid exclusion")
        left, right = interval.get("start"), interval.get("end")
        require(timestamp(left) and timestamp(right) and cursor <= left < right and
                right <= (ended if ended is not None else start + item["duration"] + idle),
                "invalid excluded interval")
        require(all(p["start"] >= right or (p.get("end") is not None and p["end"] <= left)
                    for p in item["pauses"]), "exclusion overlaps pause")
        cursor = right
    if old:
        confirmed = old.get("exclusions", [])
        require(exclusions[:len(confirmed)] == confirmed, "confirmed exclusion changed")
    photo = item.get("scenePhoto")
    require(not photo or phase == "completed", "scene photo requires completion")
    if old and old.get("scenePhoto") is not None:
        require(photo == old["scenePhoto"], "historical scene photo cannot change")
    if old is None:
        require(phase == "running" and not item["pauses"], "start first")
        return
    for key in ("started", "duration", "projectID", "scene", "presetVersion", "countUp"):
        require(item.get(key) == old.get(key), "immutable session field")
    previous = old["pauses"]
    pauses = item["pauses"]
    was = old["phase"]
    if was == "running":
        if phase == "paused":
            require(len(pauses) == len(previous) + 1 and pauses[:-1] == previous,
                    "pause must extend confirmed history")
            active_before = pauses[-1]["start"] - start - sum(p["end"] - p["start"] for p in previous)
            require(active_before < item["duration"], "cannot pause an expired session")
        else:
            require(pauses == previous, "confirmed pause history changed")
    elif was == "paused":
        if phase == "paused":
            require(pauses == previous, "confirmed pause history changed")
        else:
            require(len(pauses) == len(previous) and pauses[:-1] == previous[:-1]
                    and pauses[-1]["start"] == previous[-1]["start"] and pauses[-1].get("end") is not None,
                    "only the current pause can close")
            if phase in TERMINAL:
                require(pauses[-1]["end"] == ended, "finishing while paused must close at end")
    if old["phase"] in TERMINAL:
        require(all(item.get(k) == old.get(k) for k in ("phase", "ended", "pauses")), "session already ended")


def apply_change(db, change):
    op_id = change["id"]
    require(isinstance(op_id, str) and op_id, "missing operation id")
    # Merge bases describe the caller's read context. They do not change the written entity
    # (older journal entries predate these keys).
    semantic = {key:value for key,value in change.items() if key not in ("baseProject","baseSession","baseVersion")}
    body = json.dumps(semantic, sort_keys=True, separators=(",", ":"), allow_nan=False)
    prior = db.execute("SELECT body FROM applied WHERE id=?", (op_id,)).fetchone()
    if prior:
        return (200, None) if prior[0] == body else (409, "operation_reuse")
    project, session = change.get("project"), change.get("session")
    require((project is None) != (session is None), "send one entity")
    table, item = ("projects", project) if project is not None else ("sessions", session)
    key, version = item["id"], item["version"]
    require(isinstance(key, str) and key and type(version) is int and version > 0, "invalid id or version")
    existing = db.execute(f"SELECT body FROM {table} WHERE id=?", (key,)).fetchone()
    old = json.loads(existing[0]) if existing else None
    if version != (old["version"] if old else 0) + 1:
        return 409, "version_conflict"
    if project is not None:
        validate_project(db,item)
    else:
        require(db.execute("SELECT 1 FROM projects WHERE id=?", (item["projectID"],)).fetchone(), "unknown project")
        require(item["projectID"] != "__personal_defaults__", "select a project first")
        if not old and db.execute("SELECT 1 FROM sessions WHERE json_extract(body,'$.phase') IN ('running','paused')").fetchone():
            return 409, "active_session"
        if not old and db.execute("SELECT 1 FROM sessions WHERE json_extract(body,'$.ended') > ? LIMIT 1",
                                  (item["started"],)).fetchone():
            return 409, "overlap_history"
        validate_session(item, old)
        for field in ("scenePhoto", "attachment"):
            digest = item.get(field)
            if digest is not None:
                require(isinstance(digest, str) and storage.DIGEST.fullmatch(digest), "invalid file hash")
                require(db.execute("SELECT 1 FROM blobs WHERE digest=?", (digest,)).fetchone(), "upload file before committing its reference")
    db.execute(f"INSERT OR REPLACE INTO {table}(id,body) VALUES (?,?)", (key, json.dumps(item)))
    if session and item["phase"] == "completed":
        db.execute("INSERT OR IGNORE INTO rewards VALUES (?,?)", (key, item["projectID"]))
    db.execute("INSERT INTO applied VALUES (?,?)", (op_id, body))
    storage.set_meta(db,"stateRevision",uuid.uuid4().hex)
    return 200, None


def apply(db, change):
    """Compatibility entry point for direct database clients."""
    return apply_change(db, change)[0]


class ApiError(Exception):
    def __init__(self, status, reason):
        self.status, self.reason = status, reason


class Handler(BaseHTTPRequestHandler):
    server_version = 'Shijing/2'

    def setup(self):
        super().setup()
        self.connection.settimeout(15)

    def reply(self, status, result, kind='application/json; charset=utf-8', extra=None):
        payload = result if isinstance(result, bytes) else json.dumps(result, ensure_ascii=False, separators=(',',':')).encode()
        self.send_response(status)
        self.send_header('Content-Type',kind)
        self.send_header('Content-Length',str(len(payload)))
        self.send_header('Cache-Control','no-store')
        for k,v in (extra or {}).items():
            self.send_header(k,v)
        self.end_headers()
        self.wfile.write(payload)

    def body(self, limit):
        try:
            size = int(self.headers.get('Content-Length','-1'))
        except ValueError:
            raise ApiError(400, 'invalid_size')
        if not 0 < size <= limit:
            raise ApiError(413 if size > limit else 400, 'invalid_size')
        data = self.rfile.read(size)
        if len(data) != size:
            raise ApiError(400, 'incomplete_body')
        return data

    def authorized(self, db, ids, write):
        bearer = self.headers.get('Authorization','')
        if not bearer.startswith('Bearer ') or not bearer[7:]:
            raise ApiError(401, 'invalid_credential')
        device = db.execute('SELECT revoked FROM devices WHERE digest=?',(storage.secret_hash(bearer[7:]),)).fetchone()
        if device is None:
            raise ApiError(401, 'invalid_credential')
        if device[0]:
            raise ApiError(403, 'device_revoked')
        if self.headers.get('X-Library-ID') != ids['libraryID'] or self.headers.get('X-Instance-ID') != ids['serverInstanceID']:
            raise ApiError(409, 'identity_mismatch')
        if write and storage.metadata(db)['readOnly']=='1':
            raise ApiError(403, 'read_only')

    def serve(self):
        method, path = self.command, self.path
        if method=='GET' and path=='/health/live':
            return self.reply(200,{'live':True})
        if method=='GET' and path=='/health/ready':
            try:
                with closing(sqlite3.connect(f'{self.server.dbpath.as_uri()}?mode=rw',uri=True,timeout=2)) as db:
                    db.execute('BEGIN IMMEDIATE')
                    storage.identity(db)
                    if db.execute('PRAGMA user_version').fetchone()[0] != storage.SCHEMA_VERSION:
                        raise ApiError(503,'schema_unavailable')
                    db.execute('SELECT id FROM devices LIMIT 1').fetchone()
                    db.execute("INSERT OR REPLACE INTO metadata VALUES ('healthProbe','1')")
                    db.rollback()
                with tempfile.TemporaryFile(dir=self.server.blobs) as check:
                    check.write(b'health')
                    check.flush()
                    os.fsync(check.fileno())
            except (OSError,sqlite3.Error,KeyError):
                raise ApiError(503,'storage_unavailable')
            return self.reply(200,{'ready':True,'schemaVersion':storage.SCHEMA_VERSION})
        file_route = path.startswith('/v1/files/') and storage.DIGEST.fullmatch(path[10:]) is not None
        if (method,path) not in (('GET','/v1/identity'),('POST','/v1/pair'),('GET','/v1/state'),('POST','/v1/changes')) and not (file_route and method in ('PUT','GET')):
            raise ApiError(404,'unknown_path')
        # Read the body before acquiring the SQLite transaction. The token and
        # workspace are rechecked inside the same transaction as every state change.
        if method in ('PUT','POST') and path != '/v1/pair':
            with closing(sqlite3.connect(f'{self.server.dbpath.as_uri()}?mode=ro',uri=True)) as precheck:
                self.authorized(precheck, storage.identity(precheck), True)
        limit = storage.MAX_FILE if file_route else (4096 if path=='/v1/pair' else 2_000_000)
        data = self.body(limit) if method!='GET' else None
        extra = {}
        with closing(sqlite3.connect(f'{self.server.dbpath.as_uri()}?mode=rw',uri=True,timeout=8)) as db, db:
            db.execute('BEGIN' if method=='GET' else 'BEGIN IMMEDIATE')
            ids = storage.identity(db)
            base = {'identity':ids,'serverTime':time.time(),'schemaVersion':storage.SCHEMA_VERSION}
            if path=='/v1/identity':
                status,result = 200,base
            elif path=='/v1/pair':
                if storage.metadata(db)['readOnly']=='1':
                    raise ApiError(403,'read_only')
                request = json.loads(data)
                paired = storage.pair(db,request['code'],request.get('deviceName') or '设备')
                if not paired:
                    raise ApiError(401,'invalid_pair_code')
                status,result = 200, {**base, **paired}
            else:
                self.authorized(db, ids, method != 'GET')
                if file_route:
                    digest = path[10:]
                    if method == 'PUT':
                        storage.save_blob(db,self.server.blobs,digest,data)
                        status,result = 200, {**base,'sha256':digest,'size':len(data)}
                    else:
                        blob = self.server.blobs / digest
                        row=db.execute('SELECT size FROM blobs WHERE digest=?',(digest,)).fetchone()
                        if not row or not blob.is_file():
                            raise ApiError(404,'file_missing')
                        result = blob.read_bytes()
                        if len(result)!=row[0] or storage.hashlib.sha256(result).hexdigest()!=digest:
                            raise ApiError(503,'file_corrupt')
                        status = 200
                else:
                    status,reason = 200,None
                    if method=='POST':
                        change=json.loads(data)
                        status,reason=apply_change(db,change)
                        if status==200:
                            base.update(ackID=change['id'], ackVersion=(change.get('session') or change['project'])['version'])
                        else:
                            base['reason']=reason
                    revision = db.execute("SELECT value FROM metadata WHERE key='stateRevision'").fetchone()[0]
                    etag = '"' + revision + '"'
                    extra = {'ETag':etag,'X-Instance-ID':ids['serverInstanceID'],'X-Library-ID':ids['libraryID'],
                             'X-Server-Time':str(base['serverTime'])}
                    if method=='GET' and self.headers.get('If-None-Match') == etag:
                        status,result = 304,b''
                    else:
                        result = {**snapshot(db), **base}
        self.reply(status,result,'application/octet-stream' if isinstance(result,bytes) else 'application/json; charset=utf-8',extra)

    def handle_request(self):
        try:
            self.serve()
        except ApiError as error:
            self.reply(error.status, {'reason':error.reason})
        except (ValueError,KeyError,TypeError,AttributeError,IndexError,OverflowError) as error:
            self.reply(400,{'reason':'invalid_change','error':str(error)})
        except (BrokenPipeError,ConnectionResetError,TimeoutError):
            pass
        except (sqlite3.Error,OSError):
            self.reply(503,{'reason':'storage_unavailable'})

    do_GET = do_POST = do_PUT = handle_request

    def log_message(self, fmt, *args):
        if self.server.verbose:
            super().log_message(fmt,*args)


def make_server(path, host='127.0.0.1', port=8743, config=None, verbose=False):
    cfg=config or {}
    storage.init_db(path,cfg.get('APP_ENV'),cfg.get('ACCOUNT_ID'),cfg.get('LIBRARY_ID'),cfg.get('INSTANCE_ID'))
    server=ThreadingHTTPServer((host,port),Handler)
    server.dbpath=Path(path).resolve()
    server.blobs=storage.blob_dir(server.dbpath)
    server.verbose=verbose
    try:
        if cfg.get('TLS_CERT'):
            ctx=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            ctx.minimum_version=ssl.TLSVersion.TLSv1_2
            ctx.load_cert_chain(cfg['TLS_CERT'],cfg['TLS_KEY'])
            server.socket=ctx.wrap_socket(server.socket,server_side=True)
    except Exception:
        server.server_close()
        raise
    return server


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--config',type=Path)
    parser.add_argument('--host')
    parser.add_argument('--port',type=int)
    parser.add_argument('--db',type=Path)
    parser.add_argument('--verbose',action='store_true')
    args=parser.parse_args()
    try:
        cfg=load_config(args.config)
        if cfg['APP_ENV']=='production' and (args.db or args.port or args.host):
            raise ValueError('put production listener and storage settings in its profile')
        db=args.db or cfg['DATA_DIR']/'studio.sqlite3'
        with make_server(db,args.host or cfg['BIND_HOST'],args.port or cfg['PORT'],cfg,args.verbose) as server:
            print(f"时景同步服务 {server.server_address}  ·  {db}",flush=True)
            try:
                server.serve_forever()
            except KeyboardInterrupt:
                pass
    except (ValueError,OSError,sqlite3.Error) as err:
        parser.exit(2,f'启动失败：{err}\n')


if __name__=='__main__':
    main()
