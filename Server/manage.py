#!/usr/bin/env python3
"""Local-owner administration of the Shijing workspace."""
import argparse
import json
import os
import sqlite3
import sys
from pathlib import Path
from contextlib import closing

if __package__:
    from . import admin,storage
    from .config import load_config
else:
    import admin,storage
    from config import load_config


def main():
    p=argparse.ArgumentParser(description=__doc__)
    subs=p.add_subparsers(dest='command',required=True)
    for cmd in ('init','validate','pair-code','devices','revoke','check','backup','verify-backup','restore','freeze','thaw','migrate','rollback','cleanup','activate-restored'):
        s=subs.add_parser(cmd)
        s.add_argument('--db',type=Path)
        s.add_argument('--config',type=Path)
        if cmd=='revoke':
            s.add_argument('device')
        if cmd in ('backup','migrate'):
            s.add_argument('--client',action='append',default=[],metavar='LABEL=PATH')
        if cmd in ('backup','migrate','restore'):
            s.add_argument('--out',type=Path,required=True)
        if cmd in ('migrate','restore','verify-backup'):
            s.add_argument('--archive',type=Path,required=True)
        if cmd in ('migrate','restore'):
            s.add_argument('--new-instance',action='store_true')
            s.add_argument('--environment',choices=['local','mock','production'])
        if cmd in ('rollback','activate-restored'):
            s.add_argument('--target-db',type=Path,required=True)
        if cmd=='cleanup':
            s.add_argument('--apply',action='store_true')
    args=p.parse_args()
    cfg=load_config(args.config)
    path=(args.db or cfg['DATA_DIR']/'studio.sqlite3').expanduser().resolve()
    cmd=args.command
    if cmd=='validate':
        public={k:str(v) for k,v in cfg.items() if k not in ('TLS_KEY',)}
        for k in ('DATA_DIR','BACKUP_DIR'):
            folder=Path(cfg[k])
            if cfg['APP_ENV']=='production' and (not folder.is_dir() or not os.access(folder,os.W_OK|os.X_OK)):
                raise ValueError(k+' is not an accessible writable directory')
        return public
    if cmd=='verify-backup':
        return admin.check_archive(args.archive)['counts']
    if cmd=='restore':
        return admin.restore(args.archive,args.out,args.new_instance,args.environment)
    if not path.exists() and cmd not in ('pair-code','init'):
        raise ValueError('existing database required')
    ids=storage.init_db(path,cfg['APP_ENV'] if args.config or not args.db else None,
                        cfg.get('ACCOUNT_ID'),cfg.get('LIBRARY_ID'),cfg.get('INSTANCE_ID'))
    if cmd=='init':
        return ids
    if cmd in ('backup','migrate'):
        clients=[]
        for value in args.client:
            if '=' not in value:
                raise ValueError('--client expects LABEL=PATH')
            clients.append(value.split('=',1))
        if cmd=='backup':
            return admin.backup(path,args.out,clients)
        admin.migrate(path,args.out,args.archive,clients,args.new_instance,args.environment)
        return {'migration':'complete','originalMode':'read_only','destination':str(args.out)}
    if cmd=='activate-restored':
        admin.activate_restored(path,args.target_db)
        return {'restoredTarget':'writable','originalMode':'read_only'}
    if cmd=='rollback':
        admin.rollback(path,args.target_db)
        return {'rollback':'complete'}
    if cmd in ('freeze','thaw'):
        admin.writable(path,cmd=='thaw')
        return {'readOnly':cmd=='freeze'}
    if cmd=='cleanup':
        return {'orphanFiles':admin.cleanup(path,args.apply),'applied':args.apply}
    with closing(sqlite3.connect(path)) as db, db:
        if cmd=='check':
            return admin.database_check(db,storage.blob_dir(path))
        if cmd=='devices':
            return [dict(deviceID=r[0],name=r[1],revoked=bool(r[2])) for r in db.execute('SELECT id,name,revoked FROM devices')]
        db.execute('BEGIN IMMEDIATE')
        if cmd=='pair-code':
            if storage.metadata(db)['readOnly']=='1':
                raise ValueError('workspace is read-only')
            return storage.new_code(db)
        if cmd=='revoke':
            cur=db.execute('UPDATE devices SET revoked=1 WHERE id=?',(args.device,))
            if not cur.rowcount:
                raise ValueError('unknown device')
            return {'revoked':args.device}


if __name__=='__main__':
    try:
        result=main()
        print(result if isinstance(result,str) else json.dumps(result,ensure_ascii=False,indent=2))
    except (ValueError,OSError,sqlite3.Error,KeyError) as err:
        print(str(err),file=sys.stderr)
        sys.exit(2)
