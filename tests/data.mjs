import {readFileSync} from 'node:fs'
import {strict as assert} from 'node:assert'
import vm from 'node:vm'
const src=readFileSync(new URL('../prototype/data.js',import.meta.url),'utf8')
vm.runInNewContext(src+'\n('+ (function verify(){
  assert.equal(days.length,90)
  assert.equal(current().sleep,462)
  assert.equal(current().nap,38)
  assert(days.some(x=>x.missing&&x.nap>0))
  assert(days.some(x=>!x.nap))
  for(const d of days){
    if(d.missing){assert.equal(d.score,undefined); continue}
    assert(d.segments.every((x,i,a)=>x.to>x.from&&(!i||a[i-1].to===x.from)))
    assert.equal(d.endMin-d.startMin,d.sleep+d.awake)
    assert.equal(d.core+d.deep+d.rem,d.sleep)
    assert(d.score>=0&&d.score<=100)
    assert(d.bed>=d.sleep)
    const test={...d,naps:[],nap:0}
    assess(test,state.goal)
    assert.equal(test.score,d.score)
    assert.equal(d.nap,d.naps.reduce((s,t)=>s+t.min,0))
  }
  function sample(from,to,stage,priority=1){return {from,to,stage,priority}}
  const test=nightStats([sample(-60,60,'deep',2),sample(-30,90,'core')])
  assert.equal(test.sleep,150)
  assert.equal(test.deep,120)
  assert.equal(test.core,30)
  assert.equal(nightStats([sample(-20,0,'awake'),sample(0,120,'core'),sample(120,150,'awake')]).sleep,120)
  assert.equal(nightStats([sample(0,50,'core'),sample(30,70,'deep')]).sleep,70)
  assert.equal(napStats([[790,20],[800,20]])[0].min,30)
  assert(nightStats([]).missing)
  const partial=nightStats([sample(-30,5,'core'),sample(15,20,'deep')])
  assert.equal(partial.unknown,10)
  assert.equal(partial.eff,null)
  for(const range of [7,30,90]){
    state.range=range
    assert.equal(summaries().length,3)
  }
  assert.equal(mean([]),null)
  assert.equal(current().base,mean(days.slice(-8,-1).filter(x=>!x.missing).map(x=>x.sleep)))
  console.log('90 days, intervals, naps, empty days, scoring and baseline OK')
}).toString()+')()', {assert,console})
