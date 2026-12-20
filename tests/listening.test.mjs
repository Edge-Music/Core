import test from 'node:test'
import assert from 'node:assert/strict'
import { stripTypeScriptTypes } from 'node:module'
import { readFileSync } from 'node:fs'
import { createHash } from 'node:crypto'

const code = ['Catalog', 'AccountDigest', 'Shelf', 'Listening', 'Discovery'].map(file => stripTypeScriptTypes(
  readFileSync(new URL('../entry/src/main/ets/music/' + file + '.ets', import.meta.url), 'utf8')
    .replace(/^import .*$/gm, '').replace(/@ObservedV2|@Trace|@Computed/g, '')).replaceAll('export ', '')).join('\n')
const build = Function('util', 'cryptoFramework', 'DeviceSession', 'readFile', 'replaceFile',
  'const canIUse = () => true;' + code + '\nreturn { Shelf, Listening, personalizedMix }')
const song = { id: '101', kind: 'songs', provider: 'netease', title: '海边', subtitle: 'A / B · 海',
  artistNames: ['A','B','A'], duration: 90000, cover: 'https://signed.invalid/secret', owner: 'scope1', playable: true }
const day = new Date(2026, 10, 4, 9).getTime()

async function setup(initial = '') {
  const db = { data: initial, fail: false, writes: 0, user: '1', scope: 'scope1' }
  class DeviceSession {
    async read() { return { user: { id: db.user }, endpoint: 'https://secret.invalid', scope: db.scope } }
  }
  const util = { TextEncoder: class { encodeInto(s) { return Buffer.from(s) } },
    Base64Helper: class { encodeToStringSync(b) { return b.toString('base64') } } }
  const crypto = { createMd() {
    const hash = createHash('sha256')
    return { updateSync: ({data}) => hash.update(data), digestSync: () => ({data: hash.digest()}) }
  } }
  const { Shelf, Listening, personalizedMix } = build(util, crypto, DeviceSession,
    async path => path.includes('listening') ? db.data : '', async (_, json) => {
      db.writes++
      if (db.fail) throw Error()
      db.data = json
    })
  const shelf = new Shelf([{ provider: 'netease' }])
  await shelf.start('/example')
  const history = new Listening(shelf)
  await history.start('/example')
  return { db, shelf, history, personalizedMix }
}

test('short skips, resume and single repeats count by playback ticket and time slot', async () => {
  const { history, db } = await setup()
  history.advance(song, 3000, 1, 90000, day)
  await history.flush()
  assert.equal(db.writes, 1)
  assert.equal((await setup(db.data)).history.tracks.length, 1)
  history.advance(song, 2000, 2, 90000, day)
  await history.flush()
  assert.equal(history.recent.length, 1)
  assert.equal(history.totals.plays, 0)
  history.advance(song, 3000, 2, 90000, day)
  history.advance(song, 1500, 2, 90000, day)
  await history.flush()
  assert.equal(history.totals.plays, 1)
  assert.equal(history.totals.millis, 6500)
  history.advance(song, 5000, 3, 90000, day + 43200000)
  await history.flush()
  assert.deepEqual(history.totals.slots, [0,1,0,1])
  assert.equal(history.totals.millis, 11500)
  assert.deepEqual(history.totals.artists.map(a => a.plays), [2,2])
  assert.equal(history.recent.length, 1)
  assert.doesNotMatch(db.data, /scope1|secret|signed.invalid/)
  const restored = await setup(db.data)
  assert.equal(restored.history.totals.plays, 2)
})

test('half-length short tracks qualify and account changes hide and rebind records', async () => {
  const { db, shelf, history } = await setup()
  history.advance(song, 1999, 1, 4000, day)
  assert.equal(history.tracks.length, 1)
  history.advance(song, 1, 1, 4000, day)
  assert.equal(history.tracks.length, 1)
  db.user = '2'
  await shelf.refresh()
  assert.equal(history.tracks.length, 0)
  db.user = '1'
  db.scope = 'new'
  await shelf.refresh()
  assert.equal(history.tracks[0].owner, 'new')
})

test('history retries a failed snapshot and refuses to replace a damaged archive', async () => {
  const { db, history } = await setup()
  db.fail = true
  history.advance(song, 5000, 1, 0, day)
  await history.flush()
  assert.equal(history.issue, 'write')
  db.fail = false
  await history.flush()
  assert.equal(history.issue, '')
  assert.equal(JSON.parse(db.data).records.length, 1)
  const broken = await setup('{"version":1,"records":[{}]}')
  broken.history.advance(song, 5000, 1, 0, day)
  await broken.history.flush()
  assert.equal(broken.history.issue, 'read')
  assert.equal(broken.db.writes, 0)
})

test('daily order is untouched, explore filters known songs and ranks artist affinity, familiar uses repeats', async () => {
  const { personalizedMix } = await setup()
  const a = { ...song, id: 'a', title: '陌生', artistNames: ['C'] }
  const b = { ...song, id: 'b', title: '海边小路', artistNames: ['B'] }
  const old = { ...song, id: 'c', title: '去年', artistNames: ['D'] }
  const rows = [{ song: old, plays: 10, last: day - 365 * 86400000 }, { song, plays: 8, last: day }]
  const mix = mode => personalizedMix([a, song, b], [], [], mode, rows, day)
  assert.deepEqual(mix('daily'), [a, song, b])
  assert.deepEqual(mix('fresh'), [b, a])
  assert.equal(mix('familiar')[0], song)
})


test('confirmed removal suppresses the current play but permits an explicit replay', async () => {
  const { history, db } = await setup()
  history.advance(song, 5000, 1, 90000, day)
  history.advance(song, 250, 1, 90000, day)
  history.removing = history.tracks[0]
  history.cancelRemoval()
  await history.erase()
  assert.equal(history.recent.length, 1)
  history.removing = history.tracks[0]
  await history.erase()
  history.advance(song, 6000, 1, 90000, day)
  await history.flush()
  assert.equal(history.recent.length, 0)
  assert.equal(history.totals.plays, 0)
  assert.equal(JSON.parse(db.data).records.length, 0)
  history.advance(song, 5000, 2, 90000, day)
  assert.equal(history.totals.plays, 1)
})

test('clear only removes signed-in records and preserves other account data after restart', async () => {
  const { history, shelf, db } = await setup()
  history.advance(song, 5000, 1, 90000, day)
  db.user = '2'
  db.scope = 'scope2'
  await shelf.refresh()
  history.advance({ ...song, owner: 'scope2', id: '202' }, 5000, 2, 90000, day)
  history.clearing = true
  await history.erase()
  assert.equal(history.tracks.length, 0)
  const restored = await setup(db.data)
  assert.deepEqual(restored.history.tracks.map(t => t.id), ['101'])
})

test('history keeps the most recently heard thousand distinct tracks per account', async () => {
  const { history, db } = await setup()
  history.advance(song, 5000, 1, 90000, day)
  await history.flush()
  const row = JSON.parse(db.data).records[0]
  const records = Array.from({ length: 1000 }, (_, i) => ({ ...row, song: { ...row.song, id: String(i) } }))
  const full = await setup(JSON.stringify({ version: 1, records }))
  full.history.advance({ ...song, id: 'new' }, 5000, 2, 90000, day)
  await full.history.flush()
  assert.equal(full.history.tracks.length, 1000)
  assert.equal(full.history.tracks[0].id, 'new')
  assert.equal(full.history.tracks.at(-1).id, '998')
})
