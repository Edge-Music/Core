import test from 'node:test'
import assert from 'node:assert/strict'
import { stripTypeScriptTypes } from 'node:module'
import { readFileSync } from 'node:fs'
import { createHash, randomUUID } from 'node:crypto'

const code = ['Catalog', 'Discovery', 'AccountDigest', 'Shelf'].map(file => stripTypeScriptTypes(
  readFileSync(new URL('../entry/src/main/ets/music/' + file + '.ets', import.meta.url), 'utf8')
    .replace(/^import .*$/gm, '').replace(/@ObservedV2|@Trace/g, '')).replaceAll('export ', '')).join('\n')
const build = Function('util', 'cryptoFramework', 'DeviceSession', 'readFile', 'replaceFile',
  'const canIUse = () => true;' + code + '\nreturn { Shelf, blendSongs, Discovery }')
const a = { kind: 'songs', owner: 'n1', provider: 'netease', id: '123', title: '云', subtitle: 'A',
  playable: true, duration: 99, cover: 'https://example.invalid/?secret' }
const b = { ...a, owner: 'o1', provider: 'omsp' }
function setup() {
  const db = { text: '', fail: false, writes: 0 }
  const users = {
    netease: { scope: 'n1', user: { id: '7' }, endpoint: '', credential: 'private' },
    omsp: { scope: 'o1', user: { id: '7' }, endpoint: 'https://omsp.invalid/?secret', credential: 'private' }
  }
  class Session {
    constructor(provider) { this.provider = provider }
    async read() { return users[this.provider] }
  }
  const util = {
    generateRandomUUID: randomUUID,
    TextEncoder: class { encodeInto(v) { return Buffer.from(v) } },
    Base64Helper: class { encodeToStringSync(v) { return v.toString('base64') } }
  }
  const crypto = { createMd() {
    const md = createHash('sha256')
    return { updateSync: blob => md.update(blob.data), digestSync: () => ({ data: md.digest() }) }
  } }
  const { Shelf, blendSongs, Discovery } = build(util, crypto, Session, async () => db.text, async (_, data) => {
    db.writes++
    if (db.fail) throw Error()
    db.text = data
  })
  const sources = Object.keys(users).map(provider => ({ provider, liked: async () => false, favorite: async () => {} }))
  const shelf = new Shelf(sources)
  return { db, users, shelf, sources, blendSongs, Discovery }
}

test('cross-service lists keep distinct tracks, reject duplicates and never persist secrets', async () => {
  const { db, users, shelf } = setup()
  await shelf.start('/test')
  assert.equal(await shelf.nameList('', '   '), false)
  assert.equal(await shelf.nameList('', ' 放松 '), true)
  assert.equal(await shelf.nameList('', '放松'), false)
  const id = shelf.lists[1].id
  for (const item of [a, b, b]) {
    await shelf.inspect(item)
    await shelf.membership(id, item, true)
  }
  assert.equal(shelf.lists[1].tracks.length, 2)
  assert.doesNotMatch(db.text, /secret|private|omsp.invalid|"o1"|"n1"/)
  const host = users.omsp.endpoint
  users.omsp.endpoint = 'https://other.invalid'
  users.netease.scope = 'new'
  await shelf.refresh()
  assert.deepEqual(shelf.lists[1].tracks.map(t => t.owner), ['new'])
  await shelf.nameList(id, '改名')
  users.omsp.endpoint = host
  users.omsp.scope = 'again'
  await shelf.refresh()
  assert.deepEqual(shelf.lists[1].tracks.map(t => t.owner), ['again', 'new'])
  const row = shelf.lists[1].tracks[0]
  await shelf.inspect(row)
  await shelf.membership(id, row, false)
  assert.equal(shelf.lists[1].tracks.length, 1)
  await shelf.deleteList('hearts')
  await shelf.deleteList(id)
  assert.deepEqual(shelf.lists.map(list => list.id), ['hearts'])
})

test('corrupt file is not overwritten and failed save does not publish speculative entries', async () => {
  const { db, shelf } = setup()
  db.text = '{'
  await shelf.start('/test')
  assert.equal(shelf.status, 'read')
  await shelf.nameList('', 'new')
  assert.equal(db.writes, 0)
  db.text = ''
  await shelf.refresh()
  db.fail = true
  assert.equal(await shelf.nameList('', 'new'), false)
  assert.equal(shelf.lists.length, 1)
  assert.equal(shelf.status, 'write')
})

test('late favorite response cannot rebind an old account or overwrite newer song status', async () => {
  const { users, shelf, sources, db } = setup()
  await shelf.start('/test')
  const req = Promise.withResolvers()
  sources[0].liked = () => req.promise
  const old = shelf.inspect(a)
  await shelf.inspect(b)
  req.resolve(true)
  await old
  assert.equal(shelf.cloud, false)
  const write = Promise.withResolvers()
  sources[1].favorite = () => write.promise
  const saving = shelf.favorite(true)
  users.omsp.user.id = '8'
  await shelf.refresh()
  write.resolve()
  await saving
  assert.equal(db.writes, 0)
  assert.equal(shelf.busy, false)
  assert.equal(shelf.action, undefined)
})

test('cloud rejection and local cache failure are distinct, and user can retry', async () => {
  const { sources, shelf, db } = setup()
  await shelf.start('/test')
  await shelf.inspect(a)
  sources[0].favorite = async () => { throw Error() }
  await shelf.favorite(true)
  assert.equal(shelf.status, 'cloud')
  assert.equal(shelf.cloud, false)
  sources[0].favorite = async () => {}
  db.fail = true
  await shelf.favorite(true)
  assert.equal(shelf.status, 'cache')
  assert.equal(shelf.cloud, true)
  db.fail = false
  sources[0].liked = async () => true
  await shelf.inspect(a)
  assert.equal(shelf.contains('hearts', a), true)
  await shelf.favorite(false)
  assert.equal(shelf.contains('hearts', a), false)
})

test('daily mix alternates services, explore excludes known entries, familiar leads with saved songs', () => {
  const { blendSongs } = setup()
  const c = { ...a, id: '456' }
  assert.deepEqual(blendSongs([a, c, b], [], [], 'daily'), [a, b, c])
  assert.deepEqual(blendSongs([a, b], [a, c], [b], 'fresh'), [a, c])
  assert.deepEqual(blendSongs([a, b], [a, c], [b], 'familiar'), [b, a, c])
})

test('independent feed failures preserve other sections and cancelled responses are ignored', async () => {
  const { Discovery } = setup()
  const pending = Promise.withResolvers()
  const home = new Discovery([{ provider: 'netease', read: async q => {
    if (q.feed === 'daily') return pending.promise
    if (q.feed === 'charts') throw Error()
    return [a]
  } }])
  home.start()
  await new Promise(resolve => setImmediate(resolve))
  assert.deepEqual(home.charts.failed, ['netease'])
  assert.deepEqual(home.picks.items, [a])
  home.stop()
  pending.resolve([b])
  await new Promise(resolve => setImmediate(resolve))
  assert.deepEqual(home.daily.items, [])
})


test('complete heart replacement is scoped to one account and rolls back failed writes', async () => {
  const { shelf,db,users } = setup()
  await shelf.start('/test')
  await shelf.inspect(b)
  await shelf.favorite(true)
  shelf.action = undefined
  await shelf.syncHearts(async () => [a])
  assert.ok(shelf.contains('hearts',b))
  assert.ok(shelf.contains('hearts',a))
  db.fail = true
  await assert.rejects(shelf.syncHearts(async () => []))
  assert.ok(shelf.contains('hearts',a))
  db.fail = false
  const pending = Promise.withResolvers()
  const running = shelf.syncHearts(() => pending.promise)
  users.netease = { scope:'n2',user:{id:'9'},endpoint:'' }
  await shelf.refresh()
  pending.resolve([a])
  await assert.rejects(running)
  await shelf.syncHearts(async () => [])
  assert.ok(shelf.contains('hearts',b))
  assert.equal(JSON.parse(db.text).lists[0].tracks.length,2)
})

test('widget hearts verify cloud state, skip duplicate writes and respect a mid-request track change',async()=>{
  const {shelf,sources}=setup()
  await shelf.start('/test')
  const changes=[]
  sources[0].favorite=async(song,value)=>changes.push(value)
  let current=true
  assert.equal(await shelf.cardFavorite(a,true,()=>current),true)
  assert.equal(shelf.contains('hearts',a),true)
  sources[0].liked=async()=>true
  assert.equal(await shelf.cardFavorite(a,true,()=>current),true)
  sources[0].liked=async()=>{current=false;return true}
  assert.equal(await shelf.cardFavorite(a,false,()=>current),false)
  assert.deepEqual(changes,[true])
  assert.equal(shelf.action,undefined)
  assert.equal(shelf.busy,false)
})

test('simultaneous OMSP sessions keep separate collections, hidden tracks and favorite writes for identical song IDs',async()=>{
  const {db,users,shelf,sources}=setup()
  users.extra={...users.omsp,scope:'other',endpoint:'https://another.invalid'}
  const writes=[]
  sources.push({provider:'omsp',slot:'extra',liked:async()=>false,favorite:async song=>writes.push(song.owner)})
  await shelf.start('/test')
  const track={...b,owner:'other'}
  await shelf.nameList('','List')
  const id=shelf.lists[1].id
  for(const item of [b,track]){
    await shelf.inspect(item)
    await shelf.membership(id,item,true)
  }
  assert.equal(shelf.lists[1].tracks.length,2)
  assert.equal(await shelf.cardFavorite(track,true,()=>true),true)
  assert.deepEqual(writes,['other'])
  assert.equal(shelf.contains('hearts',b),false)
  assert.doesNotMatch(db.text,/another.invalid|private/)
  delete users.extra
  await shelf.refresh()
  assert.equal(shelf.lists[1].tracks.length,1)
  assert.equal(shelf.storedSong(track),undefined)
  assert.equal(shelf.lists[1].tracks[0].owner,'o1')
})

test('optimistic heart is scoped to the song and account, rolls back on failure and blocks a second tap', async () => {
  const { shelf, sources } = setup()
  await shelf.start('/test')
  const req = Promise.withResolvers()
  sources[0].liked = () => req.promise
  const first = shelf.cardFavorite(a, true, () => true)
  assert.equal(shelf.heartPending(a), true)
  assert.equal(shelf.heartPending(b), false)
  assert.equal(shelf.displayHeart(a), true)
  assert.equal(shelf.contains('hearts', a), false)
  assert.equal(shelf.displayHeart(b), false)
  assert.equal(shelf.displayHeart({ ...a, owner: 'other' }), false)
  assert.equal(shelf.displayHeart({ ...a, id: '456' }), false)
  assert.equal(await shelf.cardFavorite(a, false, () => true), false)
  req.reject(new Error('offline'))
  assert.equal(await first, false)
  assert.equal(shelf.heartPending(a), false)
  assert.equal(shelf.displayHeart(a), false)
  assert.equal(shelf.busy, false)
})

test('heart survives commit, reverts a failed removal and cancels a pending change on account refresh', async () => {
  const { shelf, sources } = setup()
  await shelf.start('/test')
  assert.equal(await shelf.cardFavorite(a, true, () => true), true)
  assert.equal(shelf.displayHeart(a), true)
  sources[0].liked = async () => true
  sources[0].favorite = async () => { throw Error('offline') }
  const removal = shelf.cardFavorite(a, false, () => true)
  assert.equal(shelf.displayHeart(a), false)
  assert.equal(await removal, false)
  assert.equal(shelf.displayHeart(a), true)
  const req = Promise.withResolvers()
  sources[0].liked = () => req.promise
  const stale = shelf.cardFavorite(a, false, () => true)
  await shelf.refresh()
  assert.equal(shelf.displayHeart(a), true)
  req.resolve(false)
  assert.equal(await stale, false)
  assert.equal(shelf.displayHeart(a), true)
})
