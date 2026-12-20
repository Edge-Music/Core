import test from 'node:test'
import assert from 'node:assert/strict'
import { stripTypeScriptTypes } from 'node:module'
import { readFileSync } from 'node:fs'
import { randomUUID } from 'node:crypto'

const code = ['Catalog', 'Shelf', 'Segments', 'Lyrics', 'Sidecars', 'Offline'].map(file => stripTypeScriptTypes(
  readFileSync(new URL('../entry/src/main/ets/music/' + file + '.ets', import.meta.url), 'utf8')
    .replace(/^import .*$/gm, '').replace(/@ObservedV2|@Trace|@Computed/g, '')).replaceAll('export ', '')).join('\n')
const build = Function('thumbnail','fileUri', 'util', 'fs', 'media', 'rcp', 'picker', 'replaceFile', 'readFile',
  'const canIUse = () => true;' + code + '\nreturn { Shelf, Offline, decodeFile }')
const song = { provider: 'netease', owner: 'session', id: '123', kind: 'songs', title: '海风', subtitle: 'A',
  duration: 12000, playable: true, cover: 'https://img.invalid/secret' }
const turn = () => new Promise(resolve => setImmediate(resolve))
async function setup() {
  const files = new Map()
  const control = { cancels: 0, requests: 0, status: 200, video: false, size: 8, input: [], closed: 0 }
  const fs = {
    OpenMode: { READ_ONLY: 0 }, access: async path => path.endsWith('/') || files.has(path),
    fsync: async () => {},
    read: async (path,buffer) => files.get(path).copy(Buffer.from(buffer)),
    write: async (path,buffer) => {
      files.set(path, Buffer.concat([files.get(path) ?? Buffer.alloc(0),Buffer.from(buffer)]))
      return buffer.byteLength
    },
    listFile: async folder => [...files.keys()].filter(p => p.startsWith(folder)).map(p => p.slice(folder.length)),
    open: async path => ({ fd: path }), close: async () => {},
    stat: async path => ({ size: files.get(path).length }),
    unlink: async path => files.delete(path), copyFile: async (src, target) => files.set(target, files.get(src)),
    rename: async (src,target) => { files.set(target, files.get(src)); files.delete(src) }
  }
  const media = { createAVMetadataExtractor: async () => ({
    fetchMetadata: async () => ({ title: 'Ocean', artist: 'Singer', album: 'Waves', duration: '12000',
      hasAudio: control.video ? 'no' : 'yes' }), release: async () => { control.closed++ }
  }) }
  const picker = { DocumentSelectOptions: class {}, DocumentSaveOptions: class {}, DocumentPickerMode:{ DOWNLOAD:1 },
    DocumentViewPicker:class { async select(){return control.input} async save(){return ['/Downloads']} }, AudioViewPicker: class { select() { return control.input } }, AudioSelectOptions: class {} }
  const rcp = { createSession: options => ({
    cancel() { control.cancels++ }, close() {},
    async downloadToFile(url, target) {
      control.requests++
      if (control.respond) {
        const response = await control.respond(options.headers)
        files.set(target.file,Buffer.from(response.bytes))
        return response
      }
      options.requestConfiguration.tracing.httpEventsHandler.onDownloadProgress(8,4)
      if (control.wait) await control.wait.promise
      files.set(target.file, Buffer.alloc(control.size))
      return { statusCode: control.status }
    }
  }) }
  const { Shelf, Offline, decodeFile } = build(async () => control.art, {getUriFromPath:p=>'file://'+p,FileUri:class {constructor(path){this.path=path}}}, {generateRandomUUID: randomUUID,TextDecoder:{create:()=>({decodeToString:b=>Buffer.from(b).toString('utf8')})}}, fs, media, rcp, picker,
    async (p, text) => files.set(p, text), async p => files.get(p) || '')
  const shelf = new Shelf([])
  await shelf.start('/root')
  shelf.bindings.set('netease', { account: 'hash', scope: 'session' })
  const source = { provider: 'netease', download: async (track,level) => {
    assert.equal(track.owner, 'session')
    assert.equal(level, 'lossless')
    return 'https://music.invalid/secret'
  } }
  const open = async () => {
    const lib = new Offline(shelf, [source])
    await lib.start('/root')
    return lib
  }
  return { source, control, shelf, files, lib: await open(), open, decodeFile }
}

test('queue deduplicates, stores no media URLs, restores and restricts local paths to active identities', async () => {
  const { lib, files, shelf, open, control } = await setup()
  await Promise.all([lib.enqueue(song, 'lossless'), lib.enqueue(song, 'lossless')])
  await turn()
  assert.equal(control.requests, 1)
  assert.equal(lib.tasks.length, 0)
  assert.equal(lib.tracks.length, 1)
  const path = lib.pathFor(lib.tracks[0])
  assert.ok(files.has(path))
  assert.doesNotMatch(JSON.stringify([...files.values()]), /secret|session/)
  const fresh = await open()
  assert.equal(fresh.pathFor(fresh.tracks[0]), path)
  const old = fresh.tracks[0]
  shelf.bindings.set('netease', { account: 'other', scope: 'other' })
  assert.equal(fresh.tracks.length, 0)
  assert.throws(() => fresh.pathFor(old))
})

test('pause invalidates a late response, restarts with a new request and cancel removes the job', async () => {
  const { lib, control, files, open } = await setup()
  control.wait = Promise.withResolvers()
  await lib.enqueue(song, 'lossless')
  await turn()
  const job = lib.tasks[0]
  assert.equal(job.progress, 50)
  lib.pause(job)
  assert.equal(control.cancels, 1)
  control.wait.resolve()
  await turn()
  assert.equal(lib.tracks.length, 0)
  assert.equal(job.phase, 'paused')
  const reload = await open()
  const pending = reload.tasks[0]
  assert.equal(pending.phase, 'paused')
  control.wait = Promise.withResolvers()
  reload.resume(pending)
  await turn()
  assert.equal(control.requests, 2)
  await reload.cancel(pending)
  control.wait.resolve()
  await turn()
  assert.equal(files.size, 0)
})

test('truncated downloads, bad metadata and HTTP errors remain retryable without publishing a file', async () => {
  const { lib, control, files } = await setup()
  control.size = 3
  await lib.enqueue(song, 'lossless')
  await turn()
  const job = lib.tasks[0]
  assert.equal(job.phase, 'failed')
  control.size = 8
  control.video = true
  lib.resume(job)
  await turn()
  assert.equal(job.phase, 'failed')
  assert.equal(control.closed, 1)
  control.video = false
  control.status = 403
  lib.resume(job)
  await turn()
  assert.equal(job.phase, 'failed')
  assert.equal(lib.tracks.length, 0)
  assert.equal([...files.keys()].some(p => p.endsWith('.part')), false)
  control.status = 200
  lib.resume(job)
  await turn()
  assert.equal(lib.tracks.length, 1)
})

test('picker imports only a copy, reads tags and removes the app copy without touching original audio', async () => {
  const { lib, control, files, shelf } = await setup()
  const input = 'file://media/private/input.mp3'
  control.input = [input]
  files.set(input, Buffer.alloc(96))
  await lib.choose({})
  const track = lib.tracks[0]
  assert.equal(track.provider, 'local')
  assert.equal(track.subtitle, 'Singer · Waves')
  assert.equal(track.title, 'Ocean')
  assert.equal(track.duration, 12000)
  assert.equal(shelf.storedSong(track).owner, 'device')
  lib.query = 'singer'
  assert.equal(lib.tracks.length, 1)
  lib.query = 'nope'
  assert.equal(lib.tracks.length, 0)
  lib.removing = track
  await lib.remove()
  assert.deepEqual([...files.keys()], [input])
})

test('corrupt and untrusted manifests cannot provide a filesystem path', async () => {
  const { decodeFile, lib } = await setup()
  const id = randomUUID()
  assert.throws(() => decodeFile(JSON.stringify({id:'../audio', song, size:1, added:1, level:''}), '../audio'))
  assert.throws(() => decodeFile(JSON.stringify({id, song, size:1, added:1, level:''}), randomUUID()))
  assert.throws(() => lib.pathFor({...song, offlineId:'../../other'}))
})


const segment = (bytes,start,etag='"v1"') => ({ bytes, statusCode:206,
  headers:{'Content-Range':['bytes '+start+'-'+(start+bytes.length-1)+'/8'],ETag:etag} })

test('range checkpoint survives a failed segment and a cold start, then appends exact bytes', async () => {
  const { lib, control, files, open } = await setup()
  control.respond = headers => {
    if (control.requests === 1) return segment('abcd',0)
    assert.equal(headers.range,'bytes=4-7')
    assert.equal(headers['if-range'],'"v1"')
    if (control.requests === 2) throw Error()
    return segment('efgh',4)
  }
  await lib.enqueue(song,'lossless')
  await turn()
  assert.equal(lib.tasks[0].phase,'failed')
  const fresh = await open()
  assert.equal(fresh.tasks[0].progress,50)
  fresh.resume(fresh.tasks[0])
  await turn()
  assert.equal(files.get(fresh.pathFor(fresh.tracks[0])).toString(),'abcdefgh')
  assert.equal(files.size,2)
})

test('an ignored range, stale validator or 416 leads to a clean full file without mixed bytes', async () => {
  for (const response of [segment('efgh',4,'"v2"'),{statusCode:416,bytes:''},{statusCode:200,bytes:'NEWFILE!'}]) {
    const {lib,control,files} = await setup()
    control.respond = headers => {
      if (control.requests === 1) return segment('abcd',0)
      if (control.requests === 2) return response
      assert.equal(headers.range,undefined)
      return {statusCode:200,bytes:'NEWFILE!'}
    }
    await lib.enqueue(song,'lossless')
    await turn()
    assert.equal(files.get(lib.pathFor(lib.tracks[0])).toString(),'NEWFILE!')
  }
})

test('reject invalid ranges, allow cancellation to clear all checkpoints', async () => {
  const {lib,control,files} = await setup()
  control.respond = () => control.requests === 1 ? segment('abcd',0) : segment('xxxx',2)
  await lib.enqueue(song,'lossless')
  await turn()
  assert.equal(lib.tasks[0].phase,'failed')
  assert.equal(lib.tracks.length,0)
  await lib.cancel(lib.tasks[0])
  assert.equal(files.size,0)
})

test('old audio is copied only from the chosen Music directory and once per matching identity', async () => {
  const {lib,files,shelf,open} = await setup()
  shelf.bindings.set('omsp',{account:'hash2',scope:'session'})
  const row = { path:'/Downloads/Music/云.mp3',size:8,added:100,song:{...song,provider:'omsp'} }
  files.set(row.path,Buffer.from('original'))
  files.set('/else/Music/云.mp3',Buffer.from('external'))
  assert.equal(await lib.copyOld({},[{...row,path:'/else/Music/云.mp3'},{...row,size:9},
    {...row,song:{...row.song,owner:'other'}}]),0)
  assert.equal(await lib.copyOld({},[row,row]),1)
  const cold = await open()
  assert.equal(await cold.copyOld({},[row]),0)
  assert.equal(files.get(cold.pathFor(cold.tracks[0])).toString(),'original')
  cold.removing = cold.tracks[0]
  await cold.remove()
  assert.equal(files.get(row.path).toString(),'original')
})

test('offline art and synchronized lyrics survive restart without a network request or remote URL',async()=>{
  const {lib,control,source,open,files}=await setup()
  control.art=new Uint8Array([1,2,3]).buffer
  source.lyrics=async()=>({normal:'[00:02.00]海风',translation:'[00:02.00]Sea breeze',
    wordforword:'[2600,720](2600,720,0)海风',wordTranslation:'[00:02.60]Sea breeze',wordTransliteration:'[00:02.60]hai feng',token:'private'})
  await lib.enqueue(song,'lossless')
  await turn()
  const fresh=await open()
  const item=fresh.tracks[0]
  assert.equal(item.cover,fresh.coverFor({...item,cover:''}))
  fresh.query='no match'
  assert.equal(fresh.tracks.length,0)
  assert.equal(fresh.coverFor(song),item.cover)
  assert.equal(fresh.coverFor({...song,owner:'another'}),song.cover)
  assert.equal(fresh.sizes.get(item.offlineId),8)
  assert.match(item.cover,/^file:.*\.jpg$/)
  assert.equal(files.get(item.cover.slice(7)).length,3)
  assert.deepEqual(await fresh.lyrics(item),{normal:'[00:02.00]海风',translation:'[00:02.00]Sea breeze',
    wordforword:'[2600,720](2600,720,0)海风',wordTranslation:'[00:02.60]Sea breeze',wordTransliteration:'[00:02.60]hai feng'})
  assert.doesNotMatch(JSON.stringify([...files.values()]),/private|https:|secret/)
  assert.equal(control.requests,1)
  fresh.removing=item
  await fresh.remove()
  assert.equal(files.size,0)
})

test('manual LRC import validates before replacement and keeps a user-selected source file',async()=>{
  const {lib,files,control}=await setup()
  files.set('source.mp3',Buffer.from('audio'))
  control.input=['source.mp3']
  await lib.choose({})
  const track=lib.tracks[0]
  files.set('song.lrc',Buffer.from('[00:01.00]风'))
  control.input=['song.lrc']
  assert.equal(await lib.attachLrc({},track),true)
  files.set('damaged.lrc',Buffer.from('N/A'))
  control.input=['damaged.lrc']
  assert.equal(await lib.attachLrc({},track),false)
  assert.equal((await lib.lyrics(track)).normal,'[00:01.00]风')
  lib.removing=track
  await lib.remove()
  assert.ok(files.has('song.lrc'))
})

test('legacy audio migration picks up the matching LRC without moving it',async()=>{
  const {lib,files,shelf}=await setup()
  shelf.bindings.set('omsp',{account:'hash2',scope:'session'})
  files.set('/Downloads/Music/A.mp3',Buffer.from('audio'))
  files.set('/Downloads/Music/A.lrc',Buffer.from('[00:00]第一句'))
  const row={path:'/Downloads/Music/A.mp3',size:5,song:{...song,provider:'omsp'},added:12}
  assert.equal(await lib.copyOld({},[row]),1)
  assert.equal((await lib.lyrics(lib.tracks[0])).normal,'[00:00]第一句')
  assert.ok(files.has('/Downloads/Music/A.lrc'))
})

test('batch downloads only unique eligible tracks from the current account',async()=>{
  const {lib,control}=await setup()
  await lib.batch([song,song,{...song,id:'99',playable:false},{...song,id:'98',owner:'other'},
    {...song,id:'97',provider:'local'},{...song,id:'96'}],'lossless')
  await turn()
  assert.equal(control.requests,2)
  assert.equal(lib.tracks.length,2)
})

test('pausing during batch setup holds queued downloads until resumed', async()=>{
  const {lib,control}=await setup()
  control.wait=Promise.withResolvers()
  const staging=lib.batch([song,{...song,id:'321'}],'lossless')
  lib.pauseAll()
  await staging
  await turn()
  assert.equal(control.requests,0)
  assert.deepEqual(lib.tasks.map(t=>t.phase),['paused','paused'])
  lib.resumeAll()
  control.wait.resolve()
  await turn()
  assert.equal(lib.tracks.length,2)
})

test('clearing partial segments keeps the paused task and completed audio',async()=>{
  const {lib,control,files}=await setup()
  await lib.enqueue(song,'lossless')
  await turn()
  const finished=lib.pathFor(lib.tracks[0])
  control.respond=()=>control.requests===2?segment('abcd',0):segment('xxxx',2)
  await lib.enqueue({...song,id:'next'},'lossless')
  await turn()
  assert.equal(await lib.partialBytes(),4)
  assert.equal(await lib.partialBytes(true),0)
  assert.equal(lib.tasks[0].progress,0)
  assert.equal([...files.keys()].filter(p=>p.endsWith('.job')).length,1)
  assert.equal(lib.tasks.length,1)
  assert.equal(lib.tasks[0].phase,'failed')
  assert.ok(files.has(finished))
})

test('download confirmation counts duplicates, unavailable rows and already saved songs once',async()=>{
  const {lib}=await setup()
  const incoming=[song,song,{...song,id:'99',playable:false},{...song,id:'98',owner:'other'},
    {...song,id:'97',provider:'local'},{...song,id:'96'}]
  assert.deepEqual(lib.pendingDownloads(incoming).map(row=>row.id),[song.id,'96'])
  await lib.enqueue(song,'lossless')
  assert.deepEqual(lib.pendingDownloads(incoming).map(row=>row.id),['96'])
  await turn()
  assert.deepEqual(lib.pendingDownloads(incoming).map(row=>row.id),['96'])
})
test('downloads recover missing artwork and repair deleted sidecars without downloading audio twice',async()=>{
  const {lib,control,source,open,files}=await setup()
  let lookups=0
  source.artwork=async track=>{lookups++;return 'https://example.invalid/secret'}
  control.art=new Uint8Array([1,2,3]).buffer
  await lib.enqueue({...song,cover:''},'lossless')
  await turn()
  assert.equal(lookups,1)
  assert.match(lib.tracks[0].cover,/^file:.*\.jpg$/)
  files.delete(lib.tracks[0].cover.slice(7))
  const fresh=await open()
  assert.equal(fresh.missingArt,1)
  assert.equal(await fresh.repairArt(),1)
  assert.equal((await open()).missingArt,0)
  assert.equal(control.requests,1)
  assert.doesNotMatch(JSON.stringify([...files.values()]),/https:|secret/)
})
