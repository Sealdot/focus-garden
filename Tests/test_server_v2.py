"""Regression coverage for protocol 2: real HTTP/SQLite, durable files, migration and cutover."""
import hashlib
import json
from pathlib import Path
import sqlite3
import http.client
import os
import ssl
import struct
import zlib
import subprocess
import tempfile
import threading
import time
import unittest
import uuid
from contextlib import closing
from urllib.request import Request,urlopen
from urllib.error import HTTPError

from Server import admin,storage
from Server.server import make_server
from Server.config import load_config


class ServiceV2Tests(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root=Path(tmp.name)
        self.db=self.root/'db'
        self.http=make_server(self.db,port=0)
        thread=threading.Thread(target=self.http.serve_forever,kwargs={'poll_interval':.01})
        thread.start()
        self.addCleanup(self.http.server_close)
        self.addCleanup(thread.join)
        self.addCleanup(self.http.shutdown)
        self.origin=f'http://127.0.0.1:{self.http.server_port}'
        self.headers={}
        self.ids=self.request('GET','/v1/identity')[1]['identity']
        pair=self.pair()
        self.device=pair['deviceID']
        self.headers={'Authorization':'Bearer '+pair['token'],'X-Library-ID':self.ids['libraryID'],
                      'X-Instance-ID':self.ids['serverInstanceID']}
        self.p=dict(id='p',version=1,name='开发见想',cat='栗子',coat='honey')
        self.s=dict(id='s',version=1,projectID='p',task='',tags=[],note='',started=100,duration=10,
                    pauses=[],phase='running')

    def pair(self):
        with closing(sqlite3.connect(self.db)) as db,db:
            code=storage.new_code(db)
        a, paired=self.request('POST','/v1/pair',dict(code=code))
        self.assertEqual(200,a)
        self.assertEqual(self.ids,paired['identity'])
        self.assertEqual(self.request('POST','/v1/pair',dict(code=code))[0],401)
        return paired

    def request(self, method,path,body=None,headers=None):
        hdrs=dict(self.headers if headers is None else headers)
        if body is not None and not isinstance(body,bytes):
            hdrs['Content-Type']='application/json'
            body=json.dumps(body).encode()
        req=Request(self.origin+path,data=body,headers=hdrs,method=method)
        try:
            response=urlopen(req,timeout=4)
        except HTTPError as error:
            response=error
        with response:
            data=response.read()
            if response.headers.get_content_type()=='application/json':
                data=json.loads(data)
            return response.status,data

    def change(self, entity, **other):
        return {'id':str(uuid.uuid4()),'session' if 'phase' in entity else 'project':entity,**other}

    def put(self,entity):
        change=self.change(entity)
        code,out=self.request('POST','/v1/changes',change)
        self.assertEqual(code,200,out)
        self.assertEqual((out['ackID'],out['ackVersion']),(change['id'],entity['version']))
        return change,out

    def begin(self):
        self.put(self.p)
        self.put(self.s)

    def test_pair_readiness_revocation_and_wrong_instance(self):
        self.assertEqual(self.request('GET','/health/ready')[0],200)
        for method,path,data in [('GET','/v1/state',None),('POST','/v1/changes',self.change(self.p)),
                                 ('PUT','/v1/files/'+'0'*64,b'bad')]:
            self.assertEqual(self.request(method,path,data,headers={}), (401,dict(reason='invalid_credential')))
        self.assertEqual(self.request('GET','/v1/state',headers={**self.headers,'X-Instance-ID':'other'})[1]['reason'],'identity_mismatch')
        with closing(sqlite3.connect(self.db)) as db,db:
            db.execute('UPDATE devices SET revoked=1 WHERE id=?',(self.device,))
        for method,path,data in [('GET','/v1/state',None),('POST','/v1/changes',self.change(self.p))]:
            self.assertEqual(self.request(method,path,data),(403,dict(reason='device_revoked')))

    def test_pause_prefix_expiry_and_terminal_evidence(self):
        self.begin()
        self.assertEqual(self.request('POST','/v1/changes',self.change(dict(self.s,version=2,phase='paused',pauses=[dict(start=110)])))[0],400)
        self.put(dict(self.s,version=2,phase='paused',pauses=[dict(start=104)]))
        self.put(dict(self.s,version=3,pauses=[dict(start=104,end=109)]))
        for changed in [dict(phase='completed',ended=110,pauses=[]),
                        dict(phase='running',pauses=[dict(start=103,end=108)]),
                        dict(phase='paused',pauses=[dict(start=104,end=109),dict(start=115)])]:
            self.assertEqual(self.request('POST','/v1/changes',self.change(dict(self.s,version=4,**changed)))[0],400)
        state=self.request('GET','/v1/state')[1]
        self.assertEqual(state['sessions'][0]['version'],3)
        self.assertFalse(state['rewards'])
        done=dict(self.s,version=4,phase='completed',ended=115,pauses=[dict(start=104,end=109)])
        self.put(done)
        self.assertEqual(self.request('POST','/v1/changes',self.change(dict(self.s,version=5)))[0],400)
        self.put(dict(done,version=5,note='补记',nextStep='继续工作'))
        self.assertEqual(len(self.request('GET','/v1/state')[1]['rewards']),1)

    def test_conflict_reasons_and_lost_receipt(self):
        self.begin()
        other=self.change(dict(self.s,id='two'))
        self.assertEqual(self.request('POST','/v1/changes',other)[1]['reason'],'active_session')
        done=dict(self.s,version=2,phase='completed',ended=110)
        op,state=self.put(done)
        self.assertEqual(self.request('POST','/v1/changes',self.change(done))[1]['reason'],'version_conflict')
        self.assertEqual(self.request('POST','/v1/changes',{**op,'session':dict(done,note='other')})[1]['reason'],'operation_reuse')
        self.assertEqual(self.request('POST','/v1/changes',other)[1]['reason'],'overlap_history')
        for _ in range(2):
            code,reply=self.request('POST','/v1/changes',op)
            self.assertEqual((code,reply['ackID'],reply['ackVersion']),(200,op['id'],2))
            self.assertEqual(reply['sessions'],[done])
            self.assertEqual(len(reply['rewards']),1)

    def test_file_restore_replay_and_fenced_cutover(self):
        self.begin()
        from Scripts.measure_server import image
        data=image(1)
        digest=hashlib.sha256(data).hexdigest()
        route='/v1/files/'+digest
        self.assertEqual(self.request('PUT',route,b'wrong')[0],400)
        self.assertEqual(self.request('PUT',route,data)[0],200)
        self.assertEqual(self.request('GET',route),(200,data))
        done=dict(self.s,version=2,phase='completed',ended=110,scenePhoto=digest,attachment=digest,nextStep='导入')
        op,state=self.put(done)
        edited=dict(done,version=3)
        edited.pop('scenePhoto')
        self.assertEqual(self.request('POST','/v1/changes',self.change(edited))[0],400)
        invalid=dict(done,version=3,attachment='0'*64)
        self.assertEqual(self.request('POST','/v1/changes',self.change(invalid))[0],400)

        client=self.root/'client';client.mkdir()
        sample={'schemaVersion':2,'pending':[op],'conflicts':[{'local':'唯一的离线文字','remote':'另一端的文字'}]}
        (client/'studio.json').write_text(json.dumps(sample,ensure_ascii=False))
        archive=self.root/'archive'
        target=self.root/'target'
        admin.migrate(self.db,target,archive,[('mac',str(client))])
        self.assertEqual(self.request('POST','/v1/changes',op)[1]['reason'],'read_only')
        self.assertEqual(json.loads((target/'clients/mac/studio.json').read_text()),sample)
        path=target/'studio.sqlite3'
        restored_bytes=(storage.blob_dir(path)/digest).read_bytes()
        self.assertEqual(restored_bytes,data)
        self.assertEqual(struct.unpack('!II',restored_bytes[16:24]),(128,80))
        begin=restored_bytes.index(b'IDAT')
        chunk_size=struct.unpack('!I',restored_bytes[begin-4:begin])[0]
        self.assertEqual(len(zlib.decompress(restored_bytes[begin+4:begin+4+chunk_size])),80*(1+128*3))
        target_service=make_server(path,port=0)
        thread=threading.Thread(target=target_service.serve_forever,kwargs={'poll_interval':.01})
        thread.start()
        original_origin=self.origin
        try:
            self.origin=f'http://127.0.0.1:{target_service.server_port}'
            replay_state=self.request('POST','/v1/changes',sample['pending'][0])
            self.assertEqual((replay_state[0],replay_state[1]['ackID']),(200,op['id']))
            self.assertEqual(len(replay_state[1]['rewards']),1)
            self.assertEqual(self.request('GET',route),(200,data))
        finally:
            self.origin=original_origin
            target_service.shutdown()
            thread.join()
            target_service.server_close()
        from Server.server import apply_change
        with closing(sqlite3.connect(path)) as db,db:
            self.assertEqual(apply_change(db,op),(200,None))
            counts=admin.database_check(db,storage.blob_dir(path))
            self.assertEqual((counts['sessions'],counts['rewards'],counts['blobs']),(1,1,1))
        admin.rollback(self.db,path)
        self.assertEqual(self.request('POST','/v1/changes',op)[0],200)
        with closing(sqlite3.connect(path)) as db:
            self.assertEqual(storage.metadata(db)['readOnly'],'1')
        before=(archive/'clients/mac/studio.json').read_text()
        (archive/'clients/mac/studio.json').write_text(before+'x')
        with self.assertRaisesRegex(ValueError,'checksum'):
            admin.restore(archive,self.root/'invalid')
        self.assertFalse((self.root/'invalid').exists())

    def test_client_archive_preserves_business_files_and_excludes_credentials(self):
        client = self.root / 'synthetic-client'
        data = b'synthetic image'
        digest = hashlib.sha256(data).hexdigest()
        files = {'studio.json': b'{"pending":["offline"],"issues":["conflict"]}',
                 'workspaces/' + digest + '.json': b'{"snapshot":"old library"}',
                 'files/' + str(uuid.uuid4()) + '/' + digest: data,
                 'before-restore-' + digest + '.json': data}
        omitted = {'.test-secrets/' + digest, 'command.json', 'response.json',
                   'SystemEntries/display.json', 'unknown.cache'}
        for name in list(files) + sorted(omitted):
            path = client / name
            path.parent.mkdir(exist_ok=True, parents=True)
            path.write_bytes(files.get(name, b'fictional marker'))
        archive = self.root / 'archive'
        admin.backup(self.db, archive, [('mac', client)])
        manifest = admin.check_archive(archive)
        self.assertEqual(set(admin.inventory(archive/'clients/mac')), set(files))
        restored = self.root / 'restored'
        admin.restore(archive, restored)
        self.assertEqual({name: (restored/'clients/mac'/name).read_bytes() for name in files}, files)
        # An older, checksum-valid whole-directory archive still restores just the business data.
        for name in omitted:
            old = archive / 'clients/mac' / name
            old.parent.mkdir(parents=True, exist_ok=True)
            old.write_bytes(b'fictional marker')
        manifest['files'] = admin.inventory(archive)
        (archive/'manifest.json').write_text(json.dumps(manifest))
        from_old = self.root / 'from-old'
        admin.restore(archive, from_old)
        self.assertEqual(set(admin.inventory(from_old/'clients/mac')), set(files))
        self.assertTrue((archive/'clients/mac/command.json').exists())

    def test_client_backup_refuses_symlinks(self):
        client = self.root / 'synthetic-client'
        client.mkdir()
        (client/'studio.json').write_text('{}')
        external = self.root/'synthetic-other'
        external.write_text('synthetic marker')
        (client/'workspaces').symlink_to(external)
        target = self.root/'refused'
        with self.assertRaisesRegex(ValueError,'symlink'):
            admin.backup(self.db,target,[('mac',client)])
        self.assertFalse(target.exists())
        (client/'workspaces').unlink()
        alias = self.root/'alias'
        alias.symlink_to(client, target_is_directory=True)
        with self.assertRaisesRegex(ValueError,'client label or path'):
            admin.backup(self.db,target,[('mac',alias)])
        self.assertFalse(target.exists())

    def test_legacy_db_and_receipt_preserved(self):
        path=self.root/'legacy.sqlite3'
        fixture=Path(__file__).resolve().parents[1]/'Config/fixtures/legacy-changes.json'
        operations=json.loads(fixture.read_text())
        with closing(sqlite3.connect(path)) as db,db:
            db.executescript(storage.LEGACY_SCHEMA)
            for op in operations:
                table,entity=('projects',op['project']) if 'project' in op else ('sessions',op['session'])
                db.execute(f'INSERT OR REPLACE INTO {table} VALUES (?,?)',(entity['id'],json.dumps(entity)))
                db.execute('INSERT INTO applied VALUES (?,?)',(op['id'],json.dumps(op,sort_keys=True,separators=(',',':'))))
            db.execute("INSERT INTO rewards VALUES ('s','p')")
        storage.init_db(path)
        self.assertTrue(Path(str(path)+'.pre-v2.sqlite3').exists())
        with closing(sqlite3.connect(path)) as db:
            from Server.server import apply_change
            self.assertEqual(db.execute('PRAGMA user_version').fetchone()[0],2)
            for op in operations:
                self.assertEqual(apply_change(db,{**op,'baseVersion':0}),(200,None))
            counts=admin.database_check(db,storage.blob_dir(path))
            self.assertEqual([counts[k] for k in ('projects','sessions','rewards','applied')],[1,1,1,3])

    def test_config_rejects_unconfigured_production(self):
        with self.assertRaisesRegex(ValueError,'missing production'):
            load_config(Path(__file__).resolve().parents[1]/'Config/production.example.json',{})
        with self.assertRaisesRegex(ValueError,'AUTH_MODE'):
            load_config(None,dict(AUTH_MODE='anonymous'))

    def test_ack_lost_on_wire_and_retry_after(self):
        from Server.contract_proxy import create_proxy
        plan=self.root/'faults.json'
        proxy=create_proxy(self.origin,0,plan)
        thread=threading.Thread(target=proxy.serve_forever,kwargs={'poll_interval':.01})
        thread.start()
        try:
            self.begin()
            self.origin=f'http://127.0.0.1:{proxy.server_port}'
            with urlopen(Request(self.origin+'/v1/state',headers=self.headers),timeout=3) as response:
                tag=response.headers['ETag']
            with self.assertRaises(HTTPError) as duplicate:
                urlopen(Request(self.origin+'/v1/state',headers={**self.headers,'If-None-Match':tag}),timeout=3)
            with duplicate.exception as response:
                self.assertEqual((response.code,response.read(),response.headers['X-Library-ID']),
                                 (304,b'',self.ids['libraryID']))
            done=self.change(dict(self.s,version=2,phase='completed',ended=110,note='唯一备注'))
            plan.write_text(json.dumps([dict(path='/v1/changes',dropAfter=True),
                                        dict(path='/v1/changes',status=429,retryAfter=3,reason='rate_limited')]))
            with self.assertRaises((http.client.RemoteDisconnected,ConnectionResetError)):
                self.request('POST','/v1/changes',done)
            self.assertEqual(self.request('GET','/v1/state')[1]['sessions'][0]['note'],'唯一备注')
            self.assertEqual(self.request('POST','/v1/changes',done)[0],429)
            code,reply=self.request('POST','/v1/changes',done)
            self.assertEqual((code,reply['ackID'],len(reply['rewards'])),(200,done['id'],1))
        finally:
            proxy.shutdown()
            thread.join()
            proxy.server_close()

    def test_file_gc_and_foreign_reference_rejection(self):
        self.begin()
        data=b'pending-file'
        digest=hashlib.sha256(data).hexdigest()
        route='/v1/files/'+digest
        self.request('PUT',route,data)
        self.assertEqual(admin.cleanup(self.db,True),0)
        file=storage.blob_dir(self.db)/digest
        os.utime(file,(1,1))
        self.assertEqual(admin.cleanup(self.db),1)
        self.assertTrue(file.exists())
        self.assertEqual(admin.cleanup(self.db,True),1)
        self.assertEqual(self.request('GET',route)[0],404)
        self.put(dict(self.s,version=2,phase='completed',ended=110))
        self.put(dict(self.p,version=2,pinnedSessionID='s',continuationSessionID='s'))
        self.assertEqual(self.request('POST','/v1/changes',self.change(dict(self.p,id='other',pinnedSessionID='s')))[0],400)
        self.assertEqual(self.request('POST','/v1/changes',self.change(dict(self.p,version=3,preset={'seconds':-1})))[0],400)

    def test_rollback_refuses_to_discard_new_writes(self):
        self.begin()
        target=self.root/'target'
        admin.migrate(self.db,target,self.root/'archive',[])
        with self.assertRaisesRegex(ValueError,'fenced'):
            admin.writable(self.db,True)
        from Server.server import apply_change
        with closing(sqlite3.connect(target/'studio.sqlite3')) as db,db:
            self.assertEqual(apply_change(db,self.change(dict(self.s,version=2,phase='completed',ended=110))),(200,None))
        with self.assertRaisesRegex(ValueError,'target changed'):
            admin.rollback(self.db,target/'studio.sqlite3')
        with closing(sqlite3.connect(self.db)) as old,closing(sqlite3.connect(target/'studio.sqlite3')) as new:
            self.assertEqual(storage.metadata(old)['readOnly'],'1')
            self.assertEqual(storage.metadata(new)['readOnly'],'0')

    def test_production_tls_profile_with_disposable_local_certificate(self):
        data=self.root/'tls-data';data.mkdir()
        backup=self.root/'tls-backups';backup.mkdir()
        key,cert=self.root/'key.pem',self.root/'cert.pem'
        openssl_cfg=self.root/'test.cnf'
        openssl_cfg.write_text('[req]\nprompt=no\ndistinguished_name=dn\nx509_extensions=ext\n[dn]\nCN=127.0.0.1\n[ext]\nsubjectAltName=IP:127.0.0.1\n')
        subprocess.run(['openssl','req','-new','-newkey','ec','-pkeyopt','ec_paramgen_curve:P-256',
                        '-nodes','-x509','-days','1','-config',str(openssl_cfg),'-keyout',str(key),'-out',str(cert)],
                       stdout=subprocess.DEVNULL,stderr=subprocess.PIPE,check=True)
        contents=dict(APP_ENV='production',PUBLIC_BASE_URL='https://127.0.0.1:8743',ACCOUNT_ID='test-owner',
                      LIBRARY_ID='tls-library',INSTANCE_ID='tls-instance',AUTH_MODE='device-pair',STORAGE_DRIVER='disk',
                      DATA_DIR=str(data),BACKUP_DIR=str(backup),TLS_KEY=str(key),TLS_CERT=str(cert))
        config=self.root/'profile.json'
        config.write_text(json.dumps(contents))
        cfg=load_config(config,{})
        with closing(sqlite3.connect(self.db)) as existing:
            before=admin.fingerprint(existing)
            with self.assertRaisesRegex(ValueError,'environment'):
                make_server(self.db,port=0,config=cfg)
            self.assertEqual((storage.identity(existing),admin.fingerprint(existing)),(self.ids,before))
        server=make_server(data/'studio.sqlite3',port=0,config=cfg)
        thread=threading.Thread(target=server.serve_forever,kwargs={'poll_interval':.01})
        thread.start()
        try:
            peer=f'https://127.0.0.1:{server.server_port}'
            trust=ssl.create_default_context(cafile=str(cert))
            with urlopen(peer+'/health/ready',context=trust,timeout=3) as r:
                self.assertTrue(json.load(r)['ready'])
            with self.assertRaises(HTTPError) as err:
                urlopen(peer+'/v1/state',context=trust,timeout=3)
            self.assertEqual(err.exception.code,401)
            err.exception.close()
            with closing(sqlite3.connect(data/'studio.sqlite3')) as db,db:
                pair=storage.new_code(db)
            with urlopen(Request(peer+'/v1/pair',data=json.dumps(dict(code=pair)).encode()),context=trust,timeout=3) as r:
                auth=json.load(r)
            req=Request(peer+'/v1/state',headers={'Authorization':'Bearer '+auth['token'],'X-Instance-ID':'tls-instance',
                                                  'X-Library-ID':'tls-library'})
            with urlopen(req,context=trust,timeout=3) as r:
                self.assertEqual(json.load(r)['identity']['environment'],'production')
        finally:
            server.shutdown()
            thread.join()
            server.server_close()

    def test_etag_honors_workspace_and_revocation(self):
        route=self.origin+'/v1/state'
        with urlopen(Request(route,headers=self.headers),timeout=3) as r:
            first=r.headers['ETag']
        with self.assertRaises(HTTPError) as error:
            urlopen(Request(route,headers={**self.headers,'If-None-Match':first}),timeout=3)
        with error.exception as r:
            self.assertEqual((r.code,r.read(),r.headers['X-Instance-ID']),(304,b'',self.ids['serverInstanceID']))
        self.begin()
        with urlopen(Request(route,headers={**self.headers,'If-None-Match':first}),timeout=3) as r:
            self.assertNotEqual(r.headers['ETag'],first)
            latest=r.headers['ETag']
        self.assertEqual(self.request('GET','/v1/state',headers={'If-None-Match':latest})[0],401)
        self.assertEqual(self.request('GET','/v1/state',headers={**self.headers,'If-None-Match':latest,'X-Library-ID':'wrong'})[0],409)

    def test_progress_entry_id_and_text_are_immutable(self):
        self.begin()
        entry=dict(id='e1',text='相同文字',created=104)
        saved=dict(self.s,version=2,entries=[entry])
        self.put(saved)
        for invalid in ([],[dict(entry,text='替换')],[entry,entry],[dict(entry,id='e2'),entry]):
            self.assertEqual(self.request('POST','/v1/changes',self.change(dict(saved,version=3,entries=invalid)))[0],400)
        self.put(dict(saved,version=3,entries=[entry,dict(entry,id='e2')]))
        self.assertEqual(len(self.request('GET','/v1/state')[1]['sessions'][0]['entries']),2)

    def test_restored_copy_requires_fencing_current_writer(self):
        self.begin()
        archive=self.root/'archive'; target=self.root/'restored'
        admin.backup(self.db,archive)
        admin.restore(archive,target)
        restored=target/'studio.sqlite3'
        with self.assertRaisesRegex(ValueError,'fence'):
            admin.writable(restored,True)
        with self.assertRaisesRegex(ValueError,'active source'):
            admin.migrate(restored,self.root/'other',self.root/'other-backup',[])
        admin.activate_restored(self.db,restored)
        self.assertEqual(self.request('POST','/v1/changes',self.change(self.p))[1]['reason'],'read_only')
        with closing(sqlite3.connect(restored)) as db:
            self.assertEqual(storage.metadata(db)['readOnly'],'0')
        admin.rollback(self.db,restored)
        self.assertEqual(self.request('POST','/v1/changes',self.change(self.p))[1]['reason'],'version_conflict')

    def test_only_latest_link_of_a_cutover_chain_can_roll_back(self):
        self.begin()
        second,third=self.root/'second',self.root/'third'
        admin.migrate(self.db,second,self.root/'first-backup',[])
        second_db,third_db=second/'studio.sqlite3',third/'studio.sqlite3'
        admin.migrate(second_db,third,self.root/'second-backup',[])
        with self.assertRaisesRegex(ValueError,'newer cutover'):
            admin.rollback(self.db,second_db)
        admin.rollback(second_db,third_db)
        admin.rollback(self.db,second_db)
        for path,mode in [(self.db,'0'),(second_db,'1'),(third_db,'1')]:
            with closing(sqlite3.connect(path)) as db:
                self.assertEqual(storage.metadata(db)['readOnly'],mode)
