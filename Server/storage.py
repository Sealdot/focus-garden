"""SQLite workspace schema, migration, pairing and immutable file storage."""
import fcntl
import hashlib
import os
import re
import secrets
import sqlite3
import tempfile
import time
import uuid
from contextlib import closing
from pathlib import Path

SCHEMA_VERSION = 2
LEGACY_SCHEMA = """
CREATE TABLE IF NOT EXISTS projects (id TEXT PRIMARY KEY, body TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS sessions (id TEXT PRIMARY KEY, body TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS rewards (sessionID TEXT PRIMARY KEY, projectID TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS applied (id TEXT PRIMARY KEY, body TEXT NOT NULL);
"""
SCHEMA = LEGACY_SCHEMA + """
CREATE TABLE IF NOT EXISTS metadata (key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS pairing (digest TEXT PRIMARY KEY, expires REAL NOT NULL);
CREATE TABLE IF NOT EXISTS devices (id TEXT PRIMARY KEY, name TEXT NOT NULL, digest TEXT UNIQUE NOT NULL,
                                    created REAL NOT NULL, revoked INTEGER NOT NULL DEFAULT 0);
CREATE TABLE IF NOT EXISTS blobs (digest TEXT PRIMARY KEY, size INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS session_state ON sessions(json_extract(body,'$.phase'));
CREATE INDEX IF NOT EXISTS session_end ON sessions(json_extract(body,'$.ended'));
"""
DEFAULT_DB = Path.home() / 'Library/Application Support/ShijingServer/studio.sqlite3'
IDENTITY_KEYS = ('environment','accountID','libraryID','serverInstanceID')
DIGEST = re.compile(r'[0-9a-f]{64}\Z')
MAX_FILE = 16 * 1024 * 1024


def set_meta(db, key, val):
    db.execute("INSERT OR REPLACE INTO metadata VALUES (?,?)", (key, val))


def metadata(db):
    return dict(db.execute("SELECT key,value FROM metadata"))


def identity(db):
    meta = metadata(db)
    return {k: meta[k] for k in IDENTITY_KEYS}


def blob_dir(path):
    return Path(str(path) + '.files')


def init_db(path, env=None, account=None, library=None, instance=None):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    with open(str(path) + '.init.lock','a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        with closing(sqlite3.connect(path, timeout=15)) as db:
            version = db.execute('PRAGMA user_version').fetchone()[0]
            if version not in (0,1,2):
                raise ValueError(f'Unsupported database schema {version}')
            tables = {r[0] for r in db.execute("SELECT name FROM sqlite_master WHERE type='table'")}
            if version < 2 and tables:
                if env == 'production':
                    raise ValueError('migrate the legacy database locally, then cut over its verified archive')
                if not {'projects','sessions','rewards','applied'} <= tables:
                    raise ValueError('Not a Shijing database; preserve this file and choose another path')
                dest = Path(str(path) + '.pre-v2.sqlite3')
                if not dest.exists():
                    with tempfile.TemporaryDirectory(dir=path.parent) as tmp:
                        cp = Path(tmp)/'pre.sqlite3'
                        with closing(sqlite3.connect(cp)) as old:
                            db.backup(old)
                            if old.execute('PRAGMA integrity_check').fetchone()[0] != 'ok':
                                raise ValueError('Failed to verify original database')
                        os.chmod(cp, 0o600)
                        os.link(cp, dest)
            if version < 2:
                db.execute('PRAGMA journal_mode=WAL')
                db.executescript('BEGIN IMMEDIATE;\n' + SCHEMA)
                for k,v in zip(IDENTITY_KEYS, (env or 'local',account or 'owner',library or str(uuid.uuid4()),instance or str(uuid.uuid4()))):
                    db.execute('INSERT OR IGNORE INTO metadata VALUES (?,?)',(k,v))
                db.execute("INSERT OR IGNORE INTO metadata VALUES ('readOnly','0')")
                db.execute('PRAGMA user_version=2')
                db.commit()
            ids = identity(db)
            for k,v in zip(IDENTITY_KEYS,(env,account,library,instance)):
                if v and ids[k] != v:
                    raise ValueError(f'Configured {k} does not match stored workspace')
            db.execute("INSERT OR IGNORE INTO metadata(key,value) VALUES ('stateRevision',?)",(uuid.uuid4().hex,))
            db.commit()
            os.chmod(path, 0o600)
            blob_dir(path).mkdir(mode=0o700, exist_ok=True)
            return ids


def secret_hash(secret):
    return hashlib.sha256(secret.encode()).hexdigest()


def new_code(db, ttl=600):
    code = secrets.token_urlsafe(18)
    db.execute('DELETE FROM pairing WHERE expires <= ?', (time.time(),))
    db.execute('INSERT INTO pairing VALUES (?,?)', (secret_hash(code),time.time()+ttl))
    return code


def pair(db, code, name):
    if not isinstance(code, str) or not isinstance(name, str) or len(name) > 128:
        raise ValueError('invalid pairing data')
    taken = db.execute('DELETE FROM pairing WHERE digest=? AND expires>?',(secret_hash(code),time.time()))
    if not taken.rowcount:
        return None
    device, token = str(uuid.uuid4()), secrets.token_urlsafe(32)
    db.execute('INSERT INTO devices(id,name,digest,created) VALUES (?,?,?,?)',
               (device,name[:128],secret_hash(token),time.time()))
    return dict(deviceID=device, token=token)


def save_blob(db, folder, digest, data):
    if not DIGEST.fullmatch(digest) or hashlib.sha256(data).hexdigest() != digest:
        raise ValueError('file digest mismatch')
    # A file is published before its reference. Failed transactions may leave an
    # unreferenced inode, never a committed pointer to a half-written file.
    fd, name = tempfile.mkstemp(dir=folder, prefix='.upload-')
    try:
        with os.fdopen(fd,'wb') as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        os.replace(name, folder / digest)
        dirfd = os.open(folder, os.O_RDONLY)
        try:
            os.fsync(dirfd)
        finally:
            os.close(dirfd)
        db.execute('INSERT OR IGNORE INTO blobs VALUES (?,?)',(digest,len(data)))
    finally:
        if os.path.exists(name):
            os.unlink(name)


def file_hash(path):
    h = hashlib.sha256()
    with path.open('rb') as f:
        for chunk in iter(lambda:f.read(262144),b''):
            h.update(chunk)
    return h.hexdigest()
