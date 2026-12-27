// Only the outer desktop preview draws hardware. Modal sheets live inside the phone viewport.
function showPreview() {
  const source=document.currentScript.textContent
  document.documentElement.className='studio'
  document.body.innerHTML=`<div id="device">
    <iframe title="眠记 · iPhone 16 Pro 竖屏"></iframe>
    <div id="system-bar" aria-hidden="true">
      <span>9:41</span><i></i>
      <svg viewBox="0 0 78 16" width="78" height="16" fill="currentColor">
        <rect x="0" y="10" width="3.5" height="4.5" rx="1"/><rect x="5" y="7" width="3.5" height="7.5" rx="1"/>
        <rect x="10" y="4" width="3.5" height="10.5" rx="1"/><rect x="15" y="1" width="3.5" height="13.5" rx="1"/>
        <path d="M24 5q9-8 18 0l-2.4 2q-6.6-5.6-13.2 0Zm3.5 3.5q5.5-5 11 0l-2.1 2.2q-3.4-3-6.8 0ZM31 12q2-2 4 0l-2 2.4Z"/>
        <rect x="48" y="1.4" width="25" height="13" rx="4" fill="none" stroke="currentColor" opacity=".5"/>
        <rect x="50" y="3.4" width="21" height="9" rx="2"/><path d="M75 5q4 3 0 6Z" opacity=".5"/>
      </svg>
    </div><div class="indicator"></div>
  </div>`
  const frame=document.querySelector('#device iframe')
  const fit=()=>document.documentElement.style.setProperty('--scale',Math.min((innerWidth-20)/430,(innerHeight-34)/902,1.15))
  fit()
  window.addEventListener('resize',fit)
  frame.srcdoc='<!doctype html><html class="simulated" lang="zh-CN"><head><meta charset="utf-8"><style>'+
    document.querySelector('style').textContent+'</style></head><body><div id="app"></div><dialog id="sheet" aria-labelledby="sheetTitle"></dialog><script>'+
    source+'<\/script></body></html>'
}
const handset = /iPhone|iPod|Android.*Mobile/i.test(navigator.userAgent)
const touchPhone=matchMedia('(pointer:coarse)').matches && Math.min(screen.width,screen.height)<=500
if(self===top && !handset && !touchPhone && matchMedia('(min-width: 501px)').matches) showPreview()
else startApp()
