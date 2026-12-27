// Durations are integer minutes. Times are offsets from local midnight of the wake day.
const mean = a => a.length ? Math.round(a.reduce((s,x)=>s+x,0)/a.length) : null
const pad = n => String(n).padStart(2,'0')
const clock = t => pad(Math.floor(((t%1440)+1440)%1440/60))+':'+pad(((t%60)+60)%60)
const dur = m => m==null?'暂无记录':(m>=60?Math.floor(m/60)+'小时':'')+(m%60||!m?m%60+(m>=60?'分':'分钟'):'')
const big = m => (m>=60?Math.floor(m/60)+'<small>小时</small>':'')+(m%60||!m?m%60+'<small>'+(m>=60?'分':'分钟')+'</small>':'')
const state = {idx:89,tab:'sleep',range:7,goal:480,metric:'sleep',chat:[]}
const stageNames = {awake:'清醒',rem:'快速眼动',core:'核心睡眠',deep:'深度睡眠'}
// Resolve simultaneous samples by priority, then merge only contiguous identical stages.
function normalize(samples){
  const valid=samples.filter(x=>x.to>x.from && Object.hasOwn(stageNames,x.stage))
  const times=Array.from(new Set(valid.flatMap(x=>[x.from,x.to]))).sort((a,b)=>a-b)
  const segments=[]
  for(let i=1;i<times.length;i++){
    const from=times[i-1],to=times[i]
    const best=valid.filter(x=>x.from<=from&&x.to>=to).sort((a,b)=>b.priority-a.priority || a.from-b.from || a.stage.localeCompare(b.stage))[0]
    if(!best)continue
    const prev=segments.at(-1)
    if(prev?.to===from && prev.stage===best.stage)prev.to=to
    else segments.push({from,to,stage:best.stage})
  }
  return segments
}
function nightStats(samples,bedStart){
  let segments=normalize(samples)
  while(segments[0]?.stage==='awake')segments.shift()
  while(segments.at(-1)?.stage==='awake')segments.pop()
  if(!segments.some(x=>x.stage!=='awake'))return {missing:true}
  const totals={core:0,rem:0,deep:0,awake:0}
  for(const x of segments)totals[x.stage]+=x.to-x.from
  const sleep=totals.core+totals.rem+totals.deep
  const startMin=segments[0].from,endMin=segments.at(-1).to
  const bed=endMin-Math.min(startMin,bedStart??startMin)
  const unknown=endMin-startMin-sleep-totals.awake
  return {...totals,segments,sleep,startMin,endMin,bed,unknown,eff:unknown?null:Math.round(100*sleep/bed),
    start:clock(startMin),end:clock(endMin),wakes:segments.filter(x=>x.stage==='awake').length,missing:false}
}
function demoNight(i,weekday){
  const k=89-i
  if([4,23,48,65].includes(k))return {missing:true}
  let seed=19754+i*613
  const pick=n=>{seed=seed*16807%2147483647;return seed%n}
  const weekend=weekday===6||weekday===0
  const late=k===2||i%11===0,broken=k===3||i%13===0
  const start=k===0?-18:late?99+pick(43):pick(81)-52+(weekend?30:0)
  const total=k===0?462:late?305+pick(43):broken?375+pick(28):400+pick(65)+(weekend?32:0)
  const gaps=k===0?[4,11,7]:broken?[12,9,24,8,6]:[2+pick(7),4+pick(9)]
  let cursor=start,used=0
  const samples=[]
  function add(stage,len){
    if(!(len>0))return
    samples.push({stage,from:cursor,to:cursor+len,priority:2})
    cursor+=len
  }
  for(let j=0;j<5;j++){
    const block=j===4?total-used:Math.floor(total/5)+pick(15)-7
    used+=block
    const deep=[30,24,16,8,0][j]+(j<4?pick(6):0),rem=Math.min(9+j*5+pick(6),block-deep-2)
    const core=block-deep-rem
    add('core',Math.floor(core*.45));add('deep',deep);add('core',core-Math.floor(core*.45))
    if(j===4&&gaps[4])add('awake',gaps[4])
    add('rem',rem);if(j<4&&gaps[j])add('awake',gaps[j])
  }
  const d=nightStats([...samples,{stage:'core',from:start,to:cursor,priority:1}],start-12)
  d.hr=d.segments.map((x,j)=>Math.round(56+({core:0,awake:12,rem:6,deep:-5})[x.stage]+4*Math.cos(i+j)))
  if(k%5!==1)Object.assign(d,{hrv:40+pick(26),breath:13+pick(4),oxygen:96+pick(4)})
  return d
}
function napStats(entries){
  const merged=normalize(entries.map(([from,len])=>({from,to:from+len,stage:'core',priority:1})))
  return merged.map(({from,to})=>({start:clock(from),end:clock(to),min:to-from}))
}
function makeDays(today=new Date(2026,11,27)){
  const data=[]
  const zero=Date.UTC(today.getFullYear(),today.getMonth(),today.getDate())
  for(let i=-30;i<90;i++){
    const day=new Date(zero+(i-89)*86400000),weekday=day.getUTCDay()
    const m=day.getUTCMonth()+1,n=day.getUTCDate(),k=89-i
    const naps=napStats(k===0?[[804,26],[982,12]]:k===1||k===4||i%3===0?[[797,24]]:k%7===0?[[780,22],[940,17]]:[])

    const d={date:day.toISOString().slice(0,10),label:m+'月'+n+'日 周'+'日一二三四五六'[weekday],short:m+'/'+n,weekday,
      naps,nap:naps.reduce((s,x)=>s+x.min,0),...demoNight(i,weekday)}
    const past=data.slice(-7).filter(x=>!x.missing)
    d.baseCount=past.length
    d.base=mean(past.map(x=>x.sleep)); d.usual=mean(past.map(x=>x.startMin))
    d.month=mean(data.slice(-30).filter(x=>!x.missing).map(x=>x.sleep))
    data.push(d)
  }
  return data
}
function assess(d,goal){
  if(d.missing)return
  d.delta=d.base==null?null:d.sleep-d.base
  d.parts=[['目标时长',Math.min(60,Math.round(d.sleep/goal*60)),60],
    ['睡眠连续性',Math.max(0,25-Math.round(d.awake/3)),25],
    ['入睡规律',d.usual==null?null:Math.max(0,15-Math.round(Math.abs(d.startMin-d.usual)/6)),15]]
  d.score=d.usual==null?null:d.parts.reduce((s,x)=>s+x[1],0)
  d.headline=d.sleep<goal-60?'睡得有点短':d.awake>40?'夜间清醒较久':d.sleep>=goal?'达到睡眠目标':'接近睡眠目标'
  d.reason=d.delta===null?'可比较的记录不足':d.delta===0?`和前 ${d.baseCount} 晚平均时长相同`:`比前 ${d.baseCount} 晚平均${d.delta>0?'多':'少'}睡了 ${dur(Math.abs(d.delta))}`
  d.tip=d.sleep<goal?`若 ${d.end} 起床，试试 ${clock(d.endMin-goal-d.awake-12)} 上床。`:'已经达到时长目标，今晚可以保持相近的作息。'
}
const historyDays=makeDays(),days=historyDays.slice(-90)
function recalc(){days.forEach(d=>assess(d,state.goal))}
recalc()
const current=()=>days[state.idx]
function summaries(){
  const list=days.slice(-state.range).filter(d=>!d.missing)
  const week=list.filter(d=>d.weekday>0&&d.weekday<6),rest=list.filter(d=>!week.includes(d))
  if(!list.length)return []
  const avg=a=>dur(mean(a.map(d=>d.sleep)))
  const at=mean(list.map(d=>d.startMin))
  return [{name:'工作日',value:avg(week),note:week.length+' 晚平均，按醒来日统计'},
    {name:'周末',value:avg(rest),note:rest.length+' 晚平均，不含小睡'},
    {name:'平均入睡',value:at===null?'暂无记录':clock(at),note:'入睡时间平均偏差 '+dur(mean(list.map(d=>Math.abs(d.startMin-at))))}]
}
