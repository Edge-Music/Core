import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
import { createHash, randomUUID } from 'node:crypto'

const code = ['music/Catalog', 'music/AccountDigest', 'music/Shelf', 'music/Listening', 'playback/Sound',
  'upgrade/LegacyLibrary', 'upgrade/Migration','upgrade/LibraryArchive'].map(file => stripTypeScriptTypes(
    readFileSync(new URL('../entry/src/main/ets/' + file + '.ets', import.meta.url), 'utf8')
      .replace(/^import .*$/gm, '').replace(/@ObservedV2|@Trace|@Computed/g, '')).replaceAll('export ', '')).join('\n')
const build = Function('util', 'cryptoFramework', 'DeviceSession', 'readFile', 'replaceFile', 'preferences',
  'const canIUse = () => true;' + code + '\nreturn { Shelf, Listening, Sound, inspectLibrary, planImport, combineLists, bindKey, migratedId, exportLibrary, previewLibrary, restoreLibrary }')
const source = { id: 'old', url: 'https://example.invalid/path?key=private', auth: { user: { id: 7 }, token: 'credential' } }
const song = { id: 101, name: '海边', artists: [{ name: 'A' }], source, meta: { url: 'signed' } }
const second = { id: 102, name: '初雪', sourceID: 'old' }
const json = JSON.stringify
const values = {
  user_data_source: json([source]), playlist: json([song, second, song]), last_song: json(second),
  aggregation_playlist: json([{ id: 17, name: '喜欢', songs: [] }]),
  aggregation_playlist_songs_17: json([song, song, second]),
  play_records: json({ unknown_key: { song, firstPlayTime: 1, lastPlayTime: 2, playCount: 9 } }),
  user_preference_play_mode: '2', user_preference_playing_level: '350000', user_preference_download_level: '999000',
  user_preference_vol_left: '0.64', user_preference_vol_right: '-1', user_preference_interrupting_continue: '0', user_preference_v3_auto_topup: '0',
  user_preference_spring_animation_params: json({mass:0.22,stiffness:280,damping:12,private:'hidden'}),
  user_preference_v3_theme_override: 'dark', user_preference_eq_enabled: '1',
  user_preference_eq_gains_db: '1,2,3,4,5,6,7,8,9,10', user_preference_drc_enabled: '1', user_preference_drc_preset: 'Night'
}

async function setup(db = {}) {
  class DeviceSession {
    async read() { return { user: { id: db.user ?? '7' }, endpoint: db.url ?? source.url, scope: db.scope ?? 'active' } }
  }
  const util = { generateRandomUUID: randomUUID, TextEncoder: class { encodeInto(s) { return Buffer.from(s) } },
    Base64Helper: class { encodeToStringSync(b) { return b.toString('base64') } } }
  const crypto = { createMd() {
    const hash = createHash('sha256')
    return { updateSync: ({data}) => hash.update(data), digestSync: () => ({data: hash.digest()}) }
  } }
  const { Shelf, Listening, Sound, inspectLibrary, planImport, combineLists, bindKey, migratedId, exportLibrary, previewLibrary, restoreLibrary } = build(
    util, crypto, DeviceSession, async path => db[path] ?? '', async (path, data) => {
      if (db.fail) throw Error()
      db[path] = data
    }, { getPreferencesSync: () => ({ getSync: key => db[key] ?? '', putSync: (key,v) => db[key] = v, flush: async () => {} }) })
  const shelf = new Shelf([{ provider: 'omsp' }])
  await shelf.start('/test')
  const history = new Listening(shelf)
  await history.start('/test')
  const sound = new Sound(() => {})
  sound.start({})
  const inspect = (patch, downloads) => inspectLibrary({ ...values, ...patch }, {
    account: (url, id) => bindKey('omsp', url, id), playlist: migratedId }, downloads)
  const plan = (patch, empty = true, downloads) => planImport(inspect(patch, downloads), shelf, empty)
  const merge = p => shelf.mergeIncoming(rows => combineLists(rows, p.lists, shelf))
  return { shelf, history, sound, inspect, plan, merge, db, dump:()=>exportLibrary(shelf,history),
    preview:text=>previewLibrary(text,shelf), restore:p=>restoreLibrary(p,shelf,history) }
}

test('legacy preview strips nested secrets, keeps queue repeats and respects existing queue', async () => {
  const { inspect, plan } = await setup()
  const p = plan()
  assert.doesNotMatch(json([inspect(), p]), /private|example.invalid|credential|signed/)
  assert.deepEqual(p.queue.map(t => t.id), ['101', '102', '101'])
  assert.equal(p.index, 1)
  assert.equal(p.mode, 'loop')
  assert.deepEqual(plan({}, false).queue, [])
  assert.deepEqual(plan({playlist:'[]'}).queue.map(t => t.id), ['102'])
})

test('same name and repeat imports keep user edits and real listening time after restart', async () => {
  const { shelf, history, plan, merge, db } = await setup()
  const p = plan()
  assert.ok(await shelf.nameList('', '喜欢'))
  assert.ok(await merge(p))
  assert.equal(shelf.lists[2].name, '喜欢 (2)')
  assert.ok(await shelf.nameList(p.lists[0].id, '自定义'))
  await history.importHistory(p.history)
  assert.equal(history.totals.millis, 0)
  assert.deepEqual(history.totals.slots, [0,0,0,0])
  history.advance(p.queue[0], 5000, 1, 90000, Date.now())
  await history.flush()
  assert.ok(await merge(plan()))
  await history.importHistory(plan().history)
  const cold = await setup(db)
  assert.deepEqual(cold.shelf.lists.map(t => t.name), ['', '喜欢', '自定义'])
  assert.deepEqual(cold.shelf.lists[2].tracks.map(t => t.id), ['101', '102'])
  assert.equal(cold.history.totals.plays, 10)
  assert.equal(cold.history.totals.millis, 5000)
  assert.doesNotMatch(json(db), /private|example.invalid|credential|signed/)
})

test('mismatched identities, duplicate registrations, conflicts and stale previews fail closed', async () => {
  for (const db of [{user:'8'}, {url:'https://other.invalid'}]) {
    const { plan } = await setup(db)
    assert.deepEqual([plan().lists,plan().queue,plan().history], [[],[],[]])
  }
  const { plan, shelf, merge, db } = await setup()
  assert.deepEqual(plan({user_data_source:json([source, source])}).queue, [])
  assert.deepEqual(plan({aggregation_playlist:json([{id:17,name:'冲突',songs:[second]}])}).lists, [])
  assert.deepEqual(plan({playlist:json([{...song,source:{...source,auth:{user:{id:8}}}}]),last_song:'null'}).queue, [])
  const p = plan()
  db.scope = 'changed'
  await shelf.refresh()
  await assert.rejects(merge(p))
})

test('failed stores retry independently without duplicating history or publishing a failed list', async () => {
  const { plan, shelf, history, merge, db } = await setup()
  const p = plan()
  db.fail = true
  assert.equal(await merge(p), false)
  assert.equal(shelf.lists.length, 1)
  await assert.rejects(history.importHistory(p.history))
  db.fail = false
  assert.ok(await merge(p))
  await history.importHistory(p.history)
  assert.equal((await setup(db)).history.totals.plays, 9)
})

test('only recognized preferences fill a fresh profile, preserving existing and damaged profiles', async () => {
  const { sound, plan, db } = await setup()
  const p = plan()
  assert.equal(p.resume, false)
  assert.equal(p.autoFill, false)
  assert.deepEqual(p.spring,{mass:0.22,stiffness:280,damping:12})
  assert.equal(p.theme, 'dark')
  await sound.importIfUnset(p.sound)
  assert.deepEqual([sound.value.stream,sound.value.download,sound.value.left,sound.value.right],
    ['lossless','hires',64,100])
  assert.deepEqual([sound.value.equalizer,sound.value.compress,sound.value.preset], [true,true,3])
  const old = db.profile
  await (await setup(db)).sound.importIfUnset(plan({user_preference_vol_left:'0'}).sound)
  assert.equal(db.profile, old)
  db.profile = '{'
  await assert.rejects((await setup(db)).sound.importIfUnset(p.sound))
  assert.equal(db.profile, '{')
})


test('3.2 download index filters broken rows, mismatched keys, traversal and wrong accounts', async () => {
  const row = { song, path:'/Downloads/Music/海边.mp3',size:1000,downloadTime:1 }
  const { plan } = await setup()
  const records = {download_101:json(row),download_999:json(row),download_bad:'{'}
  const result = plan({},true,records)
  assert.equal(result.audio.length,1)
  assert.doesNotMatch(json(result.audio),/credential|signed|private/)
  assert.equal(plan({},true,{download_101:json({...row,path:'/Downloads/../Music/song'})}).audio.length,0)
  assert.equal((await setup({user:'42'})).plan({},true,records).audio.length,0)
})


test('portable backup preserves per-slot listening and merges twice without duplicating records',async()=>{
  const a=await setup()
  const p=a.plan()
  await a.merge(p)
  await a.history.importHistory(p.history)
  a.history.advance(p.queue[0],5000,1,90000,Date.now())
  await a.history.flush()
  const text=a.dump()
  assert.doesNotMatch(text,/active|private|credential|signed|https:|offlineId/)
  const b=await setup({scope:'new'})
  const plan=b.preview(text)
  assert.equal(plan.tracks,2)
  assert.equal(plan.history.length,1)
  assert.equal(b.shelf.lists.length,1)
  await b.restore(plan)
  await b.restore(b.preview(text))
  const cold=await setup(b.db)
  assert.equal(cold.history.totals.plays,10)
  assert.equal(cold.history.totals.millis,5000)
  assert.deepEqual(cold.history.totals.slots,a.history.totals.slots)
  assert.equal(cold.shelf.lists[1].tracks.length,2)
  const other=await setup({user:'8'})
  assert.equal(other.preview(text).skipped,3)
  assert.equal(other.preview(text).tracks,0)
})

test('archive rejects corrupt counts, local paths and stale previews before writing',async()=>{
  const a=await setup()
  await a.merge(a.plan())
  await a.history.importHistory(a.plan().history)
  const text=a.dump()
  const raw=JSON.parse(text)
  raw.history[0].plays++
  assert.throws(()=>a.preview(json(raw)))
  const invalid=JSON.parse(text)
  invalid.lists[0].tracks[0].offlineId='../audio'
  assert.throws(()=>a.preview(json(invalid)))
  const b=await setup()
  const plan=b.preview(text)
  b.db.scope='replacement'
  await b.shelf.refresh()
  await assert.rejects(b.restore(plan))
  assert.equal(b.dump(),'')
})

test('invalid legacy spring values do not block recovery of valid songs',async()=>{
  const {plan}=await setup()
  for(const invalid of ['{',json({mass:'0.3',stiffness:200,damping:15}),json({mass:0.3,stiffness:240,damping:0})]){
    const result=plan({user_preference_spring_animation_params:invalid})
    assert.equal(result.spring,undefined)
    assert.equal(result.queue.length,3)
  }
})
