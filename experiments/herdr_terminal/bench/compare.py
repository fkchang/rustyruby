"""Drive one disposable trial. Reuse Red Leader's macOS process counters."""
import json
import os
from pathlib import Path
import statistics
import subprocess
import sys
import tempfile
import time

canvas = Path(os.environ['CANVAS']).resolve()
sys.path.insert(0, str(canvas / 'scale'))
import measure

here = Path(__file__).resolve().parent
POLL_SECONDS = .012
SAMPLE_SECONDS = .1
TIMEOUT_SECONDS = 220


def cohorts(web, before, app, host, runtime):
    listing = measure.processes()
    helpers = []
    if web:
        helpers = [pid for pid, (_, command) in listing.items()
                   if pid not in before and 'com.apple.WebKit.' in command
                   and measure.coalition(pid) == measure.coalition(app)]
        if not any('WebContent' in listing[pid][1] for pid in helpers):
            raise RuntimeError('WebKit not identified')
    bridges = [pid for pid, (parent, _) in listing.items()
               if parent in (app, host) and pid != app]
    return {'viewer': [app, *helpers], 'host': [host, *bridges], 'herdr': runtime}


def finish(result, cpu_start, cpu_end, elapsed, samples, extra):
    usage = {key: (value[0] - cpu_start[key][0]) * 100 / elapsed
             for key, value in cpu_end.items()}
    result['seconds'] = round(elapsed, 3)
    result['cpu'] = round(sum(usage.values()), 2)
    result['cpu_split'] = {key: round(value, 2) for key, value in usage.items()}
    if samples:
        result['mib'] = {key: round(statistics.median(s[key][2] for s in samples), 2)
                         for key in cpu_end}
        result['viewer_range'] = [round(f(s['viewer'][2] for s in samples), 2)
                                  for f in (min, max)]
    result.update(extra)


def record(proc, path, before, kind, count):
    report = dict(sessions=count, kind=kind)
    deadline = time.monotonic() + TIMEOUT_SECONDS
    cursor, last_poll = 0, 0
    memory = []
    last = None
    while time.monotonic() < deadline:
        time.sleep(POLL_SECONDS)
        if proc.poll() is not None:
            raise RuntimeError('Host exited')
        if last in ('idle', 'history') and time.monotonic() - last_poll >= SAMPLE_SECONDS:
            last_poll = time.monotonic()
            memory.append(measure.sample(groups))
        if not path.exists():
            continue
        lines = path.read_text().splitlines(keepends=True)
        if len(lines) <= cursor or not lines[cursor].endswith('\n'):
            continue
        event = json.loads(lines[cursor])
        cursor += 1
        phase = event.pop('phase')
        print(count, kind, phase, file=sys.stderr, flush=True)
        if phase == 'error':
            raise RuntimeError(event)
        if phase == 'started':
            app, runtime = event['viewer'], event['runtime']
            continue
        if phase == 'idle':
            if (event['cols'], event['rows'], event['mounted']) != (80, 32, 3):
                raise RuntimeError(event)
            groups = cohorts(kind != 'gpui', before, app, proc.pid, runtime)
            report['processes'] = {k: len(v) for k, v in groups.items()}
            report.update(event)
        sample = measure.sample(groups)
        tick = time.monotonic()
        if last:
            finish(report[last], old, sample, tick - start, memory, event)
            memory = []
        if phase == 'end':
            if kind == 'gpui' and report['scroll']['offset'] != 360:
                raise RuntimeError('Scroll distance mismatch')
            if kind != 'gpui' and event['gpu'] != (kind == 'webgl'):
                raise RuntimeError('Unexpected xterm renderer')
            return report
        report[phase] = {'mib': {k: round(v[2], 2) for k, v in sample.items()}}
        start, old, last = tick, sample, phase
    raise TimeoutError(report)


def run(count, kind):
    with tempfile.TemporaryDirectory(prefix='rr-scale-', dir='/tmp') as root:
        directory = Path(root)
        before = measure.processes()
        viewer = os.environ['GP_VIEWER' if kind == 'gpui' else 'WEB_VIEWER']
        config = str(directory / 'empty.yml')
        env = dict(os.environ, SCALE_DIR=root, SCALE_VIEWER=viewer,
                   REDLEADER_CONFIG=config, RUSTYCANVAS_CONFIG=config)
        cmd = [env.get('SW_RUBY', 'ruby'), '-EUTF-8', str(here / 'host.rb'), str(count), kind]
        proc = subprocess.Popen(cmd, env=env)
        try:
            return record(proc, directory / 'samples', before, kind, count)
        finally:
            (directory / 'stop').touch()
            proc.wait(timeout=30)


if __name__ == '__main__':
    for n in map(int, sys.argv[2:]):
        print(json.dumps(run(n, sys.argv[1])), flush=True)
