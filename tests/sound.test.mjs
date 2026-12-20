import test from 'node:test'
import assert from 'node:assert/strict'
import { stripTypeScriptTypes } from 'node:module'
import { readFileSync } from 'node:fs'

const source = readFileSync(new URL('../entry/src/main/ets/playback/Sound.ets', import.meta.url), 'utf8')
  .replace(/^import .*$/gm, '').replace(/@ObservedV2|@Trace/g, '')
const stored = new Map()
const { Profile, Sound, configure, normalize } = Function('preferences', stripTypeScriptTypes(source)
  .replaceAll('export ', '') + '\nreturn { Profile, Sound, configure, normalize }')({
  getPreferencesSync() { return { getSync: k => stored.get(k), putSync: (k,v) => stored.set(k,v), flush: async () => {} } }
})

test('audio profile bounds invalid values and does not persist derived control state', () => {
  const profile = normalize({stream: 'malformed', download: 'hires', left: -50, right: 180,
    preset: NaN, equalizer: 'true', gains: [-90,200,NaN,0,0,0,0,0,0,0]})
  assert.equal(profile.left, 0)
  assert.equal(profile.right, 100)
  assert.equal(profile.preset, 0)
  assert.equal(profile.stream, 'exhigh')
  assert.equal(profile.download, 'hires')
  assert.equal(profile.equalizer, false)
  assert.deepEqual(profile.gains.slice(0,3), [-12,12,0])
})

test('all curves are distinct and editable without changing the preset or saved profile', async () => {
  const sound = new Sound(() => {})
  sound.start({})
  for (let i = 0; i < 10; i++) {
    sound.selectCurve(i)
    assert.equal(sound.curve, String(i))
    assert.equal(sound.value.gains.length, 10)
  }
  sound.change(p => { p.gains[0] = -9; p.download = 'lossless'; p.left = 75 })
  await sound.save()
  const reload = new Sound(() => {})
  reload.start({})
  assert.equal(reload.value.gains[0], -9)
  assert.equal(reload.value.download, 'lossless')
  assert.equal(reload.value.stream, 'exhigh')
  reload.selectCurve(9)
  assert.notEqual(reload.value.gains[0], -9)
  reload.reset()
  assert.deepEqual(reload.value, new Profile())
})

test('decoder receives live channel and compressor settings even if the EQ is unavailable', () => {
  const log = []
  const decoder = {
    setEqGains() { throw Error() },
    setChannelVolumes(l,r) { log.push([l,r]) },
    setDrcParams(...params) { log.push(params) },
    setDrcEnabled(on) { log.push(on) }
  }
  const profile = new Profile()
  profile.compress = true
  profile.left = 67
  assert.equal(configure(decoder, profile), false)
  assert.deepEqual(log[0], [0.67,1])
  assert.equal(log[1].length, 5)
  assert.equal(log[2], true)
  decoder.setEqGains = values => { assert.equal(values.length, 10) }
  decoder.setEqEnabled = on => { assert.equal(on, false) }
  assert.equal(configure(decoder, profile), true)
})
