import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { access, mkdtemp, open, readFile, rename, rm } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { randomUUID } from 'node:crypto'
import { stripTypeScriptTypes } from 'node:module'

const load = name => stripTypeScriptTypes(readFileSync(new URL(
  '../entry/src/main/ets/playback/' + name + '.ets', import.meta.url), 'utf8')
  .replace(/^import .*$/gm, '')).replaceAll('export ', '')
const build = Function('fs', 'util', 'DeviceSession', load('Snapshot') + '\n' + load('QueueStore') + '\nreturn QueueStore')
const track = { provider: 'omsp', id: '1', kind: 'songs', owner: 'scope-1', title: '春风', subtitle: '歌手',
  cover: 'https://example.invalid/private', playable: true, duration: 45000 }
const current = { phase: 'playing', mode: 'sequence', index: 0, position: 5000, track }
async function fixture(t) {
  const dir = await mkdtemp(join(tmpdir(), 'music-queue-'))
  t.after(() => rm(dir, { recursive: true, force: true }))
  const restored = [], reports = [], writes = []
  const transport = { queueRevision: 1, entries: () => [track], shuffleOrder: () => [],
    restore: (...args) => restored.push(args) }
  let scope = track.owner
  class DeviceSession { async read() { return { user: { id: 'same-user-id' }, scope } } }
  const fs = {
    OpenMode: { CREATE: 1, TRUNC: 2, WRITE_ONLY: 4 },
    access: path => access(path).then(() => true, () => false),
    open: async path => ({ fd: await open(path, 'w') }),
    write: async (file, bytes) => (await file.write(new Uint8Array(bytes))).bytesWritten,
    fsync: file => file.sync(), close: file => file.fd.close(),
    rename: async (from, to) => { writes.push(to); await rename(from, to) },
    readText: path => readFile(path, 'utf8')
  }
  const QueueStore = build(fs, { TextEncoder: class { encodeInto(s) { return new TextEncoder().encode(s) } },
    generateRandomUUID: randomUUID }, DeviceSession)
  const store = () => new QueueStore(dir, transport, failed => reports.push(failed))
  return { store, fs, dir, restored, reports, writes, changeAccount() { scope = 'different-session' } }
}

test('real files round-trip Chinese metadata and a newer cursor without rewriting the queue on every tick', async t => {
  const { store, dir, restored, writes } = await fixture(t)
  const writer = store()
  writer.update(current)
  for (let n = 1; n < 20; n++) writer.update({ ...current, position: n * 100 })
  await writer.flush({ ...current, position: 21000 })
  assert.equal(writes.length, 2)
  assert.doesNotMatch(await readFile(join(dir, 'queue-v1.json'), 'utf8'), /private/)
  await store().restore()
  assert.equal(restored[0][0][0].title, '春风')
  assert.equal(restored[0][3], 21000)
})

test('new login scope, canceled restoration and cleared queue cannot revive stale playback', async t => {
  const { store, restored, changeAccount } = await fixture(t)
  const writer = store()
  writer.update(current)
  await writer.flush(current)
  const reader = store()
  const loading = reader.restore()
  reader.cancelRestore()
  await loading
  assert.equal(restored.length, 0)
  changeAccount()
  await store().restore()
  assert.equal(restored.length, 0)
  await writer.flush({ phase: 'idle' })
  await store().restore()
  assert.equal(restored.length, 0)
})

test('a failed rename leaves the previous complete snapshot readable and the next save retries', async t => {
  const { store, fs, restored, reports } = await fixture(t)
  const writer = store()
  writer.update(current)
  await writer.flush(current)
  const original = fs.rename
  fs.rename = async () => { throw new Error('disk') }
  await writer.flush({ ...current, position: 9000 })
  assert.equal(reports.at(-1), true)
  await store().restore()
  assert.equal(restored.at(-1)[3], 5000)
  fs.rename = original
  await writer.flush({ ...current, position: 18000 })
  await store().restore()
  assert.equal(restored.at(-1)[3], 18000)
})


test('mixed queue restore requires all OMSP slots to still match',async t=>{
  const {store,dir,restored}=await fixture(t)
  const writer=store()
  writer.update(current)
  await writer.flush(current)
  const path=join(dir,'queue-v1.json')
  const snapshot=JSON.parse(await readFile(path,'utf8'))
  snapshot.tracks.push({...snapshot.tracks[0],owner:'scope-2'})
  const {writeFile}=await import('node:fs/promises')
  await writeFile(path,JSON.stringify(snapshot))
  await store().restore((provider,owner)=>owner==='scope-1')
  assert.equal(restored.length,0)
  await store().restore((provider,owner)=>provider==='omsp'&&['scope-1','scope-2'].includes(owner))
  assert.deepEqual(restored[0][0].map(song=>song.owner),['scope-1','scope-2'])
})
