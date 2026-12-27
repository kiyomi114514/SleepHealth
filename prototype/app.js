const app=document.querySelector('#app'),sheet=document.querySelector('#sheet')
const esc=_subEsc
const line=(label,value,act='')=>`<${act?'button':'div'} class="line" ${act?`data-act="${act}"`:''}><span>${label}</span><strong>${value}${act?icon('right',16):''}</strong></${act?'button':'div'}>`
const subtitle=t=>`<h3>${t}</h3>`
const note=t=>`<p class="note">${t}</p>`
function trendGraph(){
  const field=state.metric==='bed'?'startMin':state.metric
  const list=days.slice(-state.range)
  const vals=list.filter(d=>!d.missing).map(d=>d[field])
  if(!vals.length)return note('所选时段暂无夜间记录。')
  const fmt=x=>field==='startMin'?clock(x):field==='score'?x+' 分':dur(x)
  const lo=field==='startMin'?Math.min(-90,...vals):0
  const hi=field==='startMin'?Math.max(180,...vals):field==='score'?100:Math.max(60,Math.ceil(Math.max(...vals)/60)*60)
  const ticks=[hi,(hi+lo)/2,lo]
  return `<div class="average">${fmt(mean(vals))} <span>平均 · ${vals.length} 晚有记录</span></div>
    <div class="bars">${ticks.map((t,i)=>`<span class="tick" style="top:${50*i}%">${fmt(t)}</span>`).join('')}
    ${list.map((d,i)=>{
      const text=d.missing?'无记录':fmt(d[field])
      const label=state.range===7||[0,Math.floor(list.length/2),list.length-1].includes(i)
      return `<button data-act="day" data-value="${90-list.length+i}" title="${d.label} ${text}" aria-label="${d.label} ${text}" ${d.missing?'class="gap"':''}>
      <i style="height:${d.missing?0:100*(d[field]-lo)/(hi-lo)}%"></i>${label?`<span>${d.short}</span>`:''}</button>`
    }).join('')}</div>${note('按醒来日统计，空缺不计入均值。'+(field==='startMin'?'作息取每晚入睡时间。':'零星小睡另计。'))}`
}
function timeline(d){
  const y={awake:9,rem:33,core:57,deep:81}
  const pos=t=>(t-d.startMin)/(d.endMin-d.startMin)*100
  const yHR=x=>Math.max(1,Math.min(27,72-x))
    const steps=d.segments.map((s,i)=>{
    const prev=d.segments[i-1]
    return (prev?`<i class="link" style="left:${pos(s.from)}%;top:${Math.min(y[prev.stage],y[s.stage])}%;height:${Math.abs(y[prev.stage]-y[s.stage])}%"></i>`:'')+`<i class="block" style="left:${pos(s.from)}%;width:${pos(s.to)-pos(s.from)}%;top:${y[s.stage]}%;background:var(--${s.stage})"></i>`
  }).join('')
  return `<div class="scrub"><div class="plot">${Object.entries(y).map(([k,v])=>`<span style="top:${v}%">${stageNames[k]}</span>`).join('')}${steps}
    <svg class="pulse" viewBox="0 0 100 28" preserveAspectRatio="none"><polyline points="${d.segments.map((s,i)=>`${pos(s.from)},${yHR(d.hr[i])} ${pos(s.to)-.2},${yHR(d.hr[i])}`).join(' ')}" fill="none" stroke="currentColor" stroke-width="1.6" vector-effect="non-scaling-stroke"/></svg>
    <i id="pointer"></i><input id="seek" aria-label="拖动查看睡眠阶段和心率" type="range" min="0" max="${d.endMin-d.startMin-1}" value="0">
    <div class="ends"><span>${d.start}</span><span>${d.end}</span></div></div></div>
    <output id="readout"></output>${note('拖动时间轴查看阶段和模拟心率。')}`
}
function scrub(input){
  const d=current(),t=d.startMin+Number(input.value)
  const i=d.segments.findIndex(s=>s.from<=t&&s.to>t)
  const s=d.segments[i]
  document.getElementById('pointer').style.left=100*input.value/(d.endMin-d.startMin)+'%'
  const text=!s?`${clock(t)} · 该时段暂无记录`:`${clock(t)} · ${stageNames[s.stage]} · ${d.hr[i]} 次/分`
  input.setAttribute('aria-valuetext',text)
  document.getElementById('readout').innerHTML=(s?dot(s.stage):'')+text
}
function detail(d){
  return `<p class="intro">${d.label}　${d.start} – ${d.end}</p>
    <div class="detail-val">${big(d.sleep)}</div>
    ${line('睡眠评分',d.score==null?'数据不足':d.score+' 分','score')}${timeline(d)}
    ${order.map(k=>line(dot(k)+stageNames[k],dur(d[k])+(k==='awake'?' · '+d.wakes+' 次':' · '+Math.round(100*d[k]/d.sleep)+'%'))).join('')}
    ${line('卧床时间',dur(d.bed))}${line('睡眠效率',d.eff==null?'数据不足':d.eff+'%')}
    ${note('睡眠效率 = 实际睡眠 ÷ 卧床时间。阶段占比按实际睡眠计算，清醒与小睡均不计入。')}
    ${subtitle('夜间生理数据')}${line('心率范围',Math.min(...d.hr)+'–'+Math.max(...d.hr)+' 次/分')}
    ${d.hrv?line('心率变异性',d.hrv+' 毫秒')+line('呼吸频率',d.breath+' 次/分')+line('血氧饱和度',d.oxygen+'%'):note('这晚没有 HRV、呼吸和血氧记录。')}
    ${line('零星小睡',d.nap?dur(d.nap):'无记录','naps')}
    ${note('来源为合成数据，未连接 Apple 健康。')}`
}
function score(d){
  if(d.score==null)return note('可比较的夜间记录不足，暂不评分。')
  return `<div class="detail-val">${d.score}<small> 分</small></div>${note('这是演示用评分，帮助理解各项变化，不作医学判断。')}
    ${d.parts.map(([k,v,m],i)=>line(k,`${v} / ${m}`)+note([`睡了 ${dur(d.sleep)}，按达到 ${dur(state.goal)} 目标的比例计分，最高 60 分。`,`夜间清醒 ${d.awake} 分钟，每 3 分钟扣 1 分。`,`入睡时间与前 ${d.baseCount} 晚平均 ${clock(d.usual)} 相差 ${Math.abs(d.usual-d.startMin)} 分钟，每 6 分钟扣 1 分。`][i])).join('')}
    ${note('各项四舍五入，最低为 0 分。白天小睡不影响夜间评分。')}`
}
function napSheet(d){
  return `<p class="intro">${d.label} · 白天</p>${d.nap?`<div class="detail-val">${big(d.nap)}</div>`+d.naps.map(x=>line(`${icon('sun',17)} ${x.start} – ${x.end}`,dur(x.min))).join(''):note('当天没有小睡记录。')}
  ${note('下午每次小睡单独列出，不计入夜间睡眠、评分和夜间均值。')}`
}
function respond(d,q){
  const recent=historyDays.slice(state.idx+24,state.idx+31).filter(x=>!x.missing)
  if(/午睡|小睡/.test(q))return d.nap?`当天共有 ${d.naps.length} 次小睡，合计 ${dur(d.nap)}。夜间时长不包含这部分。`:'当天没有小睡记录。'
  if(!recent.length)return "最近 7 天没有可用的夜间记录。"
  const week=`最近 7 天有 ${recent.length} 晚记录，平均睡了 ${dur(mean(recent.map(x=>x.sleep)))}。`
  if(d.missing)return '当晚没有睡眠记录。'+week
  if(/深睡/.test(q)){
    const values=historyDays.slice(state.idx+23,state.idx+30).filter(x=>!x.missing).map(x=>x.deep)
    return `当晚深睡 ${dur(d.deep)}，占睡眠的 ${Math.round(100*d.deep/d.sleep)}%。`+(values.length?`此前 ${values.length} 晚平均深睡 ${dur(mean(values))}。`:'此前没有足够记录可比较。')
  }
  if(/规律|作息/.test(q))return d.usual==null?'可比较的入睡记录不足。':`这晚 ${d.start} 入睡，前 ${d.baseCount} 晚平均 ${clock(d.usual)}。最近有记录的 ${recent.length} 晚，最早 ${clock(Math.min(...recent.map(x=>x.startMin)))} 入睡，最晚 ${clock(Math.max(...recent.map(x=>x.startMin)))}。`
  if(/周|趋势|近期|最近/.test(q))return week+`其中最长 ${dur(Math.max(...recent.map(x=>x.sleep)))}，最短 ${dur(Math.min(...recent.map(x=>x.sleep)))}。`
  if(/几点|今晚|建议/.test(q))return `你的目标是 ${dur(state.goal)}。${d.tip}`
  if(/清醒|醒来|中断/.test(q))return `这晚中途清醒 ${d.wakes} 次，共 ${d.awake} 分钟。实际睡眠为 ${dur(d.sleep)}。`
  return `本地演示仅支持时长、深睡、作息、清醒和小睡等问题。${d.label} 夜间睡了 ${dur(d.sleep)}。${d.tip}`
}
function report(d){
  return `<p class="intro">${d.label} · 本地模拟解读</p>${d.missing?note(respond(d,'最近')):`
    ${subtitle(d.headline)}<p>实际睡眠 ${dur(d.sleep)}，${d.reason}。夜间清醒 ${d.wakes} 次，共 ${d.awake} 分钟。</p>
    ${line('查看评分依据',d.score==null?'数据不足':d.score+' 分','score')}
    ${subtitle('和往常相比')}<p>${respond(d,'规律')}${d.month==null?'':`此前 30 天平均每晚睡 ${dur(d.month)}。`}</p>
    ${subtitle('今晚建议')}<p>${d.tip}</p>${note('按目标时长、这晚的清醒时间和示例入睡准备时间 12 分钟估算。')}`}
    <button class="primary" data-act="ai">${icon('spark',18)} 问问 AI 顾问</button>`
}
function calendarPage(){
  let html=''
  days.forEach((d,i)=>{
    if(!i||d.date.slice(8)==='01'){
      if(i)html+='</div>'
      html+=`<h3>${d.date.slice(0,4)} 年 ${Number(d.date.slice(5,7))} 月</h3><div class="calendar">${[...'一二三四五六日'].map(x=>`<small>${x}</small>`).join('')}${'<span></span>'.repeat((d.weekday+6)%7)}`
    }
    html+=`<button data-act="pick" data-value="${i}" class="${i===state.idx?'selected':''}${d.missing?' absent':''}" aria-label="${d.label}${d.missing?' 缺测':''}">${+d.date.slice(8)}</button>`
  })
  return `${note('带短线的日期缺少夜间记录。')}${html}</div>`
}
function settings(){
  return `${line('夜间睡眠目标',dur(state.goal),'goal')}
    ${line('外观','跟随系统')}${line('Apple 健康','演示说明','health')}
    ${line('AI 模型与密钥','本地模拟','model')}
    ${line('隐私与数据','查看','privacy')}
    ${note('眠记 · 离线设计稿 V1。全部为模拟数据，刷新后恢复默认设置。')}`
}
function goalPage(){
  return `<label for="goal">夜间睡眠目标</label><output id="target">${dur(state.goal)}</output>
    <input id="goal" type="range" min="300" max="660" step="15" value="${state.goal}">
    ${note('保存后重新计算评分和今晚建议，小睡不抵扣目标。')}<button data-act="save" class="primary">保存目标</button>`
}
const screens={
  detail:['睡眠详情',detail],naps:['零星小睡',napSheet],score:['评分依据',score],date:['选择日期',calendarPage],
  settings:['设置',settings],report:['睡眠报告',report],goal:['睡眠目标',goalPage],
  health:['Apple 健康',()=>note('当前使用 90 天演示数据。原生版将在你授权后只读访问睡眠记录。')],
  model:['AI 模型与密钥',()=>note('演示版使用本地规则，没有接入模型，不需要填写密钥。原生版计划使用 DeepSeek Flash，密钥将保存至系统钥匙串。')],
  privacy:['隐私与数据',()=>note('对话与目标仅保存在当前页面内存中，不联网。关闭页面或刷新会清空。')+`<button class="primary" data-act="reset">重置设计稿</button>`]
}
let stack=[]
function modal(name,back=false){
  const d=current()
  if(d.missing&&['detail','score'].includes(name))name='report'
  if(!sheet.open)stack=[]
  if(!back)stack.push(name)
  const [title,view]=screens[name]
  sheet.innerHTML=`<div class="sheet-top">${stack.length>1?`<button class="iconbtn" aria-label="返回" data-act="back">${icon('left')}</button>`:''}<h2 id="sheetTitle">${title}</h2><button aria-label="关闭" data-act="close" class="iconbtn">${icon('close')}</button></div>
    <div class="content">${view(d)}</div>`
  if(!sheet.open)sheet.showModal()
  sheet.scrollTop=0
  if(name==='detail')scrub(document.getElementById('seek'))
  if(name==='date')sheet.querySelector('.selected').scrollIntoView({block:'center'})
}
function render(top=false){
  app.innerHTML=header()+`<main>${state.tab==='sleep'?home(current()):state.tab==='trend'?trendPage():aiPage(current())}</main>`
  if(top)window.scrollTo(0,0)
}
function ask(q,retry=false){
  q=q.trim().slice(0,150)
  if(!q)return
  const a=respond(current(),q)
  if(retry)state.chat.pop()
  state.chat.push({q,a:retry ? a+' '+(current().missing?'这晚不计入均值。':'本次参考的夜间时段为 '+current().start+' 至 '+current().end+'。') : a})
  render()
  document.querySelector('.ai-composer').scrollIntoView({block:'end'})
}
document.addEventListener('submit',e=>{
  e.preventDefault()
  if(e.target.id==='askForm')ask(e.target.elements.q.value)
})
document.addEventListener('input',e=>{
  if(e.target.id==='seek')scrub(e.target)
  if(e.target.id==='goal')document.getElementById('target').textContent=dur(+e.target.value)
})
sheet.addEventListener('click',e=>{
  if(e.target===sheet){
    const r=sheet.getBoundingClientRect()
    if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom)sheet.close()
  }
})
document.addEventListener('click',e=>{
  const btn=e.target.closest('[data-act]')
  if(!btn||btn.disabled)return
  const {act,value}=btn.dataset
  if(Object.hasOwn(screens,act))return modal(act)
  if(act==='close')return sheet.close()
  if(act==='back'){
    if(stack.length<2)return sheet.close()
    stack.pop()
    return modal(stack.at(-1),true)
  }
  if(act==='ask')return ask(value)
  if(act==='retry'&&state.chat.length)return ask(state.chat.at(-1).q,true)
  if(act==='reset'){
    sheet.close()
    Object.assign(state,{idx:89,tab:'sleep',range:7,goal:480,metric:'sleep',chat:[]})
    recalc()
    return render(true)
  }
  if(act==='save'){
    state.goal=Number(document.getElementById('goal').value)
    state.chat=[];recalc()
  }
  sheet.close()
  if(['sleep','trend','ai'].includes(act)){state.tab=act;return render(true)}
  if(['prev','next','day','pick'].includes(act)){
    const idx=Math.max(0,Math.min(89,act==='prev'?state.idx-1:act==='next'?state.idx+1:Number(value)))
    if(idx!==state.idx)state.chat=[]
    state.idx=idx
    if(act==='day'){render();return modal('detail')}
  }
  if(act==='clear')state.chat=[]
  if(act==='range')state.range=Number(value)
  if(act==='metric')state.metric=value
  render()
  if(act==='save')modal('settings')
})
// Keep vertical scrolling native. Dragging the title area dismisses a sheet.
let gesture
document.addEventListener('pointerdown',e=>{
  gesture=null
  if(!e.isPrimary||e.button!==0)return
  const dragSheet=e.target.closest('.sheet-top')&&!e.target.closest('button')
  const zone=dragSheet?e.target.closest('.sheet-top'):e.target.closest('.hero')
  if(!zone)return
  gesture={id:e.pointerId,x:e.clientX,y:e.clientY,zone,dragSheet}
  zone.setPointerCapture(e.pointerId)
})
document.addEventListener('pointercancel',()=>{gesture=null})
document.addEventListener('pointerup',e=>{
  if(!gesture||gesture.id!==e.pointerId)return
  const {x,y,zone,dragSheet}=gesture
  gesture=null
  const dx=e.clientX-x,dy=e.clientY-y
  if(dragSheet){
    if(dy>48&&dy>Math.abs(dx))sheet.close()
    return
  }
  const tap=e.pointerType==='touch' && Math.hypot(dx,dy)<10 && zone.matches('button')
  if(!tap && (Math.abs(dx)<42 || Math.abs(dx)<Math.abs(dy)*1.5))return
  // A swipe must not open details. A quick touch after a swipe may lack a browser click.
  const ignore=event=>{event.stopPropagation();event.preventDefault()}
  zone.addEventListener('click',ignore,{once:true,capture:true})
  setTimeout(()=>zone.removeEventListener('click',ignore,true),350)
  if(tap){
    modal('detail')
    return
  }
  const button=document.querySelector(dx<0?'[data-act="next"]':'[data-act="prev"]')
  // Finish dispatching touchend before replacing its target.
  requestAnimationFrame(()=>{if(button?.isConnected)button.click()})
})
render()
