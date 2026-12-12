"""Verified archives. Existing destination directories are never replaced."""
import json
import os
import shutil
import sqlite3
import stat
import tempfile
from contextlib import closing, nullcontext
from pathlib import Path
import hashlib
import time
import re
import uuid
import fcntl
from functools import wraps

if __package__:
    from . import storage
else:
    import storage


def database_check(db, files):
    if db.execute('PRAGMA integrity_check').fetchone() != ('ok',):
        raise ValueError('SQLite integrity check failed')
    counts = {table:db.execute(f'SELECT count(*) FROM {table}').fetchone()[0]
              for table in ('projects','sessions','rewards','applied','blobs','devices')}
    bad_ref = db.execute("""
        SELECT id FROM sessions WHERE json_extract(body,'$.projectID') NOT IN (SELECT id FROM projects)
        UNION ALL SELECT r.sessionID FROM rewards r LEFT JOIN sessions s ON s.id=r.sessionID
        WHERE s.id IS NULL OR json_extract(s.body,'$.phase')!='completed' OR json_extract(s.body,'$.projectID')!=r.projectID
        UNION ALL SELECT s.id FROM sessions s LEFT JOIN rewards r ON r.sessionID=s.id
        WHERE json_extract(s.body,'$.phase')='completed' AND r.sessionID IS NULL LIMIT 1
    """).fetchone()
    if bad_ref:
        raise ValueError('broken project/session/reward relation')
    for field,phases in [('pinnedSessionID',('completed',)),('continuationSessionID',('completed','early'))]:
        placeholders=','.join('?' for _ in phases)
        query=f"""SELECT p.id FROM projects p LEFT JOIN sessions s ON s.id=json_extract(p.body,'$.{field}')
                  WHERE json_extract(p.body,'$.{field}') IS NOT NULL AND (s.id IS NULL OR
                  json_extract(s.body,'$.projectID')!=p.id OR json_extract(s.body,'$.phase') NOT IN ({placeholders})) LIMIT 1"""
        if db.execute(query,phases).fetchone():
            raise ValueError(f'broken project {field} reference')
    for field in ('attachment','scenePhoto'):
        for table,prefix in [('sessions','$.'),('applied','$.session.')]:
            ref=f"json_extract(s.body,'{prefix}{field}')"
            if db.execute(f"SELECT s.id FROM {table} s LEFT JOIN blobs b ON {ref}=b.digest "
                          f"WHERE {ref} IS NOT NULL AND b.digest IS NULL LIMIT 1").fetchone():
                raise ValueError(f'broken {field} reference in {table}')
    for digest,size in db.execute('SELECT digest,size FROM blobs'):
        file = files / digest
        if not storage.DIGEST.fullmatch(digest) or file.is_symlink() or not file.is_file() or file.stat().st_size != size or storage.file_hash(file)!=digest:
            raise ValueError('missing or corrupt immutable file')
    return counts


def inventory(folder):
    out={}
    for entry in sorted(folder.rglob('*')):
        if entry.is_symlink():
            raise ValueError('symlinks cannot be included in archives')
        if entry.is_file() and entry != folder / 'manifest.json':
            out[entry.relative_to(folder).as_posix()] = storage.file_hash(entry)
    return out


_HASH = r'[0-9a-f]{64}'
_SPACE = r'[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}'
_CLIENT_DIR = re.compile(rf'workspaces|files(?:/{_SPACE})?')
_CLIENT_FILE = re.compile(rf'studio\.json|(?:legacy|unreadable|before-restore)-{_HASH}\.json|'
                          rf'workspaces/{_HASH}\.json|files/{_SPACE}/{_HASH}')


def client_inventory(source, destination=None):
    """Read only business files, without following links; optionally copy those same bytes."""
    hashes = {}
    def fail(error):
        raise error
    root = os.open(source, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        for path, dirs, names, fd in os.fwalk('.', dir_fd=root, onerror=fail):
            parent = Path(path)
            for name in dirs + names:
                mode = os.stat(name, dir_fd=fd, follow_symlinks=False).st_mode
                if stat.S_ISLNK(mode):
                    raise ValueError('symlinks cannot be included in client archives')
                relative = (parent / name).as_posix()
                if _CLIENT_FILE.fullmatch(relative) and not stat.S_ISREG(mode):
                    raise ValueError('client business data must be regular files')
                if _CLIENT_DIR.fullmatch(relative) and not stat.S_ISDIR(mode):
                    raise ValueError('client business directory is not readable')
            dirs[:] = [d for d in dirs if _CLIENT_DIR.fullmatch((parent / d).as_posix())]
            for name in names:
                relative = (parent / name).as_posix()
                if not _CLIENT_FILE.fullmatch(relative):
                    continue
                digest = hashlib.sha256()
                flags = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
                with os.fdopen(os.open(name, flags, dir_fd=fd), 'rb') as src:
                    if not stat.S_ISREG(os.fstat(src.fileno()).st_mode):
                        raise ValueError('client business data must be regular files')
                    if destination is not None:
                        target = destination / relative
                        target.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
                    with (target.open('xb') if destination is not None else nullcontext()) as out:
                        if out is not None:
                            os.fchmod(out.fileno(), 0o600)
                        for data in iter(lambda: src.read(1024 * 1024), b''):
                            digest.update(data)
                            if out is not None:
                                out.write(data)
                hashes[relative] = digest.hexdigest()
                if relative.startswith('files/') and hashes[relative] != name:
                    raise ValueError('client original image checksum mismatch')
    finally:
        os.close(root)
    return hashes


def fingerprint(db):
    h=hashlib.sha256()
    for table in ('projects','sessions','rewards','applied','blobs','devices'):
        for row in db.execute(f'SELECT * FROM {table} ORDER BY 1'):
            h.update(json.dumps([table,row],sort_keys=True,separators=(',',':')).encode()+b'\n')
    return h.hexdigest()


def check_archive(source):
    if source.is_symlink():
        raise ValueError('archive directory cannot be a symlink')
    manifest = json.loads((source/'manifest.json').read_text())
    if manifest['formatVersion']!=1 or inventory(source)!=manifest['files']:
        raise ValueError('archive checksum mismatch')
    path=source/'studio.sqlite3'
    # immutable avoids writing -shm/-wal into a portable backup.
    with closing(sqlite3.connect(path.resolve().as_uri()+'?immutable=1',uri=True)) as db:
        if database_check(db,storage.blob_dir(path))!=manifest['counts'] or storage.identity(db)!=manifest['identity']:
            raise ValueError('archive identity/count mismatch')
        if fingerprint(db)!=manifest['recordsSHA256']:
            raise ValueError('archive records checksum mismatch')
    return manifest


def new_target(destination):
    if destination.exists() or destination.is_symlink():
        raise ValueError('destination must be a new path')
    destination.parent.mkdir(parents=True,exist_ok=True)
    return tempfile.TemporaryDirectory(dir=destination.parent,prefix='.shijing-copy-')


def backup(path, destination, clients=()):
    destination=destination.resolve()
    with new_target(destination) as tmp:
        staging=Path(tmp)/'backup'
        staging.mkdir(mode=0o700)
        destdb=staging/'studio.sqlite3'
        outfiles=storage.blob_dir(destdb)
        outfiles.mkdir(mode=0o700)
        sourcefiles=storage.blob_dir(path)
        if sourcefiles.is_symlink():
            raise ValueError('server file directory cannot be a symlink')
        with closing(sqlite3.connect(path.resolve().as_uri()+'?mode=ro',uri=True)) as source, closing(sqlite3.connect(destdb)) as copy:
            source.backup(copy)
            copy.execute('PRAGMA journal_mode=DELETE')
            os.chmod(destdb,0o600)
            for digest, in copy.execute('SELECT digest FROM blobs'):
                if not storage.DIGEST.fullmatch(digest):
                    raise ValueError('invalid digest in database')
                shutil.copy2(sourcefiles/digest,outfiles/digest,follow_symlinks=False)
            counts=database_check(copy,outfiles)
            ids=storage.identity(copy)
            records=fingerprint(copy)
        for label,raw in clients:
            src=Path(raw)
            if not re.fullmatch(r'[a-zA-Z0-9_-]{1,64}',label) or src.is_symlink() or not src.is_dir():
                raise ValueError('invalid client label or path')
            if src.resolve()==destination or src.resolve() in staging.parents:
                raise ValueError('archive must be outside client directory')
            target=staging/'clients'/label
            target.mkdir(mode=0o700, parents=True)
            copied=client_inventory(src,target)
            if not copied:
                raise ValueError('no client business files found in selected directory')
            if inventory(target)!=copied or client_inventory(src)!=copied:
                raise ValueError('client files changed during backup; close its app and retry')
        manifest=dict(formatVersion=1, identity=ids, counts=counts, recordsSHA256=records, files=inventory(staging))
        (staging/'manifest.json').write_text(json.dumps(manifest,indent=2,sort_keys=True))
        check_archive(staging)
        staging.rename(destination)
        return counts


def restore(source, destination, new_instance=False, environment=None):
    manifest=check_archive(source)
    with new_target(destination) as tmp:
        staging=Path(tmp)/'restore'
        # Old archives may contain complete client directories, including test credentials.
        # Validate the original manifest above, then restore only the currently supported data.
        shutil.copytree(source,staging,symlinks=True,
                        ignore=lambda path, names: ['clients'] if Path(path)==source else [])
        files={name: value for name,value in manifest['files'].items() if not name.startswith('clients/')}
        if (source/'clients').is_dir():
            for client in (source/'clients').iterdir():
                if not client.is_dir() or client.is_symlink():
                    raise ValueError('invalid client archive directory')
                for name,value in client_inventory(client,staging/'clients'/client.name).items():
                    member='clients/'+client.name+'/'+name
                    if manifest['files'].get(member)!=value:
                        raise ValueError('client archive checksum mismatch')
                    files[member]=value
        expected={name for name in manifest['files'] if name.startswith('clients/')
                  and len(name.split('/',2))==3 and _CLIENT_FILE.fullmatch(name.split('/',2)[2])}
        if not expected.issubset(files):
            raise ValueError('missing client business file in archive')
        (staging/'manifest.json').write_text(json.dumps({**manifest,'files':files}))
        check_archive(staging)
        (staging/'manifest.json').unlink()
        path=staging/'studio.sqlite3'
        with closing(sqlite3.connect(path)) as db, db:
            storage.set_meta(db,'readOnly','1')
            if new_instance:
                storage.set_meta(db,'serverInstanceID',str(uuid.uuid4()))
            if environment:
                storage.set_meta(db,'environment',environment)
            db.execute('DELETE FROM pairing')
            db.execute("DELETE FROM metadata WHERE key IN ('migrationTarget','migrationSource','migrationBaseline')")
            storage.set_meta(db,'restoredFingerprint',manifest['recordsSHA256'])
        staging.rename(destination)
    return manifest['counts']


def writable(path, value):
    with closing(sqlite3.connect(path)) as db, db:
        db.execute('BEGIN IMMEDIATE')
        meta=storage.metadata(db)
        if value and meta.get('restoredFingerprint') and not meta.get('migrationSource'):
            raise ValueError('restored data is an inspection copy; activate-restored must fence the previous writer first')
        if value and meta.get('migrationTarget'):
            raise ValueError('source fenced by migration; rollback or reverse-migrate')
        storage.set_meta(db,'readOnly','0' if value else '1')


def serialized_cutover(operation):
    @wraps(operation)
    def run(source, *args, **kwargs):
        # Release on process exit. In particular, recovery must not reopen a source
        # while another process is still publishing its destination.
        with open(str(source.resolve())+'.cutover.lock','a') as lock:
            fcntl.flock(lock,fcntl.LOCK_EX)
            return operation(source,*args,**kwargs)
    return run


@serialized_cutover
def migrate(source, destination, archive, clients, new_instance=False, environment=None):
    # Refuse reused destinations before changing source writability.
    if destination.exists() or archive.exists() or destination.resolve() == archive.resolve():
        raise ValueError('require distinct new archive and destination paths')
    with closing(sqlite3.connect(source)) as db,db:
        db.execute('BEGIN IMMEDIATE')
        meta=storage.metadata(db)
        if meta.get('migrationTarget') or meta['readOnly']=='1':
            raise ValueError('migration requires the active source; archived copies remain read-only')
        storage.set_meta(db,'readOnly','1')
        storage.set_meta(db,'migrationTarget',str(destination.resolve()))
    try:
        backup(source,archive,clients)
        restore(archive,destination,new_instance,environment)
        path=destination/'studio.sqlite3'
        with closing(sqlite3.connect(path)) as db, db:
            storage.set_meta(db,'migrationSource',str(source.resolve()))
            storage.set_meta(db,'migrationBaseline',fingerprint(db))
            storage.set_meta(db,'readOnly','0')
    except Exception:
        # The only statement that makes the target writable is in the final committed transaction.
        # Prior failures are reversible without discarding the source or the archive.
        with closing(sqlite3.connect(source)) as db,db:
            db.execute("DELETE FROM metadata WHERE key='migrationTarget'")
            storage.set_meta(db,'readOnly',meta['readOnly'])
        raise


@serialized_cutover
def rollback(source, target):
    with closing(sqlite3.connect(source)) as old:
        previous=storage.metadata(old)
    if previous.get('migrationTarget')!=str(target.resolve().parent):
        raise ValueError('target is not the recorded cutover destination')
    # A crash before the target directory is atomically published leaves only the source fence.
    if not target.exists():
        if target.parent.exists():
            raise ValueError('inspect incomplete destination directory before recovery')
        with closing(sqlite3.connect(source)) as db,db:
            db.execute("DELETE FROM metadata WHERE key='migrationTarget'")
            storage.set_meta(db,'readOnly','0')
        return
    with closing(sqlite3.connect(target)) as db, db:
        db.execute('BEGIN IMMEDIATE')
        meta=storage.metadata(db)
        if meta.get('migrationTarget') and meta['migrationTarget']!=str(source.resolve().parent):
            raise ValueError('target has a newer cutover; reverse the latest cutover first')
        pending_activation=meta.get('migrationSource') is None and meta['readOnly']=='1'
        baseline=meta.get('restoredFingerprint') if pending_activation else meta.get('migrationBaseline')
        if not pending_activation and meta.get('migrationSource')!=str(source.resolve()):
            raise ValueError('source is not the recorded migration origin')
        if fingerprint(db)!=baseline:
            raise ValueError('target changed; reverse-migrate newest data into a fresh directory')
        with closing(sqlite3.connect(source)) as old:
            if (fingerprint(old)!=baseline or storage.metadata(old)['readOnly']!='1'
                    or storage.metadata(old).get('migrationTarget')!=str(target.resolve().parent)):
                raise ValueError('original no longer matches cutover checkpoint')
        storage.set_meta(db,'readOnly','1')
        storage.set_meta(db,'migrationTarget',str(source.resolve().parent))
    with closing(sqlite3.connect(source)) as db,db:
        db.execute("DELETE FROM metadata WHERE key='migrationTarget'")
        storage.set_meta(db,'readOnly','0')


def cleanup(path, execute=False):
    folder=storage.blob_dir(path)
    candidates=[]
    with closing(sqlite3.connect(path)) as db, db:
        db.execute('BEGIN IMMEDIATE')
        # Retain historical originals as well as current images. A correctly uploaded
        # but never committed blob gets a grace period for a delayed offline change.
        indexed={r[0] for r in db.execute('SELECT digest FROM blobs')}
        referenced=set()
        for table, prefix in [('sessions','$.') , ('applied','$.session.')]:
            for field in ('attachment','scenePhoto'):
                col=f"json_extract(body,'{prefix}{field}')"
                referenced.update(r[0] for r in db.execute(f"SELECT DISTINCT {col} FROM {table} WHERE {col} IS NOT NULL"))
        cutoff=time.time()-30*86400
        for entry in folder.iterdir():
            if not entry.is_file() or entry.is_symlink():
                continue
            staging=entry.name.startswith('.upload-')
            digest=storage.DIGEST.fullmatch(entry.name)
            if not staging and not digest:
                continue
            if entry.name in referenced:
                continue
            if entry.name in indexed and entry.stat().st_mtime>=cutoff:
                continue
            candidates.append(entry)
            if execute:
                db.execute('DELETE FROM blobs WHERE digest=?',(entry.name,))
    if execute:
        # Commit index removal first. If a concurrent upload has rebound the same
        # digest since that commit, leave the new file in place.
        with closing(sqlite3.connect(path)) as db,db:
            db.execute('BEGIN IMMEDIATE')
            for entry in candidates:
                if not db.execute('SELECT 1 FROM blobs WHERE digest=?',(entry.name,)).fetchone():
                    entry.unlink(missing_ok=True)
    return len(candidates)


@serialized_cutover
def activate_restored(source, target):
    if source.resolve()==target.resolve() or not source.is_file() or not target.is_file():
        raise ValueError('select a separate, existing active database and restored target')
    with closing(sqlite3.connect(source)) as old,old:
        old.execute('BEGIN IMMEDIATE')
        oldmeta=storage.metadata(old)
        if oldmeta['readOnly']!='0' or oldmeta.get('migrationTarget'):
            raise ValueError('expected an active original')
        baseline=fingerprint(old)
        with closing(sqlite3.connect(target)) as new:
            newmeta=storage.metadata(new)
            if (newmeta['readOnly']!='1' or newmeta.get('migrationTarget') or
                    newmeta.get('restoredFingerprint')!=baseline or fingerprint(new)!=baseline):
                raise ValueError('restore is not an exact archive of current original; migrate latest data instead')
            if storage.identity(old)['libraryID']!=storage.identity(new)['libraryID']:
                raise ValueError('different logical library')
        storage.set_meta(old,'readOnly','1')
        storage.set_meta(old,'migrationTarget',str(target.resolve().parent))
    # A crash here leaves both sides fenced. rollback reopens only an unchanged original.
    with closing(sqlite3.connect(target)) as new,new:
        new.execute('BEGIN IMMEDIATE')
        if storage.metadata(new)['readOnly']!='1' or fingerprint(new)!=baseline:
            raise ValueError('target changed while source was being fenced')
        storage.set_meta(new,'migrationSource',str(source.resolve()))
        storage.set_meta(new,'migrationBaseline',baseline)
        storage.set_meta(new,'readOnly','0')
