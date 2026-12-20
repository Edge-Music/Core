import test from 'node:test'
import assert from 'node:assert/strict'
import { stripTypeScriptTypes } from 'node:module'
import { readFileSync } from 'node:fs'
import { randomUUID } from 'node:crypto'

function load(name) {
  const text = readFileSync(new URL('../entry/src/main/ets/' + name + '.ets', import.meta.url), 'utf8')
  return stripTypeScriptTypes(text.replace(/^import .*$/gm,'').replace(/@ObservedV2|@Trace/g, '')).replaceAll('export ', '')
}
const code = ['music/Catalog','music/Shelf','system/TransferData','system/PlaylistSync','playback/Transport'].map(load).join('\n')
const distributed = new Map()
let permitted = true
const kv = { SecurityLevel: { S2: 2 }, KVStoreType: { SINGLE_VERSION: 1 }, createKVManager: () => ({
  async getKVStore(key, options) {
    assert.equal(options.autoSync, true)
    assert.equal(options.encrypt, true)
    return {
      put(k,v) { distributed.set(k,v) }, delete(k) { distributed.delete(k) },
      getEntries() { return [...distributed.entries()].map(([key,value]) => ({ key, value: { value } })) }
    }
  }
}) }
const { Shelf, packHandoff, unpackHandoff, shareLists, mergeLists, PlaylistSync, Transport } =
  Function('replaceFile','readFile','util','abilityAccessCtrl','distributedKVStore','preferences',
    code + '\nreturn {Shelf,packHandoff,unpackHandoff,shareLists,mergeLists,PlaylistSync,Transport}')(
    async () => {}, async () => '', {generateRandomUUID:randomUUID},
    {createAtManager: () => ({requestPermissionsFromUser: async () => ({authResults:[permitted ? 0 : -1]})})},
    kv, {getPreferencesSync: context => ({ getSync: () => context.id })})
const song = { provider:'omsp', owner:'source', kind:'songs', id:'101', title:'曲目', subtitle:'A',
  duration:90000, playable:true, cover:'https://private.invalid/cover', credential:'secret', url:'private-stream' }
const playback = { phase:'playing', position:3210, mode:'single', track:song }
async function device(scope, account='hash') {
  const shelf = new Shelf([])
  await shelf.start('/example')
  shelf.bindings.set('omsp', {scope,account})
  return shelf
}

test('handoff rebinds cloud song with target scope and omits temporary data', async () => {
  const text = packHandoff(playback, await device('source'), 100000)
  assert.doesNotMatch(text, /private|secret|source|credential|https:/)
  const target = unpackHandoff(text, await device('target'), 100010)
  assert.equal(target.track.owner, 'target')
  assert.equal(target.playing, true)
  assert.equal(target.position, 3210)
  assert.equal(target.mode, 'single')
})

test('expired, malformed, account-mismatched and local handoffs fail closed', async () => {
  const shelf = await device('source')
  const text = packHandoff(playback, shelf, 1)
  const other = await device('target','other')
  assert.throws(() => unpackHandoff(text, other, 2))
  assert.throws(() => unpackHandoff(text, shelf, 500000))
  assert.throws(() => unpackHandoff(text.replace('3210', '-1'), shelf, 2))
  assert.equal(packHandoff({...playback,track:{...song,offlineId:randomUUID()}}, shelf, 1), '')
  assert.equal(packHandoff({...playback,track:{...song,provider:'local',owner:'device'}}, shelf, 1), '')
  assert.equal(packHandoff({...playback,phase:'loading'}, shelf, 1), '')
})

test('paused handoff remains silent until explicit play and resumes at transferred position', async () => {
  const log = []
  const output = {cancelPreparation(){}, async close(){}, async start(url){log.push(url)}, async seek(ms){log.push(ms)}}
  const t = new Transport(output, async () => 'renewed', value => log.push(value.phase))
  await t.receive(song, 'loop', 3050, false)
  assert.deepEqual(log, ['paused'])
  t.play()
  await new Promise(r => setImmediate(r))
  assert.deepEqual(log, ['paused','loading','renewed',3050,'playing'])
})

test('playlist merge is additive, idempotent, local files and hearts stay private', async () => {
  const shelf = await device('source')
  await shelf.nameList('', '同名')
  const id = shelf.lists[1].id
  for (const track of [song, {...song,provider:'local',owner:'device',id:'device-only'}]) {
    shelf.action = track
    await shelf.membership(id,track,true)
  }
  const text = shareLists(shelf)
  assert.doesNotMatch(text, /device-only|secret|private|hearts|source/)
  const dest = await device('target')
  await dest.nameList('', '同名')
  const next = mergeLists(dest.saved,text,dest)
  assert.equal(next[2].name, '同名 (2)')
  assert.deepEqual(mergeLists(next,text,dest),next)
  assert.equal(dest.saved.length,2)
  assert.throws(() => mergeLists(next, text.replace('hash','other'),dest))
})

test('sync requires permission and withdrawal cannot erase a playlist already merged', async () => {
  const origin = await device('source')
  await origin.nameList('', 'Evening')
  origin.action = song
  await origin.membership(origin.lists[1].id,song,true)
  const dest = await device('target')
  const a = new PlaylistSync(), b = new PlaylistSync()
  const context = { applicationInfo:{name:'music'}, id:'a' }
  permitted = false
  await a.run(context,origin,'publish')
  assert.equal(a.status,'denied')
  assert.equal(distributed.size,0)
  permitted = true
  await a.run(context,origin,'publish')
  await b.run({...context,id:'b'},dest,'merge')
  assert.equal(b.status,'merged')
  assert.equal(dest.lists[1].tracks[0].owner,'target')
  await a.run(context,origin,'withdraw')
  assert.equal(distributed.size,0)
  assert.equal(dest.lists.length,2)
})

test('sleep timer uses an absolute deadline, cancels and fires only once after suspended callbacks', () => {
  let now = 0, pauses = 0
  const Sleep = Function('Date','setInterval','clearInterval',load('system/Sleep')+'\nreturn Sleep')(
    {now:()=>now}, () => 1, () => {})
  const timer = new Sleep(() => pauses++)
  timer.start(30)
  now = 15000
  timer.tick()
  assert.equal(timer.seconds, 1785)
  timer.cancel()
  now = 2000000
  timer.tick()
  assert.equal(pauses,0)
  timer.start(1)
  now += 100000
  timer.tick()
  timer.tick()
  assert.equal(pauses,1)
  assert.equal(timer.seconds,0)
})


test('widget commands wait for restore, validate widget ownership and dispatch explicit controls', async () => {
  const log = []
  const Cards = Function('formProvider',load('system/Cards')+'\nreturn Cards')({
    getPublishedRunningFormInfoById: async id => ({abilityName:id==='valid'?'EntryFormAbility':'Unrelated'})
  })
  const player = {play:()=>log.push('play'),pause:()=>log.push('pause'),step:n=>log.push(n)}
  const ready = Promise.withResolvers()
  const command = (code,id='valid') => Cards.command(JSON.stringify({formId:id,playActionType:code}),player,ready.promise)
  const first = command('1')
  await Promise.resolve()
  assert.deepEqual(log,[])
  ready.resolve()
  await first
  await command('0')
  await command('2')
  await command('3')
  await command('1','invalid')
  await command('4')
  assert.deepEqual(log,['play','pause',-1,1])
})

test('every widget instance receives live lyric, transport, and reset events without duplicate frames', async () => {
  const log = []
  const Cards = Function('formProvider','formBindingData',load('system/Cards')+'\nreturn Cards')({
    getPublishedRunningFormInfos: async () => [
      {formId:'1',abilityName:'EntryFormAbility',formName:'PlayControlCard2x4'},
      {formId:'2',abilityName:'EntryFormAbility',formName:'PlayControlCardLargeLyrics'},
      {formId:'3',abilityName:'EntryFormAbility',formName:'PlayControlCard1x2'},
      {formId:'4',abilityName:'EntryFormAbility',formName:'PlayControlCard2x2'},
      {formId:'5',abilityName:'EntryFormAbility',formName:'PlayControlCard2x2'},
      {formId:'6',abilityName:'OtherAbility',formName:'Other'}
    ],
    updateForm:async (id,data)=>{ log.push(data) }
  }, {createFormBindingData:v=>v})
  const settle = () => new Promise(r=>setImmediate(r))
  Cards.update(playback,'first')
  await settle()
  assert.equal(log.length,5)
  assert.ok(log.every(frame=>frame.line==='first'))
  Cards.update(playback,'second')
  Cards.update(playback,'second')
  await settle()
  assert.equal(log.length,10)
  assert.deepEqual(log.slice(5).map(frame=>frame.formId),['1','2','3','4','5'])
  assert.ok(log.slice(5).every(frame=>frame.line==='second'))
  Cards.update({...playback,phase:'paused'},'second')
  await settle()
  assert.ok(log.slice(-5).every(frame=>frame.playing===false))
  Cards.update({phase:'idle'},'',true)
  await settle()
  assert.ok(log.slice(-5).every(frame=>frame.line==='' && frame.song===''))
  assert.equal(log.at(-1).song,'')
  assert.equal(log.at(-1).playing,false)
})

test('manifest preserves all four legacy widget names and declares the floating page and continuation', () => {
  const json = path => JSON.parse(readFileSync(new URL('../entry/src/main/'+path, import.meta.url),'utf8'))
  const forms = json('resources/base/profile/form_config.json').forms
  assert.deepEqual(forms.map(f=>f.name),['PlayControlCard1x2','PlayControlCard2x2','PlayControlCard2x4','PlayControlCardLargeLyrics'])
  assert.equal(forms.filter(f=>f.isDefault).length,1)
  const config = json('module.json5').module
  assert.equal(config.abilities[0].continuable,true)
  assert.equal(config.extensionAbilities.find(item=>item.type==='form').name,'EntryFormAbility')
  const backup=config.extensionAbilities.find(item=>item.type==='backup')
  assert.equal(backup.name,'EntryBackupAbility')
  assert.equal(backup.exported,false)
  const policy=json('resources/base/profile/backup_config.json')
  assert.ok(policy.allowToBackupRestore)
  assert.ok(policy.includes.some(item=>item.endsWith('/files/collections-v1.json')))
  assert.doesNotMatch(JSON.stringify(policy),/SP_HARMONY|sync_origin|credentials|queue-v1|preferences\/"/)
  assert.ok(json('resources/base/profile/main_pages.json').src.includes('pages/Floating'))
})

test('card art cannot arrive for a replaced song and stale likes never target the next track',async()=>{
  const log=[], calls=[], delayed=Promise.withResolvers()
  const form={formId:'1',formName:'PlayControlCard2x4',abilityName:'EntryFormAbility'}
  const Cards=Function('formProvider','formBindingData','util','thumbnail','withThumbnail',
    load('system/Cards')+'\nreturn Cards')({
      getPublishedRunningFormInfos:async()=>[form],getPublishedRunningFormInfoById:async()=>form,
      updateForm:async(id,data)=>log.push(data)
    },{createFormBindingData:v=>v},{generateRandomUUID:randomUUID},
    url=>url.endsWith('first')?delayed.promise:Promise.resolve(23),
    async(folder,bytes,publish)=>publish(bytes))
  const settle=()=>new Promise(r=>setImmediate(r))
  let liked=false
  const shelf={contains:()=>liked,cardFavorite:async(song,wanted,current)=>{
    assert.ok(current()); calls.push([song.id,wanted]); liked=wanted; return true
  }}
  Cards.attach(shelf,'cache')
  const song={...playback.track,cover:'https://cover.invalid/first'}
  Cards.update({...playback,track:song},'')
  await settle()
  const first=log.at(-1).token
  Cards.update({...playback,track:{...song,id:'88',cover:'https://cover.invalid/second'}},'')
  await settle()
  delayed.resolve(98)
  await settle()
  const last=log.at(-1)
  assert.equal(last.formImages[last.art],23)
  assert.doesNotMatch(JSON.stringify(log),/cover.invalid/)
  const send=(token,playActionType)=>Cards.command(JSON.stringify({formId:'1',token,playActionType}),{},Promise.resolve())
  await send(first,'4')
  await send(last.token,'4')
  await settle()
  assert.equal(log.at(-1).liked,true)
  await send(last.token,'5')
  assert.deepEqual(calls,[['88',true],['88',false]])
})

test('thumbnail file remains readable until FormKit finishes and is removed on failure',async()=>{
  const log=[]
  let serial=0
  const fs={
    OpenMode:{CREATE:1,TRUNC:2,READ_WRITE:4,READ_ONLY:8},
    open:async()=>({fd:++serial}),
    write:async(fd,bytes)=>bytes.byteLength,
    close:async file=>log.push('close'+file.fd),
    unlink:async()=>log.push('remove')
  }
  const publish=Function('fs',load('system/CardCover')+'\nreturn withThumbnail')(fs)
  const gate=Promise.withResolvers()
  const pending=publish('/cache',new ArrayBuffer(5),async fd=>{
    log.push('publish'+fd)
    await gate.promise
    throw Error()
  })
  await new Promise(r=>setImmediate(r))
  assert.deepEqual(log,['publish2'])
  gate.resolve()
  await assert.rejects(pending)
  assert.deepEqual(log,['publish2','close2','close1','remove'])
})

test('each desktop instance gets a fresh descriptor and rejected artwork never blocks later cards',async()=>{
  let fd=0
  const closed=[], frames=[]
  const fs={OpenMode:{CREATE:1,TRUNC:2,READ_WRITE:4,READ_ONLY:8},open:async()=>({fd:++fd}),
    write:async(_,b)=>b.byteLength,close:async file=>closed.push(file.fd),unlink:async()=>{}}
  const publish=Function('fs',load('system/CardCover')+'\nreturn withThumbnail')(fs)
  const forms=['1x2','2x2','2x4','LargeLyrics'].map((key,i)=>({formId:String(i),abilityName:'EntryFormAbility',formName:'PlayControlCard'+key}))
  const Cards=Function('formProvider','formBindingData','util','thumbnail','withThumbnail',
    load('system/Cards')+'\nreturn Cards')({
    getPublishedRunningFormInfos:async()=>forms,
    updateForm:async(id,data)=>{
      if(!data.art && id!=='1')return
      const handle=data.formImages[data.art]
      if(handle)assert.ok(!closed.includes(handle))
      if(id==='1' && data.art)throw Error('rejected cover')
      frames.push([id,handle,data.line])
    }
  },{createFormBindingData:v=>v},{generateRandomUUID:randomUUID},async()=>new ArrayBuffer(5),publish)
  Cards.attach({contains:()=>false},'/cache')
  Cards.update({...playback,track:{...playback.track,cover:'https://cover.invalid/art'}},'first')
  await new Promise(resolve=>setImmediate(resolve))
  assert.deepEqual(frames.slice(-4),[['0',2,'first'],['1',undefined,'first'],['2',4,'first'],['3',5,'first']])
  assert.deepEqual(closed,[2,3,4,5,1])
})
