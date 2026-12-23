"""Measure the actual desktop against isolated Herdr PTYs. Run from examples/chat_canvas."""
import ctypes as c
import json, os, pathlib, statistics, subprocess, sys, tempfile, time

lib = c.CDLL('/usr/lib/libproc.dylib')
timebase = (c.c_uint32 * 2)()
c.CDLL(None).mach_timebase_info(timebase)
tick = timebase[0] / timebase[1] / 1e9

def processes():
    lines = subprocess.check_output(['ps','-axo','pid=,ppid=,comm=']).decode().splitlines()
    return {int(pid):(int(ppid),cmd) for pid,ppid,cmd in (line.split(None,2) for line in lines)}

def coalition(pid):
    # macOS PROC_PIDCOALITIONINFO, resource coalition slot.
    data = (c.c_uint64 * 8)()
    if lib.proc_pidinfo(pid,20,0,data,c.sizeof(data))<=0:
        return None
    return data[0]

def sample(groups):
    result={}
    for name, pids in groups.items():
        cpu=memory=footprint=0
        for pid in pids:
            # struct rusage_info_v2 in sys/resource.h. Convert Mach ticks.
            data = (c.c_uint64 * 64)()
            if lib.proc_pid_rusage(pid,2,data)!=0:
                raise RuntimeError(f'{name} lost process {pid}')
            cpu += (data[2]+data[3])*tick
            memory += data[8]/1048576
            footprint += data[9]/1048576
        result[name]=(cpu,memory,footprint)
    return result

def summarize(samples,start,end):
    metrics={}
    for name in samples[0]:
        cpu=samples[-1][name][0]-samples[0][name][0]
        if name=='host':
            cpu+=end['child_cpu']-start['child_cpu']
        metrics[name]={'cpu':round(cpu*100/(end['at']-start['at']),2),
                       'rss':round(statistics.mean(s[name][1] for s in samples),2),
                       'footprint':round(statistics.mean(s[name][2] for s in samples),2)}
    for key in ['cpu','rss','footprint']:
        metrics[key]=round(sum(v[key] for v in metrics.values() if isinstance(v,dict)),2)
    metrics['samples']=len(samples)
    metrics['seconds']=round(end['at']-start['at'],2)
    return metrics

def run(n,viewer):
    before=processes()
    with tempfile.TemporaryDirectory(dir='/tmp',prefix='rr-scale-') as root:
        d=pathlib.Path(root)
        env=dict(os.environ,SCALE_DIR=root,SCALE_VIEWER=str(viewer))
        proc=subprocess.Popen([os.environ.get('SW_RUBY','ruby'),
                               '-EUTF-8','scale/host.rb',str(n)],env=env)
        try:
            started=time.monotonic()
            stage=None
            result={'sessions':n}
            while time.monotonic()-started<170:
                if proc.poll() is not None:
                    raise RuntimeError('Benchmark exited early')
                time.sleep(.2)
                if not (d/'samples').exists():continue
                events=[json.loads(l) for l in (d/'samples').read_text().splitlines()]
                if not events:continue
                new=events[-1]['phase']
                if new=='error': raise RuntimeError(events[-1])
                if new=='started':continue
                if stage!=new:
                    if new=='return':
                        listing=processes()
                        groups['host']=[proc.pid]+[pid for pid,(ppid,cmd) in listing.items() if ppid==proc.pid and pid!=app]
                        result['retained_host_processes']=len(groups['host'])
                    elif stage is not None:
                        samples.append(sample(groups))
                        result[stage]=summarize(samples,events[-2],events[-1])
                        if events[-1]['data']['frames']!=3:
                            raise RuntimeError('Unexpected number of mounted panes')
                    elif new=='idle':
                        app=events[0]['viewer']
                        listing=processes()
                        wk=[pid for pid,(_,cmd) in listing.items() if pid not in before
                            and 'com.apple.WebKit.' in cmd and coalition(pid)==coalition(app)]
                        if not any('WebContent' in listing[p][1] for p in wk):raise RuntimeError('WebKit not identified')
                        children=[pid for pid,(ppid,cmd) in listing.items() if ppid==proc.pid and pid!=app]
                        groups={'viewer':[app,*wk],'host':[proc.pid,*children],'herdr':events[0]['runtime']}
                        result['processes']={k:len(v) for k,v in groups.items()}
                        result['frames']=events[-1]['data']['frames']
                    if new=='end':
                        times=sorted(events[-1]['data']['timings'])
                        result['jump_ms']={'median':round(statistics.median(times),2),'p95':round(times[18],2)}
                        return result
                    stage=new
                    samples=[]
                    step=-1
                    began=time.monotonic()
                # Attaching another terminal retires the previous hc client.
                # Only compare stable cohorts on either side of the walk.
                if stage=='walk':continue
                samples.append(sample(groups))
                if stage=='active':
                    second=int(time.monotonic()-began)
                    if second!=step:
                        step=second
                        for journal in d.glob('*.jsonl'):
                            update={'at':time.time(),'type':'working'} if step%2==0 else {'at':time.time(),'type':'stop','text':'Completed'}
                            with journal.open('a') as f: print(json.dumps(update),file=f)
            raise RuntimeError('Timed out')
        finally:
            (d/'stop').touch()
            proc.wait(timeout=30)

if __name__=='__main__':
    viewer=pathlib.Path('.build/target/debug/rustyruby_program').resolve()
    for count in map(int,sys.argv[1:] or [5,10,20,40,80]):
        print(json.dumps(run(count,viewer)),flush=True)
