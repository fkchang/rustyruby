# Regenerate the self-contained local comparison after a benchmark.
require 'json'
rows = File.readlines(ARGV.fetch(0)).map { |line| JSON.parse(line) }.sort_by { |row| row.fetch('sessions') }
abort 'Expected all five session counts' unless rows.map { |row| row['sessions'] } == [5,10,20,40,80]
puts DATA.read.sub('MEASUREMENTS') { JSON.generate(rows).gsub('<','\\u003c') }
__END__
<!doctype html><html lang="en"><meta charset="utf-8"><title>RustyRuby · Session scaling</title>
<meta name="viewport" content="width=device-width">
<style>
body{margin:4% auto;padding:0 3%;max-width:1100px;background:#f5f7f4;color:#1b3837;font:16px/1.55 system-ui}
h1{font-size:clamp(30px,5vw,54px);letter-spacing:-.04em;line-height:1.1;margin:12px 0}
h2{font-size:20px;margin:0 0 6px}p{max-width:85ch}small{color:#576d69}select{font:inherit;border:1px solid #b0c7be;background:white;color:inherit;padding:6px 10px;border-radius:7px}
header,.legend{display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:wrap}
section{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,390px),1fr));gap:16px;margin:20px 0}
article,.scroll{background:white;padding:20px;border-radius:14px;border:1px solid #dce5df}
svg{display:block;width:100%;overflow:visible}text{font:13px system-ui;fill:#506962}.legend{justify-content:flex-start;font-size:14px}
i{display:inline-block;height:10px;width:10px;border-radius:50%;margin-right:6px}
.scroll{overflow:auto}table{width:100%;font-variant-numeric:tabular-nums;border-collapse:collapse;text-align:right}td,th{padding:9px 12px;border-bottom:1px solid #dce5df}
th{font-size:13px}td:first-child,th:first-child{text-align:left}td{white-space:nowrap}
aside{border-left:4px solid #d19440;padding:4px 15px;margin-top:24px;background:#fbf4e6}
</style>
<small>RUSTYRUBY &nbsp; / &nbsp; SPIKE 3.5 &nbsp; / &nbsp; MACOS ARM64</small>
<h1>From 5 to 80 live terminals</h1>
<p>Each session ran a real Herdr terminal with a lightweight stand-in for Claude. The desktop kept the three most recently used panes mounted. The last reading follows a visit to every tab.</p>
<header><label>Processes <select id=part><option value="">Whole stack</option><option value="viewer">GPUI + WebKit</option><option value="host">Ruby host + clients</option><option value="herdr">Herdr + terminals</option></select></label>
<label>Memory <select id=metric><option value="footprint">Physical footprint</option><option value="rss">Resident set (RSS)</option></select></label></header>
<section><article><h2>Memory · MiB</h2><div id=memory></div></article><article><h2>CPU · % of one core</h2><div id=cpu></div></article></section>
<div class=legend><span><i style="background:#207567"></i>Idle</span><span><i style="background:#4053b1"></i>Search + updates</span><span><i style="background:#b55d1d"></i>Idle after visiting all tabs</span></div>
<p id=summary></p><div class=scroll><table><thead><tr><th>Sessions</th><th>Idle<br>MiB</th><th>Active<br>MiB</th><th>After<br>MiB</th><th>Idle<br>CPU</th><th>Active<br>CPU</th><th>After<br>CPU</th><th>Jump<br>median</th><th>Jump<br>p95</th></tr></thead><tbody></tbody></table></div>
<aside><p>Jump timings always cover the complete search path. No model inference, Claude processes, MCP servers, real user transcripts or external GEA queries ran in this test. Actual agent sessions will cost more.</p></aside>
<p><small>One fresh launch per size. Eight seconds idle, then about ten seconds of one background event per session per second and two searches per second. After switching through every tab, two seconds to settle, then five seconds idle. CPU uses cumulative process time. Memory averages samples about 200 ms apart. Summed RSS can count shared pages repeatedly. These are short samples, not peak measurements or a leak test.</small></p>
<script>
const rows=MEASUREMENTS
const stages=['idle','active','return']
const colors=['#207567','#4053b1','#b55d1d']
const part=document.querySelector('#part'),metric=document.querySelector('#metric')
const value=(r,s,m)=>(part.value?r[s][part.value]:r[s])[m]
function chart(field,id){
 const max=Math.max(...rows.flatMap(r=>stages.map(k=>value(r,k,field))))
 const unit=10**Math.floor(Math.log10(max/4))
 const top=Math.ceil(max/4/unit)*unit*4
 const x=r=>48+(r.sessions-5)*385/75,y=n=>209-185*n/top
 let body=''
 for(let i=0;i<=4;i++){
   let v=i*top/4
   body+='<path stroke="#dae4e1" d="M48 '+y(v)+'h385"/><text x="39" y="'+(y(v)+4)+'" text-anchor="end">'+Number(v.toFixed(2))+'</text>'
 }
 for(const r of rows)body+='<text text-anchor="middle" x="'+x(r)+'" y="232">'+r.sessions+'</text>'
 for(const [i,s] of stages.entries()){
   body+='<polyline stroke="'+colors[i]+'" stroke-width="2.5" fill="none" points="'+rows.map(r=>x(r)+','+y(value(r,s,field))).join(' ')+'"/>'
   for(const r of rows)body+='<circle cx="'+x(r)+'" cy="'+y(value(r,s,field))+'" r="4" fill="'+colors[i]+'"><title>'+r.sessions+' sessions · '+s+' · '+value(r,s,field)+'</title></circle>'
 }
 document.querySelector(id).innerHTML='<svg viewBox="0 0 454 262">'+body+'<text x="240" y="256" text-anchor="middle">Sessions</text></svg>'
}
function show(){
 chart(metric.value,'#memory');chart('cpu','#cpu')
 const data=(r,m)=>stages.map(s=>value(r,s,m).toFixed(1)+(m==='cpu'?'%':''))
 document.querySelector('tbody').innerHTML=rows.map(r=>'<tr>'+[r.sessions,...data(r,metric.value),...data(r,'cpu'),r.jump_ms.median+' ms',r.jump_ms.p95+' ms'].map(v=>'<td>'+v+'</td>').join('')+'</tr>').join('')
 document.querySelector('#summary').textContent='At 80 sessions, '+part.selectedOptions[0].text.toLowerCase()+' memory averaged '+value(rows[4],'idle',metric.value).toFixed(1)+' MiB at idle and '+value(rows[4],'return',metric.value).toFixed(1)+' MiB after visiting every tab.'
}
part.onchange=metric.onchange=show;show()
</script></html>
