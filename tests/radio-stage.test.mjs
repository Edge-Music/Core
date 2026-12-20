import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

function load(file) {
  const code = readFileSync(new URL('../entry/src/main/ets/'+file+'.ets',import.meta.url),'utf8')
  return stripTypeScriptTypes(code.replace(/^import .*$/gm,'').replace(/@ObservedV2|@Trace/g,'')).replaceAll('export ','')
}
const { Radio, Transport } = Function(['music/Catalog','music/Discovery','playback/Transport','music/Radio']
  .map(load).join('\n')+'\nreturn { Radio, Transport }')()
const turn = () => new Promise(resolve => setImmediate(resolve))
const song = id => ({kind:'songs', id:String(id), provider:'omsp', owner:'a', playable:true, duration:60000})
const batch = n => Array.from({length:n},(_,i)=>song(i))
function playerFor(read, picks=[],mode='sequence') {
  const radio=new Radio()
  const service={provider:'omsp',scope:'a', read}
  const home={mix:{items:[]},picks:{items:picks}}
  const output={cancelPreparation(){},async seek(){},async pause(){},async close(){},async start(_,callbacks){this.callbacks=callbacks}}
  let state
  const player=new Transport(output,async()=> 'https://test.invalid',value=>{
    state=value
    radio.check(player,value,[service],home,()=>[],()=>[])
  })
  player.setMode(mode)
  return {player,radio,output,service,state:()=>state}
}

test('only radio queues refill with fewer than five remaining, without touching the playback cursor',async()=>{
  let calls=0
  const {player,output,state}=playerFor(async()=>{
    calls++
    return [song(1),{...song(70),playable:false},{...song(71),owner:'b'},song(6),...batch(40)]
  })
  await player.select(batch(2),1)
  await player.select(batch(6),0,0,'daily')
  assert.equal(calls,0)
  await player.select(batch(6),1,0,'daily')
  const playing=output.callbacks
  playing.progress(2600,60000)
  await turn()
  assert.equal(calls,1)
  assert.equal(state().total,26)
  assert.equal(state().position,2600)
  assert.equal(state().index,1)
  assert.equal(output.callbacks,playing)
  assert.deepEqual(player.entries().map(s=>s.id),batch(26).map(s=>s.id))
})
test('disabled refill and queue replacement invalidate delayed batches',async()=>{
  for(const action of ['cancel','replace','pause']){
    const delayed=Promise.withResolvers()
    const {player,radio}=playerFor(()=>delayed.promise)
    await player.select([song(1)],0,0,'daily')
    assert.equal(radio.busy,true)
    if(action==='cancel')radio.cancel()
    if(action==='replace')await player.select([song(2)],0)
    if(action==='pause'){player.pause();await turn()}
    delayed.resolve(batch(10))
    await turn()
    assert.equal(player.entries().length,1)
    assert.equal(radio.busy,false)
  }
})
test('a repeated feed falls back to a recommended playlist and preserves shuffle history',async()=>{
  const parent={...song('playlist'),kind:'playlists'}
  const {player,state}=playerFor(async q=>q.parent?[song(3),song(3),song(4)]:batch(2),[parent],'shuffle')
  await player.select(batch(2),1,0,'fresh')
  await turn()
  assert.equal(state().total,4)
  assert.equal(player.neighbor(1).id,'0')
  assert.deepEqual(player.entries().map(s=>s.id),['0','1','3','4'])
})
test('single-song repeat never refills and an exhausted source is not polled every tick',async()=>{
  let calls=0
  const {player,radio,output}=playerFor(async()=>{calls++;throw Error()},[],'single')
  await player.select(batch(1),0,0,'familiar')
  assert.equal(calls,0)
  player.setMode('sequence')
  await turn()
  for(let i=0;i<50;i++)output.callbacks.progress(i*250,60000)
  assert.equal(calls,1)
  assert.equal(radio.failed,true)
  assert.equal(player.entries().length,1)
})

function stageFor(deviceType='phone') {
  const Stage=Function('window','deviceInfo','canIUse',load('system/LyricStage')+'\nreturn LyricStage')(
    {Orientation:{AUTO_ROTATION_LANDSCAPE:7}},{deviceType},()=>true)
  return new Stage()
}
test('exit while locking waits for the lock and restores the exact original orientation, including zero',async()=>{
  const stage=stageFor()
  const delayed=Promise.withResolvers()
  const calls=[]
  const main={getPreferredOrientation:()=>0, async setPreferredOrientation(o){calls.push(o);if(o===7)await delayed.promise}}
  stage.enter({getMainWindowSync:()=>main})
  await turn()
  const exit=stage.leave()
  delayed.resolve()
  await exit
  assert.deepEqual(calls,[7,0])
  assert.equal(stage.active,false)
  assert.equal(stage.limited,false)
})
test('unsupported windows keep the full-screen view and do not force a desktop rotation',async()=>{
  const stage=stageFor()
  await stage.enter()
  assert.equal(stage.active,true)
  assert.equal(stage.limited,true)
  await stage.leave()
  assert.equal(stage.limited,false)
  const desktop=stageFor('2in1')
  let calls=0
  await desktop.enter({getMainWindowSync(){calls++}})
  await desktop.leave()
  assert.equal(calls,0)
})
test('a failed restore can be retried',async()=>{
  const stage=stageFor()
  let fail=true
  const calls=[]
  const main={getPreferredOrientation:()=>3,async setPreferredOrientation(o){calls.push(o);if(o===3&&fail)throw Error()}}
  await stage.enter({getMainWindowSync:()=>main})
  await stage.leave()
  assert.equal(stage.limited,true)
  fail=false
  await stage.leave()
  assert.deepEqual(calls,[7,3,3])
  assert.equal(stage.limited,false)
})

test('cold restore keeps recommendation origin but waits for actual playback before refilling',async()=>{
  let requests=0
  const {player,state}=playerFor(async()=>{requests++;return batch(9)})
  player.restore(batch(1),0,'sequence',1000,[],'daily')
  assert.equal(state().phase,'paused')
  assert.equal(requests,0)
  player.play()
  await turn()
  assert.equal(requests,1)
  assert.equal(state().total,9)
})

test('lyrics follow uses configured spring only for measured rows and respects manual browsing',()=>{
  const source=readFileSync(new URL('../entry/src/main/ets/music/LyricsPanel.ets',import.meta.url),'utf8')
  const method=source.slice(source.indexOf('  follow(): void'),source.indexOf('  @Local options:'))
  const Follow=Function('SparkUI','SparkAnim','curves',stripTypeScriptTypes('class Follow { '+method+' }')+'\nreturn Follow')(
    {theme:{}},{duration:()=>220},{interpolatingSpring:(...args)=>args})
  const view=new Follow()
  const calls=[]
  view.model={activeLine:2,style:{still:false,mass:0.22,stiffness:280,damping:12}}
  view.viewport=300
  view.attached=true
  view.scroll={getItemRect:()=>({y:160,height:60}),currentOffset:()=>({yOffset:100}),scrollTo:v=>calls.push(v)}
  view.browsing=true
  view.follow()
  assert.equal(calls.length,0)
  view.browsing=false
  view.follow()
  assert.equal(calls[0].yOffset,140)
  assert.deepEqual(calls[0].animation.curve,[0,0.22,280,12])
})
test('mixed providers keep distinct song IDs and disabled sources never take part in a refill',async()=>{
  const radio=new Radio()
  const enabled={provider:'netease',scope:'n',read:async()=>[{...song(1),provider:'netease',owner:'n'}]}
  const disabled={provider:'omsp',scope:'b',enabled:false,read:async()=>{throw Error('disabled')}}
  let disabledCalls=0
  disabled.read=async()=>{disabledCalls++;return []}
  const added=[]
  const player={queueRevision:1,radioMode:'daily',entries:()=>[song(1)],radioRemaining:()=>0,
    extendRadio(revision,items){added.push(...items);return true}}
  radio.check(player,{phase:'playing',index:0},[enabled,disabled],{mix:{items:[{...song(2),owner:'b'}]},picks:{items:[]}},()=>[],()=>[])
  await turn()
  assert.equal(disabledCalls,0)
  assert.deepEqual(added.map(x=>[x.id,x.provider]),[['1','netease']])
})
