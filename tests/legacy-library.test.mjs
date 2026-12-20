import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

const ark = readFileSync(new URL('../entry/src/main/ets/upgrade/LegacyLibrary.ets', import.meta.url), 'utf8')
const { inspectLibrary } = await import('data:text/javascript;base64,' +
  Buffer.from(stripTypeScriptTypes(ark)).toString('base64'))

const encode = JSON.stringify
const accounts = [{ id: 'a', auth: { token: 'private-token' }, url: 'private-endpoint' }, { id: 'b' }]
const a = { id: 42, name: 'Track', source: accounts[0], meta: { url: 'private-media' } }
const b = { id: '42', name: 'Track', sourceID: 'b' }
const library = values => inspectLibrary({ user_data_source: encode(accounts), ...values })
const index = (songs, size = songs.length) => encode([{ id: 7, name: 'mix', songs, size }])
const split = 'aggregation_playlist_songs_7'

test('clean install or unrelated preferences do not imply an old library', () => {
  assert.equal(inspectLibrary({ user_preference_volume: '1' }).summary.detected, false)
})

test('queue preserves order, repeated tracks, identical IDs on different services, and independent visible sources', () => {
  const result = library({ playlist: encode([b, a, b]), show_user_data_source: encode([accounts[0]]),
    last_song: encode(a), user_preference_play_mode: '3' })
  assert.deepEqual(result.queue.map(t => t.sourceId), ['b', 'a', 'b'])
  assert.equal(result.last.id, '42')
  assert.deepEqual(result.visibleIds, ['a'])
  assert.equal(result.summary.sources, 2)
  assert.equal(result.mode, 3)
  assert.equal(result.summary.unresolved, 0)
})

test('credentials, endpoint and signed playback URL never reach the output', () => {
  const values = Object.freeze({ playlist: encode([a]), last_song: encode(a), aggregation_playlist: index([a]),
    play_records: encode({ arbitrary: { song: a, playCount: 9, firstPlayTime: 4, lastPlayTime: 6 } }) })
  const result = library(values)
  assert.doesNotMatch(encode(result), /private-|token|auth|url/i)
  assert.equal(result.history[0].plays, 9)
  assert.equal(result.history[0].last, 6)
})

test('conversion can stop before or after any 3.2 write without losing valid songs', () => {
  for (const data of [
    { aggregation_playlist: index([a]) },
    { aggregation_playlist: index([a]), [split]: encode([a]) },
    { aggregation_playlist: index([], 1), [split]: encode([a]) },
    { aggregation_playlist: index([], 1), [split]: encode([a]), aggregation_playlist_converted: '1' }
  ]) {
    const input = Object.freeze(data)
    const result = library(input)
    assert.equal(result.summary.collected, 1)
    assert.equal(result.summary.invalid + result.summary.conflicts, 0)
    assert.deepEqual(result, library(input))
  }
})

test('both versions retained when non-empty collections differ in order or source', () => {
  const result = library({ aggregation_playlist: index([a, b]), [split]: encode([b, a]) })
  assert.equal(result.summary.conflicts, 1)
  assert.deepEqual(result.collections[0].tracks.map(t => t.sourceId), ['b', 'a'])
  assert.deepEqual(result.collections[0].alternate.map(t => t.sourceId), ['a', 'b'])
})

test('a corrupt split value still allows inline songs, other fields remain readable', () => {
  const data = library({ [split]: '[', aggregation_playlist: index([a]), playlist: encode([null, b]),
    last_song: 'null', play_records: '[]', user_preference_play_mode: '33' })
  assert.equal(data.summary.invalid, 4)
  assert.equal(data.summary.collected, 1)
  assert.equal(data.summary.queued, 1)
  assert.equal(data.last, undefined)
  assert.equal(data.mode, undefined)
})

test('empty new list and a missing non-empty list are distinct', () => {
  assert.equal(library({ aggregation_playlist: index([]) }).summary.invalid, 0)
  assert.equal(library({ aggregation_playlist: index([], 13) }).summary.invalid, 1)
  assert.equal(library({ [split]: encode([a]) }).summary.orphans, 1)
})

test('unknown source, conflicting source IDs, and an unsafe numeric ID never guess another service', () => {
  const result = library({ playlist: encode([{ id: 0, sourceID: 0 }, { ...a, sourceID: 'b' },
    { id: 9007199254740992 }, { id: '9007199254740992', sourceID: 'a' }]) })
  assert.deepEqual(result.queue.map(t => t.id), ['0', '9007199254740992'])
  assert.equal(result.summary.unresolved, 1)
  assert.equal(result.summary.conflicts, 1)
  assert.equal(result.summary.invalid, 1)
})

test('malformed stores do not stop inspection of other sections', () => {
  for (const bad of [true, 123, null, 'null', '{}', '[false, null]', 'broken']) {
    const result = library({ playlist: bad, aggregation_playlist: index([a]) })
    assert.ok(result.summary.invalid > 0)
    assert.equal(result.summary.collected, 1)
  }
})
