"""Run from examples/chat_canvas after building. Only fixtures, no real agents."""
import http.server
import json
import os
from pathlib import Path
import statistics
import subprocess
import sys
import tempfile
import threading
import time

sys.path.insert(0, str(Path('scale').resolve()))
import measure


class Demo(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith('/page/'):
            self.server.paths.append(self.path)
        body = self.server.html
        self.send_response(200)
        self.send_header('Content-Type', 'text/html; charset=utf-8')
        self.send_header('Cache-Control', 'no-store')
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def site(name):
    server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Demo)
    server.paths = []
    # The page must not inherit the desk's clipboard, file or IPC bridges.
    server.html = Path('browser_lab', name+'.html').read_bytes() + b'''<script>
      if (window.webkit?.messageHandlers?.preview || window.webkit?.messageHandlers?.chooseFolder) fetch('/page/bridge-leaked')
    </script>'''
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


def walk(directory):
    before = measure.processes()
    sites = [site('market'),site('board')]
    urls = ['http://127.0.0.1:'+str(s.server_port) for s in sites]
    env = dict(os.environ, SCALE_DIR=str(directory), REDLEADER_CONFIG=str(directory/'none'),
               SCALE_VIEWER=str(Path('.build/target/debug/rustyruby_program').resolve()),
               PREVIEW_WALK=json.dumps(urls))
    cmd = [env.get('SW_RUBY','ruby'),'-EUTF-8','-r','./activate.rb','scale/host.rb','8']
    proc = subprocess.Popen(cmd,env=env)
    samples = {}
    phase = ''
    try:
        until = time.monotonic()+120
        while time.monotonic()<until:
            time.sleep(.15)
            if proc.poll() is not None:
                raise RuntimeError('Viewer launcher exited')
            source = directory/'samples'
            if not source.exists():
                continue
            events = [json.loads(l) for l in source.read_text().splitlines(keepends=True) if l.endswith('\n')]
            if not events or events[-1]['phase'] in ('walk','started'):
                continue
            if events[-1]['phase']=='done':
                break
            if events[-1]['phase']=='error':
                raise RuntimeError(f"UI failed after {phase}: {events[-1]['data']['error']}")
            if phase!=events[-1]['phase']:
                phase = events[-1]['phase']
                app = events[0]['viewer']
                wk = [pid for pid,(_,name) in measure.processes().items()
                      if pid not in before and 'com.apple.WebKit.' in name
                      and measure.coalition(pid)==measure.coalition(app)]
                assert wk
                samples[phase] = {'helpers':len(wk),'mib':[]}
            samples[phase]['mib'].append(round(measure.sample({'viewer':[app,*wk]})['viewer'][2],1))
        else:
            raise TimeoutError(phase)
        for row in samples.values():
            row['median']=statistics.median(row['mib'])
        paths = [site.paths for site in sites]
        print(json.dumps(dict(samples=samples, requests=paths)),flush=True)
        assert '/page/bridge-leaked' not in sum(paths,[])
        assert paths[0].count('/page/0')==2
    finally:
        (directory/'stop').touch()
        proc.wait(timeout=25)
        for server in sites:
            server.shutdown()


with tempfile.TemporaryDirectory(dir='/tmp',prefix='rr-scale-') as tmp:
    walk(Path(tmp))
