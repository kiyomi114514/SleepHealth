function icon(name,size=20){
  const paths={
    moon:'M20.8 14A9 9 0 0 1 10 3.2a9 9 0 1 0 10.8 10.8Z',
    sun:'M17 12a5 5 0 1 1-10 0 5 5 0 0 1 10 0M12 1v2m0 18v2M1 12h2m18 0h2M4 4l1.5 1.5m13 13L20 20M4 20l1.5-1.5m13-13L20 4',
    chart:'M4 20V12m5 8V6m5 14v-9m5 9V3',
    spark:'M10 3Q11 12 19 13Q11 14 10 22Q9 14 1 13Q9 12 10 3ZM19 1V8M15.5 4.5h7',
    settings:'M9.5 3l.5-1h4l.9 2.5 2 .9 2.5-.9 2.1 3.6-1.8 2.1v3.6l1.8 2.1-2.1 3.6-2.5-.9-2 .9L14 22h-4l-.9-2.5-2-.9-2.5.9-2.1-3.6 1.8-2.1v-3.6L2.5 8.1l2.1-3.6 2.5.9 2-.9Z M15.5 12a3.5 3.5 0 1 1-7 0 3.5 3.5 0 1 1 7 0',
    calendar:'M5 5h14q2 0 2 2v12q0 2-2 2H5q-2 0-2-2V7q0-2 2-2M3 10h18M8 3v4m8-4v4',
    left:'m15 5-7 7 7 7',right:'m9 5 7 7-7 7',close:'M6 6l12 12M6 18 18 6',arrow:'M4 12h16m-7-7 7 7-7 7',
    bed:'M2 20V5m0 11h20v4m0-5v-3a3 3 0 0 0-3-3h-8v7M6.5 9a2 2 0 1 1-.01 4 2 2 0 0 1 .01-4',
    check:'m4 12 5 5L20 6',clock:'M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0M12 6v6l4 2'
  }
  return `<svg aria-hidden="true" width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="${name==='chart'?2.8:1.9}" stroke-linecap="round" stroke-linejoin="round"><path d="${paths[name]}"/></svg>`
}
function nightArt(){
  // Layered lake illustration. All positions are deterministic so date changes don't move the scene.
  let seed=71
  const r=()=> (seed=seed*16807%2147483647)/2147483647
  const repeat=(n,f)=>Array.from({length:n},(_,i)=>f(i)).join('')
  const forest=(from,to,y,dy,count,h,color)=>`<g fill="${color}">${repeat(count,i=>{
    const x=from+(to-from)*i/count,s=(.18+.82*r())*h
    return `<path transform="translate(${x.toFixed(1)} ${(y+dy*i/count).toFixed(1)}) scale(${(s/50).toFixed(2)})" d="M0-50l-5 15 2-1-6 13 4-1-8 14 6-2-9 14h32L7-12l6 2-8-14 4 1-6-13 2 1Z"/>`
  })}</g>`
  return `<svg viewBox="0 0 700 260" preserveAspectRatio="xMaxYMid slice" xmlns="http://www.w3.org/2000/svg">
  <defs>
    <linearGradient id="sky" x2="0.18" y2="1"><stop stop-color="var(--sky1)"/><stop offset=".6" stop-color="var(--sky2)"/><stop offset="1" stop-color="var(--sky3)"/></linearGradient>
    <radialGradient id="glow"><stop stop-color="#fffbe0" stop-opacity=".76"/><stop offset="1" stop-color="#fff0cb" stop-opacity="0"/></radialGradient>
    <linearGradient id="lake" x2="0" y2="1"><stop stop-color="var(--sky3)"/><stop offset="1" stop-color="var(--water)"/></linearGradient>
    <linearGradient id="haze"><stop stop-color="var(--hero)"/><stop offset=".56" stop-color="var(--hero)" stop-opacity="0"/></linearGradient>
  </defs>
  <path fill="url(#sky)" d="M0 0h700v200H0z"/>
  <circle cx="499" cy="80" r="124" fill="url(#glow)"/>
  <circle cx="499" cy="80" r="35" fill="#fffce9"/>
  <g fill="#fff">${repeat(62,()=>`<circle cx="${Math.floor(r()*700)}" cy="${Math.floor(120*r())}" r="${(.35+r()).toFixed(1)}" opacity="${(.45+.55*r()).toFixed(1)}"/>`)}
  ${[[405,53],[589,34],[329,82],[642,85],[250,43],[444,113]].map(([x,y])=>`<path transform="translate(${x} ${y})" d="M0-6Q0 0 5 0Q0 0 0 6Q0 0-5 0Q0 0 0-6"/>`).join('')}</g>
  <path d="M0 148Q100 138 138 102T280 111Q306 124 343 116T416 131Q470 154 518 136T608 110T700 84V192H0" fill="var(--far)"/>
  <path d="M0 122Q86 72 169 119T310 145C368 138 409 172 459 159S554 121 607 128S667 98 700 111V191H0" fill="var(--mid)"/>
  <path d="M0 100C161 71 248 157 341 167L454 187H0M700 109L495 188H700" fill="var(--near)"/>
  ${forest(530,708,176,-66,115,15,'var(--near)')}
  <path d="M0 186H700V260H0Z" fill="url(#lake)"/>
  ${repeat(48,i=>`<rect x="${Math.round(499+(r()-.6)*(i+18))}" y="${186+i*1.45}" width="${Math.round(5+18*r())}" height="1.3" rx="1" fill="#fff8e5" opacity="${(.85-r()*.5).toFixed(1)}"/>`)}
  <path d="M700 165L544 197L700 201ZM0 138L388 193L338 197L438 211L0 219Z" fill="var(--pine)"/>
  ${forest(550,701,196,-30,84,27,'var(--pine)')}${forest(70,370,150,43,130,33,'var(--pine)')}
  <path d="M700 181Q609 226 543 238L455 260H700ZM0 204Q249 186 412 260H0Z" fill="var(--front)"/>
  ${forest(581,706,230,-47,45,58,'var(--front)')}${forest(666,728,213,-26,11,102,'var(--front)')}
  ${forest(25,245,206,10,72,62,'var(--front)')}
  <path fill="url(#haze)" d="M0 0H700V260H0Z"/></svg>`
}
const order=['deep','core','rem','awake']
const dot=k=>`<i class="dot" style="background:var(--${k})"></i>`
function strip(d){
  return `<button data-act="detail" class="overview" aria-label="展开睡眠阶段"><span class="ribbon">${order.map(k=>`<i style="flex:${d[k]};background:var(--${k})"></i>`).join('')}</span><span class="legend">${order.map(k=>`<span>${dot(k)}${stageNames[k]}<b>${dur(d[k])}</b></span>`).join('')}</span></button>`
}
