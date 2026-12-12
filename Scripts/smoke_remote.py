#!/usr/bin/env python3
"""Exercise a configured workspace with a one-use code supplied on stdin or at the terminal."""
import argparse
import getpass
import hashlib
import ipaddress
import json
import sys
import time
import uuid
from datetime import datetime,timezone
from pathlib import Path
from urllib.request import Request,urlopen,HTTPRedirectHandler,build_opener
from urllib.error import HTTPError
from urllib.parse import urlsplit

from measure_server import image


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self,*args,**kwargs):
        return None


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--url',required=True)
    parser.add_argument('--expect-library',required=True,help='workspace ID approved for this check')
    parser.add_argument('--write-demo',action='store_true',help='create one named project, completed session and scene PNG')
    parser.add_argument('--local',action='store_true',help='loopback rehearsal only')
    parser.add_argument('--output',type=Path)
    opts=parser.parse_args()
    u=urlsplit(opts.url)
    if not u.hostname or u.username or u.password or u.query or u.fragment or u.path not in ('','/'):
        parser.error('use a server origin')
    if opts.local:
        if u.scheme not in ('http','https') or not ipaddress.ip_address(u.hostname).is_loopback:
            parser.error('use a loopback IP for --local')
    elif u.scheme!='https':
        parser.error('remote smoke requires HTTPS')
    code=getpass.getpass('一次性设备配对码：') if sys.stdin.isatty() else sys.stdin.readline().strip()
    if not code:
        parser.error('one-time pairing code required')
    hdr={}
    steps=[]
    opener=build_opener(NoRedirect())
    def call(method,path,body=None,anonymous=False):
        headers={} if anonymous else dict(hdr)
        if isinstance(body,dict):
            headers['Content-Type']='application/json'
            body=json.dumps(body).encode()
        req=Request(opts.url.rstrip('/')+path,data=body,headers=headers,method=method)
        try:
            reply=opener.open(req,timeout=10)
        except HTTPError as error:
            reply=error
        with reply:
            data=reply.read()
            return reply.status,json.loads(data) if reply.headers.get_content_type()=='application/json' else data
    def need(cond,message):
        if not cond: raise RuntimeError(message)
    identity=call('GET','/v1/identity')[1]['identity']
    need(identity['libraryID']==opts.expect_library, 'wrong workspace; pairing was not attempted')
    need(opts.local or identity['environment']=='production','remote smoke requires production workspace identity')
    need(call('GET','/health/ready')[1]['ready'],'service not ready')
    need(call('GET','/v1/state')[0]==401,'anonymous request was accepted')
    status,paired=call('POST','/v1/pair',dict(code=code,deviceName='时景受控冒烟'))
    need(status==200 and identity==paired['identity'],'pairing/identity check failed')
    hdr.update(Authorization='Bearer '+paired['token'])
    hdr['X-Library-ID']=identity['libraryID']
    hdr['X-Instance-ID']=identity['serverInstanceID']
    steps.extend(['ready','anonymous_denied','paired'])
    code,snap=call('GET','/v1/state')
    need(code==200 and snap['identity']==identity,'authenticated state failed')
    steps.append('authenticated_read')
    run=str(uuid.uuid4())
    if opts.write_demo:
        need(not any(s['phase'] in ('paused','running') for s in snap['sessions']),'workspace has an active session')
        def change(entity):
            op={'id':str(uuid.uuid4()),'session' if 'phase' in entity else 'project':entity}
            code,res=call('POST','/v1/changes',op)
            need(code==200 and res['ackID']==op['id'] and res['ackVersion']==entity['version'],'change failed: '+str(code))
            return op,res
        p=dict(id='smoke-p-'+run,name='部署验收 '+run[:8],cat='栗子',coat='honey',version=1)
        _,reply=change(p)
        # Use server wall time for the anchor, local monotonic time for elapsed intervals.
        start=reply['serverTime']
        t0=time.monotonic()
        s=dict(id='smoke-s-'+run,version=1,projectID=p['id'],phase='running',started=start,duration=1,task='部署验证',tags=[],note='',pauses=[])
        change(s)
        data=image(1)
        digest=hashlib.sha256(data).hexdigest()
        path='/v1/files/'+digest
        need(call('PUT',path,data)[0]==200 and call('GET',path)==(200,data),'file checksum or round-trip failed')
        time.sleep(max(0,1.05-(time.monotonic()-t0)))
        done=dict(s,version=2,phase='completed',ended=start+1,note='远端读写通过',scenePhoto=digest)
        op,reply=change(done)
        code,again=call('POST','/v1/changes',op)
        need(code==200 and again['ackID']==op['id'],'receipt replay failed')
        need(sum(r['sessionID']==s['id'] for r in again['rewards'])==1,'reward mismatch')
        need(sum(x['id']==s['id'] and x['note']==done['note'] for x in again['sessions'])==1,'record mismatch')
        steps.extend(['project_created','start','file_round_trip','finish','idempotent_replay','one_reward'])
    result=dict(type='actual_local' if opts.local else 'actual_online',result='PASS',scope='service/HTTP only',
                checkedAt=datetime.now(timezone.utc).isoformat(),identity=identity,deviceID=paired['deviceID'],steps=steps)
    if opts.write_demo: result['sampleProjectID']=p['id']
    rendered=json.dumps(result,ensure_ascii=False,indent=2)
    if opts.output:
        with opts.output.open('x') as out: out.write(rendered+'\n')
    print(rendered)


if __name__=='__main__':
    main()
