"""Check eviction and closing, including live WK helper processes."""
from compare import measure, here
import json, os, statistics, subprocess, tempfile, time
from pathlib import Path

before = measure.processes()
with tempfile.TemporaryDirectory(prefix='rr-scale-', dir='/tmp') as root:
    d = Path(root)
    env = dict(os.environ, SCALE_DIR=root, SCALE_VIEWER=os.environ['WEB_VIEWER'],
               CANVAS=os.environ['PR'], REDLEADER_CONFIG=str(d/'empty.yml'))
    proc = subprocess.Popen([env.get('SW_RUBY','ruby'), '-EUTF-8', str(here/'host.rb'),
                             '80', 'reclaim'], env=env)
    try:
        limit = time.monotonic()+210
        slot, phase, samples = 0, '', {}
        while time.monotonic()<limit:
            time.sleep(.1)
            if proc.poll() is not None:
                raise RuntimeError('fixture exited')
            if not (d/'samples').exists():
                continue
            lines = (d/'samples').read_text().splitlines(keepends=True)
            if slot<len(lines) and lines[slot].endswith('\n'):
                event = json.loads(lines[slot])
                slot += 1
                phase = event['phase']
                if phase=='started':
                    app = event['viewer']
                elif phase=='error':
                    raise RuntimeError(event)
                elif phase=='end':
                    assert event['mounted']==0 and event['archived']==80
                    break
                elif phase in ('three','eighty','empty'):
                    processes = measure.processes()
                    wk = [i for i,(_,name) in processes.items() if i not in before
                          and 'com.apple.WebKit.' in name and measure.coalition(i)==measure.coalition(app)]
                    assert any('WebContent' in processes[i][1] for i in wk)
                    groups = {'viewer':[app,*wk], 'ruby':[proc.pid]}
                    samples[phase] = dict(event, footprint=[])
            if phase in samples:
                reading = measure.sample(groups)
                samples[phase]['footprint'].append(round(sum(v[2] for v in reading.values()),2))
        else:
            raise TimeoutError(phase)
        for series in samples.values():
            series['median_mib'] = statistics.median(series['footprint'])
        print(json.dumps(samples))
    finally:
        (d/'stop').touch()
        proc.wait(timeout=30)
