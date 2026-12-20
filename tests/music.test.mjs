import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

async function moduleOf(path) {
  const source = readFileSync(new URL('../entry/src/main/ets/' + path + '.ets', import.meta.url), 'utf8')
  return import('data:text/javascript;base64,' + Buffer.from(stripTypeScriptTypes(
    source.replace(/^import .*$/gm, ''))).toString('base64'))
}
const { Catalog, identity, queueFor, cover } = await moduleOf('music/Catalog')
test('cover sizes only NetEase artwork and preserves other providers and signed URLs',()=>{
  const url='https://p2.music.126.net/a/a.jpg'
  assert.equal(cover(url,160),url+'?param=160y160')
  assert.equal(cover(url+'?a=2&param=10y10#pic',800),url+'?a=2&param=800y800#pic')
  assert.equal(cover(url+'?a=1',256),url+'?a=1&param=256y256')
  for(const src of ['file:///a.jpg',url+'?token=test','https://music.126.net.invalid/a','https://example.org/p']){
    assert.equal(cover(src,192),src)
  }
  assert.equal(cover('cover://0',400),'')
})
const { mapItems, orderedTracks } = await moduleOf('music/Mapping')
const { Transport } = await moduleOf('playback/Transport')
const turn = () => new Promise(r => setImmediate(r))
const song = (id, provider = 'netease') => ({ id, provider, kind: 'songs', owner: '7', playable: true, duration: 90000 })
const query = { kind: 'songs', keyword: 'test' }

test('normalization preserves duration, availability and metadata but drops authentication and media links', () => {
  const raw = { id: 4, name: 'Name', dt: 90000, ar: [{ name: 'A' }, { name: 'B' }],
    al: { name: 'Album', picUrl: 'https://example.invalid/art' }, privilege: { pl: 0 },
    meta: { url: 'secret' }, auth: 'secret' }
  const [item] = mapItems([raw], 'songs', 'netease', '7')
  assert.equal(item.subtitle, 'A / B · Album')
  assert.equal(item.duration, 90000)
  assert.equal(item.playable, false)
  assert.doesNotMatch(JSON.stringify(item), /secret/)
  const [remote] = mapItems([{ id: 'abc', name: 'A', album: { cover: 'file:///bad' },
    artists: [{ name: 'Singer' }], duration: 13 }], 'songs', 'omsp', '9')
  assert.equal(remote.cover, '')
  assert.equal(remote.subtitle, 'Singer')
  assert.deepEqual(queueFor([remote, item]), [remote])
})

test('same ID on two services remains distinct, duplicate results in one source collapse', async () => {
  const a = song('1'), b = song('1', 'omsp')
  assert.notEqual(identity(a), identity(b))
  const first = Promise.withResolvers()
  const music = new Catalog([{ provider: 'netease', read: () => first.promise },
    { provider: 'omsp', read: async () => [b, b] }])
  const events = []
  const result = music.load(query, v => events.push(v))
  await turn()
  assert.deepEqual(events.at(-1).items, [b])
  first.resolve([a])
  await result
  assert.deepEqual(events.at(-1).items, [a, b])
  assert.equal(events.at(-1).loading, false)
})

test('one failed service does not remove working results and a late query cannot overwrite a later search', async () => {
  const slow = Promise.withResolvers()
  const music = new Catalog([{ provider: 'netease', read: q => q.keyword === 'test' ? slow.promise : [song('new')] },
    { provider: 'omsp', read: async () => { throw new Error() } }])
  let state
  const old = music.load(query, s => { state = s })
  await music.load({ ...query, keyword: 'new' }, s => { state = s })
  slow.resolve([song('old')])
  await old
  assert.deepEqual(state.items, [song('new')])
  assert.deepEqual(state.failed, ['omsp'])
})

test('playlist details preserve repeats and never query the other service', async () => {
  const a = song('1')
  let calls = 0, state
  const music = new Catalog([{ provider: 'netease', read: async () => [a, a] },
    { provider: 'omsp', read: async () => { calls++ } }])
  await music.load({ ...query, parent: { ...a, kind: 'playlists' } }, s => { state = s })
  assert.equal(calls, 0)
  assert.deepEqual(state.items, [a, a])
})

test('large playlist fills missing details in bounded batches and restores original order', async () => {
  const calls = []
  const ids = Array.from({ length: 403 }, (_, i) => i + 1).concat([2, 1])
  const result = await orderedTracks([{ id: 1 }], ids.map(id => ({ id })), async batch => {
    const rows = batch.split(',').map(id => ({ id: Number(id) }))
    calls.push(rows.length)
    return rows.reverse()
  })
  assert.deepEqual(calls, [200, 200, 2])
  assert.deepEqual(result.map(item => item.id), ids)
})

test('resolver rejects unavailable tracks and non-network URLs', async () => {
  const catalog = new Catalog([{ provider: 'netease', resolve: async () => 'file:///bad' }])
  await assert.rejects(catalog.resolve(song('1')))
  await assert.rejects(catalog.resolve({ ...song('2'), playable: false }))
})

function player(resolve = async t => t.id) {
  const calls = [], signals = [], views = []
  const output = {
    async start(url, events) { calls.push('start ' + url); signals.push(events) },
    async pause() { calls.push('pause') },
    async resume() { calls.push('resume') },
    async close() { calls.push('close') },
    async seek(ms) { calls.push('seek ' + ms) },
    cancelPreparation() {}
  }
  const transport = new Transport(output, resolve, value => views.push(value))
  return { transport, output, calls, signals, last: () => views.at(-1) }
}
const queue = [song('a'), song('b'), song('c')]

test('rapid next uses target index, not stale UI, and drops slow resolution', async () => {
  const slow = Promise.withResolvers()
  const { transport, calls, last } = player(t => t.id === 'a' ? slow.promise : Promise.resolve(t.id))
  const first = transport.select(queue, 0)
  transport.step(1)
  transport.step(1)
  await turn()
  slow.resolve('a')
  await first
  assert.deepEqual(calls.filter(op => op.startsWith('start')), ['start c'])
  assert.equal(last().index, 2)
})

test('native playback is released before the next start; obsolete events are harmless', async () => {
  const { transport, calls, signals, last } = player()
  await transport.select(queue, 0)
  await transport.select(queue, 1)
  signals[0].failed()
  signals[0].progress(54000, 90000)
  signals[0].ended()
  assert.deepEqual(calls.slice(-3), ['start a', 'close', 'start b'])
  assert.equal(last().position, 0)
  assert.equal(last().track.id, 'b')
})

test('paused playback ignores completion, clamps seek, and resumes without resolving twice', async () => {
  const { transport, calls, signals, last } = player()
  await transport.select(queue, 0)
  signals[0].interrupted()
  await turn()
  signals[0].ended()
  transport.seek(-99)
  transport.seek(120000)
  await turn()
  assert.equal(last().phase, 'paused')
  transport.toggle()
  await turn()
  assert.deepEqual(calls.slice(-4), ['pause', 'seek 0', 'seek 90000', 'resume'])
})

test('completion advances once, end-of-queue replay creates a new decoder', async () => {
  const { transport, calls, signals, last } = player()
  await transport.select(queue, 1)
  signals[0].ended()
  signals[0].ended()
  await turn()
  assert.equal(last().index, 2)
  signals[1].ended()
  await turn()
  assert.equal(last().phase, 'ended')
  transport.toggle()
  await turn()
  assert.deepEqual(calls.filter(op => op.startsWith('start')), ['start b', 'start c', 'start c'])
})

test('sign-out cancels outstanding preparation and prevents delayed restart', async () => {
  const wait = Promise.withResolvers()
  const { transport, output, last } = player()
  output.start = () => wait.promise
  const start = transport.select(queue, 0)
  await turn()
  output.cancelPreparation = () => wait.reject(new Error())
  transport.clear()
  await start
  assert.equal(last().phase, 'idle')
  assert.equal(last().total, 0)
})

test('failed stream can be retried with a new URL', async () => {
  let tries = 0
  const { transport, last } = player(async () => {
    if (++tries === 1) throw new Error()
    return 'second'
  })
  await transport.select(queue, 0)
  assert.equal(last().phase, 'failed')
  transport.toggle()
  await turn()
  assert.equal(last().phase, 'playing')
})

test('single repeat restarts on completion but explicit next moves forward and wraps', async () => {
  const { transport, signals, last } = player()
  await transport.select(queue, 1)
  transport.setMode('single')
  signals[0].ended()
  await turn()
  assert.equal(last().index, 1)
  transport.step(1)
  await turn()
  assert.equal(last().index, 2)
  transport.step(1)
  await turn()
  assert.equal(last().index, 0)
})

test('shuffle visits every position once, previous follows history and leaving shuffle restores source order', async () => {
  const { transport, last } = player()
  await transport.select(queue, 1)
  transport.setMode('shuffle')
  const positions = [last().index]
  for (let i = 0; i < 2; i++) {
    transport.step(1)
    await turn()
    positions.push(last().index)
  }
  assert.equal(new Set(positions).size, 3)
  transport.step(-1)
  await turn()
  assert.equal(last().index, positions[1])
  transport.setMode('loop')
  transport.step(1)
  await turn()
  assert.equal(last().index, (positions[1] + 1) % 3)
  assert.deepEqual(transport.entries(), queue)
})

test('list repeat wraps in both directions and honors the latest mode after source preparation', async () => {
  const { transport, signals, last } = player()
  const start = transport.select(queue, 2)
  transport.setMode('loop')
  await start
  signals[0].ended()
  await turn()
  assert.equal(last().index, 0)
  transport.step(-1)
  await turn()
  assert.equal(last().index, 2)
})

test('the queue is independent of later library changes and is invalidated across providers', async () => {
  const { transport } = player()
  const input = [song('1'), song('1', 'omsp')]
  await transport.select(input, 0)
  input.pop()
  transport.entries().pop()
  assert.ok(transport.contains('omsp'))
  transport.clear()
  assert.equal(transport.contains('omsp'), false)
})

test('system pause during pending URL resolution is silent and later play starts a fresh request', async () => {
  const delayed = Promise.withResolvers()
  let attempts = 0
  const { transport, calls, last } = player(() => ++attempts === 1 ? delayed.promise : Promise.resolve('fresh'))
  const start = transport.select(queue, 0)
  transport.pause()
  delayed.resolve('stale')
  await start
  assert.equal(last().phase, 'paused')
  assert.ok(!calls.includes('start stale'))
  transport.play()
  transport.play()
  await turn()
  assert.equal(last().phase, 'playing')
  assert.equal(calls.filter(op => op.startsWith('start')).length, 1)
})

test('temporary focus return resumes only if enabled and no manual pause intervened', async () => {
  const { transport, signals, last } = player()
  await transport.select(queue, 1)
  signals[0].interrupted(true)
  signals[0].focusReturned()
  await turn()
  assert.equal(last().phase, 'paused')
  transport.resumeAfterInterrupt = true
  transport.play()
  await turn()
  signals[0].interrupted(true)
  signals[0].focusReturned()
  await turn()
  assert.equal(last().phase, 'playing')
  signals[0].interrupted(true)
  transport.pause()
  signals[0].focusReturned()
  await turn()
  assert.equal(last().phase, 'paused')
})

test('route loss cancels automatic resume even after a temporary interruption', async () => {
  const { transport, signals, last } = player()
  transport.resumeAfterInterrupt = true
  await transport.select(queue, 0)
  signals[0].interrupted(true)
  await turn()
  signals[0].interrupted(false)
  signals[0].focusReturned()
  await turn()
  assert.equal(last().phase, 'paused')
})

test('restored queue stays silent, seeks locally, and re-resolves on play', async () => {
  const { transport, calls, last } = player()
  transport.restore(queue, 1, 'shuffle', 18500, [1, 0, 2])
  assert.equal(last().phase, 'paused')
  transport.seek(42000)
  assert.equal(last().position, 42000)
  assert.deepEqual(calls, [])
  transport.play()
  await turn()
  assert.deepEqual(calls.slice(-2), ['start b', 'seek 42000'])
  transport.step(1)
  await turn()
  assert.equal(last().index, 0)
  transport.stop()
  await turn()
  assert.equal(last().position, 0)
  assert.equal(last().phase, 'paused')
  assert.equal(calls.at(-1), 'close')
})

test('a slow restore cannot replace new playback, and disposal invalidates old system callbacks', async () => {
  const { transport, signals, last } = player()
  await transport.select(queue, 2)
  transport.restore(queue, 0, 'single', 123, [])
  assert.equal(last().track.id, 'c')
  await transport.shutdown()
  signals[0].progress(888, 1234)
  signals[0].ended()
  assert.equal(last().position, 0)
})

const { snapshotFor, decodeSnapshot, cursorFor } = await moduleOf('playback/Snapshot')
const durableQueue = queue.map(track => ({ ...track, title: 'Song', subtitle: 'Artist', cover: 'private-url',
  token: 'private-token', credential: 'private-credential' }))
const point = { key: 'current', index: 1, position: 31000, mode: 'sequence' }

test('disk snapshot projects safe fields and ignores stale or corrupt progress files', () => {
  const raw = JSON.stringify(snapshotFor(point, durableQueue, []))
  assert.doesNotMatch(raw, /private-|credential|token/)
  for (const progress of ['{', '', 'null', JSON.stringify({ ...point, position: 99, key: 'old' }),
    JSON.stringify({ ...point, index: 7 })]) {
    assert.equal(decodeSnapshot(raw, progress).cursor.position, 31000)
  }
  const updated = decodeSnapshot(raw, JSON.stringify({ ...point, index: 0, position: 4444 }))
  assert.equal(updated.cursor.position, 4444)
  assert.equal(updated.cursor.index, 0)
  assert.equal(cursorFor('id', { phase: 'ended', position: 6000 }).position, 0)
})

test('invalid queue data cannot be treated as a playable snapshot', () => {
  const valid = snapshotFor(point, durableQueue, [])
  for (const invalid of [{ ...valid, version: 12 }, { ...valid, tracks: [] },
    { ...valid, tracks: [null, null] }, { ...valid, cursor: { ...point, index: -2 } },
    { ...valid, cursor: { ...point, mode: 'other' } }]) {
    assert.throws(() => decodeSnapshot(JSON.stringify(invalid), ''))
  }
})

test('permanent focus loss closes the renderer and only explicit play rebuilds at the interrupted position', async () => {
  const { transport, calls, signals, last } = player()
  transport.resumeAfterInterrupt = true
  await transport.select(queue, 1)
  signals[0].progress(23400, 90000)
  signals[0].focusLost()
  signals[0].focusReturned()
  await turn()
  assert.equal(last().phase, 'paused')
  assert.equal(calls.at(-1), 'close')
  transport.play()
  await turn()
  assert.deepEqual(calls.slice(-2), ['start b', 'seek 23400'])
})

test('turning off resume during a focus interruption invalidates the pending restart', async () => {
  const { transport, signals, last } = player()
  transport.resumeAfterInterrupt = true
  await transport.select(queue, 0)
  signals[0].interrupted(true)
  await turn()
  transport.resumeAfterInterrupt = false
  transport.resumeAfterInterrupt = true
  signals[0].focusReturned()
  await turn()
  assert.equal(last().phase, 'paused')
})

test('listening only receives renderer deltas, ignoring seeks, stalls, paused and stale progress', async () => {
  const { transport, output, signals } = player()
  const log = []
  transport.onListening = (track, delta, ticket) => log.push([track.id, delta, ticket])
  await transport.select(queue, 0)
  signals[0].progress(250, 90000)
  signals[0].progress(250, 90000)
  const pending = Promise.withResolvers()
  output.seek = () => pending.promise
  transport.seek(1000)
  await turn()
  signals[0].progress(1000, 90000)
  pending.resolve()
  await turn()
  signals[0].progress(1250, 90000)
  transport.pause()
  await turn()
  signals[0].progress(1500, 90000)
  transport.play()
  await turn()
  signals[0].progress(1500, 90000)
  await transport.select(queue, 1)
  signals[0].progress(1750, 90000)
  signals[1].progress(250, 90000)
  assert.deepEqual(log.map(v => v.slice(0, 2)), [['a',250],['a',250],['a',250],['b',250]])
  assert.equal(log[0][2], log[2][2])
  assert.notEqual(log[0][2], log[3][2])
})

function musicModelShell(){
  const js=['Catalog','MusicModel'].map(name=>stripTypeScriptTypes(
    readFileSync(new URL('../entry/src/main/ets/music/'+name+'.ets',import.meta.url),'utf8')
      .replace(/^import .*$/gm,'').replace(/@Trace|@ObservedV2|@Computed/g,'')).replaceAll('export ','')).join('\n')
  const Model=Function(js+'\nreturn MusicModel')()
  return Object.create(Model.prototype)
}

test('library pages return to their originating tab after closing nested playlists',()=>{
  const model=Object.assign(musicModelShell(),{
    tab:'home',offline:{},shelf:{},listening:{cancelRemoval(){}},
    catalog:{cancel(){}},discovery:{start(){}},mine(){}
  })
  for(const root of ['home','mine']){
    model.navigate(root)
    for(const key of ['offline','local','library','history']){
      model.navigate(key)
      if(key==='local'){
        model.shelf.selected='hearts'
        assert.equal(model.back(),true)
        assert.equal(model.tab,'local')
        assert.equal(model.shelf.selected,'')
      }
      assert.equal(model.back(),true)
      assert.equal(model.tab,root)
    }
  }
  assert.equal(model.back(),true)
  assert.equal(model.tab,'home')
  assert.equal(model.back(),false)
})

test('playlist sorting is view-only and playback uses the same order as the list',()=>{
  const items=[{...song('1'),title:'Z',subtitle:'A'},{...song('2'),title:'A',subtitle:'B'}]
  const calls=[]
  const model=Object.assign(musicModelShell(),{
    results:{items,query:{parent:{id:'p'}}},listOrder:'title',filter:'',
    transport:{select:(tracks,index)=>calls.push([tracks.map(item=>item.id),index])}
  })
  assert.deepEqual(model.visibleResults.map(item=>item.id),['2','1'])
  model.open(items[0],1)
  assert.deepEqual(calls,[[['2','1'],1]])
  model.listOrder='artist'
  assert.deepEqual(model.visibleResults.map(item=>item.id),['1','2'])
  assert.deepEqual(items.map(item=>item.id),['1','2'])
})

test('filtered playlist, search and shuffle use the visible order and skip unavailable tracks',()=>{
  const model=musicModelShell()
  const items=['skip','match','Match 2','match 3'].map((title,i)=>({
    title,id:String(i),provider:i===0?'netease':'omsp',owner:'session',kind:'songs',playable:i!==1,subtitle:'ABC'
  }))
  model.results={items,query:{parent:{id:'p'}}}
  model.filter='match'
  const calls=[]
  model.transport={select:(songs,index)=>calls.push([songs.map(s=>s.id),index]),setMode:m=>calls.push(m)}
  model.open(items[3],2)
  assert.deepEqual(calls[0],[['2','3'],1])
  model.shuffleList(model.visibleResults)
  assert.equal(calls[1],'shuffle')
  assert.deepEqual(calls[2][0],['2','3'])
  model.results.query={}
  model.tab='search'
  model.searchSource='omsp'
  model.open(items[2],1)
  assert.deepEqual(calls[3],[['2','3'],0])
  model.open(items[0],0)
  assert.equal(calls.length,4)
})

test('multi-OMSP pages append without duplicates, preserve sources and retry only failed pages',async()=>{
  const calls=[]
  let fail=true
  const service=(slot,scope)=>({slot,scope,provider:'omsp',read:async q=>{
    calls.push([slot,q.offset])
    if(q.offset && slot==='two' && fail) throw Error()
    return Array.from({length:q.offset?33:30},(_,i)=>({...song(String(i),'omsp'),owner:scope}))
  }})
  const catalog=new Catalog([service('one','a'),service('two','b')])
  let current
  const render=state=>current=state
  await catalog.load(query,render)
  assert.equal(current.items.length,60)
  assert.equal(current.pages.size,2)
  await catalog.load(query,render,current)
  assert.equal(current.items.length,63)
  assert.deepEqual([...current.pages],[['two',30]])
  fail=false
  await catalog.load(query,render,current)
  assert.equal(current.items.length,66)
  assert.equal(current.pages.size,0)
  assert.deepEqual(calls.at(-1),['two',30])
  assert.equal(new Set(current.items.map(identity)).size,66)
})

test('duplicate pages stop and cache invalidation prevents late repopulation',async()=>{
  let count=0
  const gate=Promise.withResolvers()
  const catalog=new Catalog([{provider:'netease',scope:'n1',read:async()=>{
    count++
    await gate.promise
    return Array.from({length:30},(_,i)=>song(String(i)))
  }}])
  let state
  const render=value=>state=value
  const pending=catalog.load(query,render)
  catalog.clearCache()
  gate.resolve()
  await pending
  assert.equal(catalog.cacheCount(),0)
  await catalog.load(query,render)
  await catalog.load(query,render)
  assert.equal(count,2)
  await catalog.load(query,render,state)
  assert.equal(state.pages.size,0)
  assert.equal(state.items.length,30)
})

test('same provider routes album, playback and lyrics to exact source scope',async()=>{
  const calls=[]
  const service=scope=>({scope,slot:scope,provider:'omsp',
    read:async()=>{calls.push(scope);return []},
    resolve:async()=>{calls.push(scope);return 'https://media.invalid/test'},
    lyrics:async()=>{calls.push(scope);return {normal:'LRC'}}})
  const catalog=new Catalog([service('a'),service('b')])
  const track={...song('123','omsp'),owner:'b'}
  await catalog.load({...query,parent:{...track,kind:'albums'}},()=>{})
  await catalog.resolve(track)
  await catalog.lyrics(track)
  await assert.rejects(catalog.resolve({...track,owner:'gone'}))
  assert.deepEqual(calls,['b','b','b'])
})

test('neighbor previews match actual sequence boundaries, looping and shuffle order',async()=>{
  const {transport,last}=player()
  const list=['a','b','c'].map(id=>song(id))
  await transport.select(list,0)
  assert.equal(transport.neighbor(-1),undefined)
  assert.equal(transport.neighbor(1).id,'b')
  transport.setMode('loop')
  assert.equal(transport.neighbor(-1).id,'c')
  transport.setMode('shuffle')
  const next=transport.neighbor(1)
  transport.step(1)
  await turn()
  assert.equal(last().track.id,next.id)
})

test('excluded sources receive no searches or recommendations and explicitly chosen songs remain playable',async()=>{
  const track={...song('7','omsp'),owner:'bound'}
  const hidden={provider:'omsp',scope:'bound',enabled:false,read:async()=>{throw Error('unexpected')},
    resolve:async()=> 'https://audio.invalid/track'}
  const catalog=new Catalog([hidden])
  for(const request of [query,{kind:'songs',feed:'daily',keyword:''},{kind:'playlists',keyword:''}]){
    let state
    await catalog.load(request,value=>state=value)
    assert.deepEqual(state.failed,[])
    assert.equal(state.connected,0)
    assert.equal(state.loading,false)
  }
  assert.equal(await catalog.resolve(track),'https://audio.invalid/track')
})

test('old queue snapshots stay bounded and only supported recommendation modes survive restart',()=>{
  const old=snapshotFor(point,durableQueue,[])
  assert.equal(decodeSnapshot(JSON.stringify(old),'').radio,undefined)
  for(const mode of ['daily','fresh','familiar']){
    const snapshot=snapshotFor(point,durableQueue,[],mode)
    assert.equal(decodeSnapshot(JSON.stringify(snapshot),'').radio,mode)
  }
  assert.equal(decodeSnapshot(JSON.stringify({...old,radio:'playlist'}),'').radio,undefined)
})

test('queue back restores lyrics, explicit player open discards the return route', () => {
  const model = Object.assign(musicModelShell(), {
    shelf: {}, windows: {lyrics:{active:false}}, showingLyrics:true, showingQueue:false,
    transport: {queueRevision:4, entries:()=>[song('a')]}
  })
  model.toggleQueue()
  assert.equal(model.showingLyrics,false)
  assert.equal(model.queue.length,1)
  assert.equal(model.back(),true)
  assert.equal(model.showingLyrics,true)
  assert.equal(model.queue.length,0)
  model.toggleQueue()
  model.closePanels()
  model.toggleQueue()
  model.back()
  assert.equal(model.showingLyrics,false)
  assert.equal(model.showingQueue,false)
})

test('back exits playlist filtering before leaving the playlist and keeps the chosen sort order', () => {
  const model = Object.assign(musicModelShell(), {
    shelf:{selected:'hearts'}, offline:{}, listening:{}, filtering:true, filter:'song', listOrder:'artist'
  })
  assert.equal(model.back(),true)
  assert.equal(model.filter,'')
  assert.equal(model.filtering,false)
  assert.equal(model.listOrder,'artist')
  assert.equal(model.shelf.selected,'hearts')
  assert.equal(model.back(),true)
  assert.equal(model.shelf.selected,'')
})

test('queue rows reject obsolete indices after replacement even when the count is unchanged', () => {
  const calls=[]
  const model=Object.assign(musicModelShell(), {
    transport:{jump:i=>calls.push(i),entries:()=>[song('b')],queueRevision:2},showingQueue:true,queue:[song('a')]
  })
  model.readQueue()
  model.open(song('a'),0)
  model.open(song('b'),0)
  assert.deepEqual(calls,[0])
})
test('play next moves earlier tracks without restarting and honors shuffle and single mode', async()=>{
  for(const mode of ['sequence','single','shuffle']){
    const {transport,calls,signals,last}=player()
    transport.setMode(mode)
    await transport.select(queue,2)
    signals[0].progress(3456,90000)
    const before=calls.length
    assert.equal(transport.playNext(queue[0]),true)
    assert.equal(last().position,3456)
    assert.equal(last().total,3)
    assert.equal(last().track.id,'c')
    assert.equal(calls.length,before)
    assert.equal(transport.neighbor(1).id,'a')
    if(mode==='shuffle') assert.deepEqual([...transport.order].sort(),[0,1,2])
    signals[0].ended()
    await new Promise(resolve=>setImmediate(resolve))
    assert.equal(last().track.id,'a')
    if(mode==='single'){
      signals[1].ended()
      assert.equal(last().track.id,'a')
    }
  }
})

test('search combines sources and disambiguates OMSP slots',()=>{
  const model=Object.assign(musicModelShell(),{tab:'search',searchSource:'all',
    sources:[{provider:'omsp',scope:'one',slot:'first'},{provider:'omsp',scope:'two',slot:'second'}],
    results:{query:{},items:[{provider:'netease'},{provider:'omsp',owner:'one'},{provider:'omsp',owner:'two'}]}})
  model.setSearchSources(['all','netease'])
  model.setSearchSources(['netease','omsp:first'])
  assert.equal(model.visibleResults.length,2)
  assert.equal(model.visibleResults[1].owner,'one')
  model.setSearchSources(['netease','omsp:first','omsp'])
  assert.equal(model.searchSource,'netease,omsp')
  model.setSearchSources(['netease','omsp','all'])
  assert.equal(model.searchSource,'all')
})

test('nested song actions restore playlist sorting and filter',()=>{
  const [track]=mapItems([{id:1,name:'A',ar:[{id:2,name:'B'}],al:{id:3,name:'C'}}],'songs','netease','7')
  const model=Object.assign(musicModelShell(),{tab:'home',offline:{},listening:{},shelf:{selected:'mine'},
    visits:[],catalog:{cancel(){}},results:{query:{}},filter:'sea',filtering:true,listOrder:'artist',
    load(query){this.results={query}}})
  model.related(track,false)
  assert.equal(model.results.query.parent.id,'2')
  model.related(track,true)
  assert.equal(model.results.query.parent.title,'C')
  model.back()
  assert.equal(model.results.query.parent.id,'2')
  model.back()
  assert.equal(model.filter,'sea')
  assert.equal(model.shelf.selected,'mine')
  assert.equal(model.listOrder,'artist')
})
