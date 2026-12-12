#!/usr/bin/env python3
"""Loopback-only fault injector for the sync client contract tests."""
import argparse
import http.client
import ipaddress
import json
import os
import socket
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit


class Proxy(BaseHTTPRequestHandler):
    def log_message(self,*_):
        pass

    def next_fault(self):
        plan=self.server.plan
        with self.server.plan_lock:
            if not plan.is_file():
                return {}
            rules=json.loads(plan.read_text())
            for index,rule in enumerate(rules):
                if rule.get('method',self.command)==self.command and rule.get('path',self.path)==self.path:
                    rules.pop(index)
                    with tempfile.NamedTemporaryFile(dir=plan.parent,mode='w',delete=False) as f:
                        json.dump(rules,f)
                    os.replace(f.name,plan)
                    return rule
        return {}

    def handle_call(self):
        rule=self.next_fault()
        forwarded={}
        if rule.get('dropBefore'):
            self.connection.shutdown(socket.SHUT_RDWR)
            return
        raw=self.rfile.read(int(self.headers.get('Content-Length',0)))
        if 'status' in rule or 'body' in rule:
            status=int(rule.get('status',200))
            content=json.dumps(rule.get('body',{'reason':rule.get('reason','injected')})).encode()
            kind='application/json'
        else:
            conn=http.client.HTTPConnection(*self.server.upstream,timeout=15)
            try:
                headers={k:v for k,v in self.headers.items() if k.lower() not in ('host','connection','content-length')}
                conn.request(self.command,self.path,body=raw or None,headers=headers)
                reply=conn.getresponse()
                status=reply.status
                kind=reply.getheader('Content-Type','application/json')
                for key in ('Cache-Control','ETag','X-Instance-ID','X-Library-ID','X-Server-Time','Retry-After'):
                    if reply.getheader(key) is not None:
                        forwarded[key]=reply.getheader(key)
                content=reply.read()
            except OSError:
                status,kind,content=503,'application/json',b'{"reason":"upstream_unavailable"}'
            finally:
                conn.close()
        if rule.get('delay'):
            time.sleep(min(60,max(0,float(rule['delay']))))
        if rule.get('dropAfter'):
            self.connection.shutdown(socket.SHUT_RDWR)
            return
        if rule.get('malformed'):
            status,kind,content=200,'application/json',b'{"truncated":'
        if self.server.audit and self.path in ('/v1/state','/v1/changes'):
            try:
                snapshot=json.loads(content) if content else {}
            except ValueError:
                snapshot={}
            # Preserve protocol diagnostics without recording notes or authorization headers.
            print(json.dumps({'time':time.time(),'method':self.command,'path':self.path,'status':status,
                              'requestTag':self.headers.get('If-None-Match'),'responseTag':forwarded.get('ETag'),
                              'sessions':{s['id']:s['version'] for s in snapshot.get('sessions',[])},
                              'projects':{p['id']:p['version'] for p in snapshot.get('projects',[])},
                              'rewards':len(snapshot.get('rewards',[]))}),flush=True)
        self.send_response(status)
        self.send_header('Content-Type',kind)
        self.send_header('Content-Length',str(len(content)))
        if 'retryAfter' in rule:
            forwarded['Retry-After']=str(rule['retryAfter'])
        for key,value in forwarded.items():
            self.send_header(key,value)
        self.end_headers()
        try:
            self.wfile.write(content)
        except (OSError,TimeoutError):
            pass

    do_GET=do_POST=do_PUT=handle_call


def create_proxy(upstream,port,plan,audit=False):
    parsed=urlsplit(upstream)
    if parsed.scheme!='http' or not ipaddress.ip_address(parsed.hostname).is_loopback or not parsed.port or parsed.path not in ('','/'):
        raise ValueError('upstream must be an HTTP loopback IP address and explicit port')
    server=ThreadingHTTPServer(('127.0.0.1',port),Proxy)
    server.upstream=(parsed.hostname,parsed.port)
    server.plan=Path(plan)
    server.plan_lock=threading.Lock()
    server.audit=audit
    return server


if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--upstream',required=True)
    ap.add_argument('--port',required=True,type=int)
    ap.add_argument('--plan',required=True,type=Path)
    ap.add_argument('--audit',action='store_true',help='log status, conditional validators and entity revisions')
    opts=ap.parse_args()
    with create_proxy(opts.upstream,opts.port,opts.plan,opts.audit) as httpd:
        print(f'Mock contract proxy listening at http://127.0.0.1:{httpd.server_port}',flush=True)
        try:
            httpd.serve_forever()
        except KeyboardInterrupt:
            pass
