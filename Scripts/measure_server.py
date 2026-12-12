#!/usr/bin/env python3
"""One-year local HTTP snapshot workload; creates a dedicated temporary database."""
import argparse
import hashlib
import json
import os
import platform
import sqlite3
import statistics
import struct
import sys
import tempfile
import threading
import time
import zlib
from contextlib import closing
from pathlib import Path
from urllib.request import Request,urlopen

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
from Server import admin,storage
from Server.server import make_server,apply_change


def image(n):
    def chunk(k,v):
        return struct.pack('!I',len(v))+k+v+struct.pack('!I',zlib.crc32(k+v)&0xffffffff)
    w,h=128,80
    data=b''.join(b'\0'+b''.join(bytes(((n+x)%256,(y*2+n//2)%256,(x+y+n//256)%256)) for x in range(w)) for y in range(h))
    return (b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('!2I5B',w,h,8,2,0,0,0))
            +chunk(b'IDAT',zlib.compress(data,4))+chunk(b'IEND',b''))


def seed(db,path,days):
    for p in range(12):
        project=dict(id=f'p{p}',name=f'项目{p}',cat='栗子',coat='honey',version=1)
        assert apply_change(db,dict(id='create-'+project['id'],project=project))==(200,None)
    total=0
    for day in range(days):
        data=image(day)
        digest=hashlib.sha256(data).hexdigest()
        storage.save_blob(db,storage.blob_dir(path),digest,data)
        total+=len(data)
        for n in range(10):
            i=day*10+n
            sid=f's{i}'
            started=1700000000+day*86400+n*3000
            s=dict(id=sid,version=1,projectID=f'p{i%12}',started=started,duration=1500,phase='running',
                   task=f'任务{i%8}',tags=['开发','样例'],note='',pauses=[])
            assert apply_change(db,dict(id='start-'+sid,session=s))==(200,None)
            completed=i%5!=0
            s.update(version=2,phase='completed' if completed else 'early',ended=started+(1500 if completed else 600),
                     note='校对了数据导入结果',nextStep='下次继续')
            if completed: s['scenePhoto']=digest
            assert apply_change(db,dict(id='finish-'+sid,session=s))==(200,None)
    return total


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--snapshot-out',type=Path,help='export the measured sample state for native Swift decoding')
    args=parser.parse_args()
    with tempfile.TemporaryDirectory() as temp:
        path=Path(temp)/'studio.sqlite3'
        with make_server(path,port=0) as server:
            with closing(sqlite3.connect(path)) as db,db:
                begin=time.perf_counter()
                total=seed(db,path,365)
                code=storage.new_code(db)
                counts=admin.database_check(db,storage.blob_dir(path))
                seed_time=time.perf_counter()-begin
            thread=threading.Thread(target=server.serve_forever,kwargs={'poll_interval':.01})
            thread.start()
            try:
                url=f'http://127.0.0.1:{server.server_port}'
                with urlopen(Request(url+'/v1/pair',data=json.dumps({'code':code}).encode()),timeout=3) as r:
                    pair=json.load(r)
                ids=pair['identity']
                hdr={'Authorization':'Bearer '+pair['token'],'X-Instance-ID':ids['serverInstanceID'],'X-Library-ID':ids['libraryID']}
                runs=[]
                for _ in range(5):
                    start=time.perf_counter()
                    with urlopen(Request(url+'/v1/state',headers=hdr),timeout=8) as r:
                        body=r.read()
                        etag=r.headers['ETag']
                    state=json.loads(body)
                    assert len(state['sessions'])==3650 and len(state['rewards'])==2920
                    runs.append(round((time.perf_counter()-start)*1000,2))
                if args.snapshot_out:
                    args.snapshot_out.write_bytes(body)
                from urllib.error import HTTPError
                start=time.perf_counter()
                try:
                    urlopen(Request(url+'/v1/state',headers={**hdr,'If-None-Match':etag}),timeout=3)
                    raise AssertionError('expected conditional 304')
                except HTTPError as response:
                    with response:
                        assert response.code==304 and response.read()==b''
                conditional_ms=round((time.perf_counter()-start)*1000,2)
                print(json.dumps(dict(type='actual_local',conditional304Ms=conditional_ms,conditionalBodyBytes=0,sample='365 days × 10 sessions, 12 projects, all HTTP on loopback',
                      host=platform.platform(),python=sys.version.split()[0],sqlite=sqlite3.sqlite_version,
                      projects=counts['projects'],sessions=counts['sessions'],photos=counts['rewards'],distinctPNG=counts['blobs'],
                      PNGBytes=total,snapshotBytes=len(body),seedAndAuditSeconds=round(seed_time,2),
                      readDecodeMs=runs,medianMs=statistics.median(runs)),ensure_ascii=False,indent=2))
            finally:
                server.shutdown()
                thread.join()


if __name__=='__main__':
    main()
