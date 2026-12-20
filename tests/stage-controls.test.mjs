import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {stripTypeScriptTypes} from 'node:module'

const src = readFileSync(new URL('../entry/src/main/ets/music/StageControls.ets',import.meta.url),'utf8')
  .replace(/^import .*$/gm,'').replace(/@ObservedV2|@Trace|export /g,'')
function setup() {
  let id=0
  const jobs=new Map()
  const state=Function('setTimeout','clearTimeout',stripTypeScriptTypes(src)+'\nreturn new StageControls()')(
    (fn,delay)=>{jobs.set(++id,{delay,fn});return id},id=>jobs.delete(id))
  const style={autoHide:true,dim:false,hideSeconds:4,dimSeconds:12}
  const tick=delay=>{for(const [key,task] of jobs)if(task.delay===delay){jobs.delete(key);task.fn()}}
  return {state,jobs,tick,style}
}
test('clock controls can be manually hidden and automatically hidden without dimming',()=>{
  const {state,jobs,tick,style}=setup()
  state.start(style,true)
  state.tap(style)
  assert.equal(state.visible,false)
  state.tap(style)
  assert.equal(state.visible,true)
  tick(4000)
  assert.equal(state.visible,false)
  assert.equal(state.dimmed,false)
  state.options(true,style)
  assert.equal(jobs.size,0)
  state.options(false,style)
  assert.equal(jobs.size,1)
  state.stop()
  assert.equal(jobs.size,0)
})
test('dim-only mode never hides controls, tapping wakes and background cancels timers',()=>{
  const {state,jobs,tick,style}=setup()
  style.dim=true
  style.autoHide=false
  state.start(style,true)
  tick(4000)
  tick(12000)
  assert.equal(state.dimmed,true)
  assert.equal(state.visible,true)
  state.tap(style)
  assert.equal(state.dimmed,false)
  state.stop()
  assert.equal(jobs.size,0)
  state.start(style,false)
  tick(4000)
  assert.equal(state.visible,false)
  assert.equal(jobs.size,0)
})
