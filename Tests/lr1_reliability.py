#!/usr/bin/env python3
"""Reproduce the round-one history, in-flight edit, failed receipt save and restore scenarios."""
import argparse
from contextlib import ExitStack, closing, contextmanager
from datetime import datetime
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import threading
from urllib.error import HTTPError
from urllib.request import Request, urlopen

from acceptance import ROOT, Client, active, get_session, stop, wait_for

sys.path.insert(0,str(ROOT))
from Server import admin, storage
from Server.contract_proxy import create_proxy
from Server.server import make_server
from test_server_v2 import ServiceV2Tests


def digest(data):
    return hashlib.sha256(data).hexdigest()


def record(path, value):
    with path.open('x') as out:
        json.dump(value, out, ensure_ascii=False, indent=2)
        out.write('\n')


def service_evidence():
    test = ServiceV2Tests()
    test.setUp()
    try:
        test.begin()
        test.put(dict(test.s, version=2, phase='paused', pauses=[{'start':104}]))
        test.put(dict(test.s, version=3, pauses=[{'start':104,'end':109}]))
        tests = [('删除已确认暂停', dict(phase='completed',ended=110,pauses=[]), 'confirmed pause history changed'),
                 ('到时后新增暂停',dict(phase='paused',pauses=[dict(start=104,end=109),dict(start=115)]),'cannot pause an expired session')]
        rejected=[]
        for name, changes, detail in tests:
            confirmed = test.request('GET','/v1/state')[1]
            op=test.change(dict(test.s,version=4,**changes))
            status, reply=test.request('POST','/v1/changes',op)
            after=test.request('GET','/v1/state')[1]
            assert status==400 and reply['error']==detail and after['sessions']==confirmed['sessions']
            with closing(sqlite3.connect(test.db)) as db:
                accepted=db.execute('SELECT COUNT(*) FROM applied WHERE id=?',(op['id'],)).fetchone()[0]
            assert accepted==0 and not after['rewards']
            rejected.append(dict(case=name,operationID=op['id'],sessionID=test.s['id'],status=status,
                                 response=reply,attempted=op['session'],readBack=after['sessions'][0],
                                 receiptCount=accepted,rewardCount=len(after['rewards'])))
        item=dict(test.s,version=4,phase='completed',ended=115,pauses=[{'start':104,'end':109}])
        saved,reply=test.put(item)
        assert len(reply['rewards'])==1
        original=b'new-upload-grace-period'
        sha=digest(original)
        route='/v1/files/'+sha
        assert test.request('PUT',route,original)[0]==200
        fresh=admin.cleanup(test.db)
        os.utime(storage.blob_dir(test.db)/sha,(1,1))
        stale=admin.cleanup(test.db)
        assert test.request('GET',route)==(200,original)
        deleted=admin.cleanup(test.db,True)
        status=test.request('GET',route)[0]
        assert (fresh,stale,deleted,status)==(0,1,1,404)
        return dict(history=rejected,accepted=dict(operationID=saved['id'],ackID=reply['ackID'],
                    ackVersion=reply['ackVersion'],sessionID=item['id'],rewards=len(reply['rewards'])),
                    fileCleanup=dict(uploadDigest=sha,recentCandidates=fresh,expiredCandidates=stale,
                                     readableAfterDryRun=True,deleted=deleted,statusAfterRemoval=status))
    finally:
        test.doCleanups()


@contextmanager
def serving(server):
    with server:
        worker=threading.Thread(target=server.serve_forever,kwargs={'poll_interval':.04})
        worker.start()
        try:
            yield f'http://127.0.0.1:{server.server_port}'
        finally:
            server.shutdown()
            worker.join()


def native_evidence(root, products, out):
    exe=products/'Acceptance/FocusGarden.app/Contents/MacOS/FocusGarden'
    dbpath=root/'service.sqlite3'
    plan=root/'rules.json'
    def control(*args):
        return subprocess.check_output([sys.executable,str(ROOT/'Server/manage.py'),*map(str,args)],text=True).strip()
    def committed(path, op):
        with closing(sqlite3.connect(path)) as db:
            return db.execute('SELECT COUNT(*) FROM applied WHERE id=?',(op,)).fetchone()[0]
    def queue(c):
        return json.loads((c.directory/'studio.json').read_text())['pending']
    with ExitStack() as services:
        live=services.enter_context(serving(make_server(dbpath,port=0)))
        def request(origin, route, body=None, headers=None):
            data=json.dumps(body).encode() if body is not None else None
            req=Request(origin+route,data=data,headers=headers or {})
            try:
                response=urlopen(req,timeout=4)
            except HTTPError as error:
                response=error
            with response:
                data=response.read()
                return response.status,json.loads(data) if response.headers.get_content_type()=='application/json' else data
        _,observer=request(live,'/v1/pair',{'code':control('pair-code','--db',dbpath),'deviceName':'验收观察端'})
        headers={'Authorization':'Bearer '+observer['token'],'X-Library-ID':observer['identity']['libraryID'],
                 'X-Instance-ID':observer['identity']['serverInstanceID']}
        proxy=create_proxy(live,0,plan)
        origin=services.enter_context(serving(proxy))
        def launch(folder, endpoint=origin):
            c=Client(folder)
            proc=subprocess.Popen([str(exe),'--verify','--profile',str(folder),'--endpoint',endpoint],
                                  stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
            services.callback(stop,proc)
            c.send('state')
            return c,proc
        c,proc=launch(root/'mac')
        c.send('pair',code=control('pair-code','--db',dbpath))
        c.send('create',name='LR1 原生恢复见证')
        c.until(lambda r:r['pending']==0)
        response=c.send('start',seconds=1,task='回执与新输入')
        sid=active(response)['id']
        c.until(lambda r:r['pending']==0 and r['remaining']==0)
        # Inject a delay *after* each upstream HTTP commit. SQL confirms the exact operation
        # before we add the next edit or replace the on-disk destination.
        plan.write_text(json.dumps([dict(method='POST',path='/v1/changes',delay=2.2)]*2))
        c.send('finish',id=sid,note='收工确认前写下第一段')
        finish=queue(c)[0]
        wait_for(lambda:committed(dbpath,finish['id'])==1,'finish committed')
        c.send('edit',id=sid,note='发送途中追加的第二段',task='回执与新输入')
        while_in_flight=queue(c)
        assert [op['session']['version'] for op in while_in_flight]==[2,3]
        latest=while_in_flight[-1]
        wait_for(lambda:committed(dbpath,latest['id'])==1,'follow-up committed')
        durable=queue(c)
        assert [x['id'] for x in durable]==[latest['id']]
        # The server has the edit, but the local ack cannot possibly be written to this directory.
        file=c.directory/'studio.json'
        saved=file.with_suffix('.intact')
        file.rename(saved)
        file.mkdir()
        try:
            held=c.until(lambda r:r['pending']==1 and r['faults']>=1 and '写入失败' in r['notice'])
            assert get_session(held,sid)['note']==latest['session']['note']
            stop(proc)
        finally:
            file.rmdir()
            saved.rename(file)
        assert queue(c)==durable
        target=root/'migrated'
        archive=root/'archive'
        summary=json.loads(control('migrate','--db',dbpath,'--out',target,'--archive',archive,'--client','mac='+str(c.directory)))
        verified=json.loads(control('verify-backup','--archive',archive))
        newdb=target/'studio.sqlite3'
        copied=target/'clients/mac'
        assert (copied/'studio.json').read_bytes()==file.read_bytes()
        restored_op=json.loads((copied/'studio.json').read_bytes())['pending'][0]
        assert restored_op==latest
        manifest=admin.check_archive(archive)
        target_server=make_server(newdb,port=0)
        new_origin=services.enter_context(serving(target_server))
        proxy.upstream=('127.0.0.1',target_server.server_port)
        assert not (copied/'.test-secrets').exists() and not (archive/'clients/mac/.test-secrets').exists()
        # This path models restoring business data on the same device with its existing test vault.
        # A new device must pair separately. Enrolling it here would change the rollback checkpoint.
        same_device=root/'same-device-restore'
        shutil.copytree(copied,same_device)
        (c.directory/'.test-secrets').rename(same_device/'.test-secrets')
        restored,new_proc=launch(same_device)
        final=restored.until(lambda r:r['pending']==0 and r['connection']=='已同步')
        stop(new_proc)
        session=get_session(final,sid)
        texts=[e['text'] for e in session['entries']]
        assert all(op['session']['note'] in texts for op in while_in_flight)
        assert len(final['snapshot']['rewards'])==1 and committed(newdb,latest['id'])==1
        assert session['id']==sid and session['version']==3
        sha=session['scenePhoto']
        file_on_server=storage.blob_dir(newdb)/sha
        file_on_client=next(p for p in (copied/'files').rglob('*') if p.is_file() and digest(p.read_bytes())==sha)
        assert digest(file_on_server.read_bytes())==digest(file_on_client.read_bytes())==sha
        assert request(new_origin,'/v1/files/'+sha,headers=headers)==(200,file_on_client.read_bytes())
        denial,reason=request(live,'/v1/changes',latest,headers)
        assert (denial,reason['reason'])==(403,'read_only')
        status,replay=request(new_origin,'/v1/changes',latest,headers)
        assert (status,replay['ackID'],replay['ackVersion'])==(200,latest['id'],session['version'])
        shutil.copyfile(file_on_server,out/'restored-scene.png')
        before={k:verified[k] for k in ('projects','sessions','rewards','applied','blobs')}
        after=json.loads(control('check','--db',newdb))
        assert before=={k:after[k] for k in before}
        control('rollback','--db',dbpath,'--target-db',newdb)
        def modes():
            modes=[]
            for path in [dbpath,newdb]:
                with closing(sqlite3.connect(path)) as db:
                    modes.append(storage.metadata(db)['readOnly'])
            return modes
        assert modes()==['0','1']
        # Both clients lose upstream access before starting. Reconnect A first, then
        # B, to give the adjudication a deterministic order without changing clocks.
        proxy.upstream=('127.0.0.1',int(live.rsplit(':',1)[1]))
        peer_proxy=create_proxy(live,0,root/'peer-rules.json')
        peer_origin=services.enter_context(serving(peer_proxy))
        a,proc_a=launch(root/'offline-a')
        b,proc_b=launch(root/'offline-b',peer_origin)
        for peer in [a,b]:
            peer.send('pair',code=control('pair-code','--db',dbpath),attach=False)
            peer.until(lambda s:len(s['snapshot']['sessions'])==1 and s['pending']==0)
        online=proxy.upstream
        proxy.upstream=peer_proxy.upstream=('127.0.0.1',0)
        assert request(origin,'/v1/state')[0]==request(peer_origin,'/v1/state')[0]==503
        sid_a=active(a.send('start',seconds=2,task='两端断联 A'))['id']
        sid_b=active(b.send('start',seconds=2,task='两端断联 B'))['id']
        for peer,key,note in [(a,sid_a,'两端都离线时 A 的收工记录'),(b,sid_b,'两端都离线时 B 的收工记录')]:
            peer.until(lambda s:s['remaining']==0)
            peer.send('finish',id=key,note=note)
        chains=[queue(a),queue(b)]
        assert all(len(chain)==2 for chain in chains)
        a_end,b_end=(chain[-1]['session'] for chain in chains)
        assert max(a_end['started'],b_end['started'])<min(a_end['ended'],b_end['ended'])
        proxy.upstream=online
        a.send('retry')
        a.until(lambda s:s['pending']==0 and get_session(s,sid_a)['phase']=='completed')
        peer_proxy.upstream=online
        b.send('retry')
        contested=b.until(lambda s:s['pending']==0 and any(i['key']==sid_b for i in s['issues']))
        issue=next(i for i in contested['issues'] if i['key']==sid_b)
        assert issue['reason']=='overlap_history' and issue['operations']==chains[1]
        b.send('resolve',id=issue['id'],local=False)
        stop(proc_b)
        b,proc_b=launch(b.directory,peer_origin)
        reopened=b.send('state')
        archived=next(i for i in reopened['issues'] if i['id']==issue['id'])
        assert archived.get('resolved') and archived['operations']==chains[1] and not reopened['pending']
        assert not get_session(reopened,sid_b) and get_session(reopened,sid_a)['note']==a_end['note']
        rewarded=[r['sessionID'] for r in reopened['snapshot']['rewards']]
        assert sid_b not in rewarded and rewarded.count(sid_a)==1 and len(rewarded)==2
        b_photo=b_end['scenePhoto']
        assert any(digest(f.read_bytes())==b_photo for f in (b.directory/'files').rglob('*') if f.is_file())
        stop(proc_a)
        stop(proc_b)
        overlap=dict(bothDisconnectedHTTP=[503,503],sessions=[dict(id=s['id'],started=s['started'],ended=s['ended'],
                     note=s['note'],photo=s['scenePhoto']) for s in [a_end,b_end]],
                     queuedBeforeReconnect=[[op['id'] for op in chain] for chain in chains],reason=issue['reason'],
                     archiveDecision=archived['decision'],reopenedArchivedOperations=[op['id'] for op in archived['operations']],
                     finalPending=reopened['pending'],countedOfPair=[s for s in rewarded if s in [sid_a,sid_b]],
                     countedSecondsOfPair=a_end['ended']-a_end['started'],archivedPhotoVerified=True)
        return dict(binarySHA256=digest(exe.read_bytes()),dylibSHA256=digest(exe.with_suffix('.debug.dylib').read_bytes()),
                    bothStartedOffline=overlap,
                    projectID=session['projectID'],sessionID=sid,entryTexts=texts,finalNote=session['note'],
                    operations=[dict(id=op['id'],version=op['session']['version'],note=op['session']['note']) for op in while_in_flight],
                    pendingWhileFinishReplyDelayed=[op['id'] for op in while_in_flight],
                    pendingAfterFinishReceipt=[op['id'] for op in durable],
                    failedLocalReceipt=dict(pending=held['pending'],notice=held['notice'],faults=held['faults'],savedOperation=restored_op['id']),
                    archiveRecordSHA256=manifest['recordsSHA256'],migratedFrom=summary['originalMode'],
                    frozenSourceReply=dict(status=denial,reason=reason['reason']),
                    restoredReceipt=dict(http=status,ackID=replay['ackID'],ackVersion=replay['ackVersion']),
                    archiveCounts=before,restoredCounts={k:after[k] for k in before},pendingAfterNativeReplay=final['pending'],
                    replayedReceiptCount=committed(newdb,latest['id']),rewardSessionIDs=[r['sessionID'] for r in final['snapshot']['rewards']],
                    scene=dict(sha256=sha,bytes=file_on_server.stat().st_size,file='restored-scene.png'),
                    rollbackReadOnly=dict(original=False,target=True))


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode',choices=('server','native'))
    parser.add_argument('--products',type=Path,default=ROOT/'.build/ux22/Derived/Build/Products')
    parser.add_argument('--output',type=Path,required=True,help='new directory for this run')
    args=parser.parse_args()
    args.output.mkdir(parents=True,exist_ok=False)
    with tempfile.TemporaryDirectory(prefix='lr1-') as root:
        value=service_evidence() if args.mode=='server' else native_evidence(Path(root),args.products.resolve(),args.output)
        record(args.output/'result.json',dict(type='actual_local' if args.mode=='server' else 'mock_contract',
               environment=platform.platform(),checkedAt=datetime.now().astimezone().isoformat(timespec='seconds'),
               mode=args.mode,scope='isolated loopback HTTP, SQLite and real filesystem' + (', offscreen native Mac; delayed HTTP replies' if args.mode=='native' else ''),
               result='PASS',exitCode=0,**value))
    print(args.output/'result.json',flush=True)


if __name__=='__main__':
    main()
