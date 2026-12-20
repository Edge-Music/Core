import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

const source = readFileSync(new URL('../entry/src/main/ets/playback/SystemPlayback.ets', import.meta.url), 'utf8')
const build = Function('avSession', 'wantAgent', 'backgroundTaskManager', 'deviceInfo', 'canIUse',
  stripTypeScriptTypes(source.replace(/^import .*$/gm, '')).replace('export ', '') + '\nreturn SystemPlayback')
const turn = () => new Promise(resolve => setImmediate(resolve))
const song = { id: '1', owner: 'private-session', title: 'Test', subtitle: 'Artist', provider: 'omsp', cover: '' }
function state(phase, position = 0) {
  return { phase, track: song, duration: 150000, index: 3, total: 5, mode: 'sequence', position }
}
function setup(start = async () => {}, device = { deviceType: 'phone', sdkApiVersion: 22 }) {
  const actions = [], listeners = {}, metadata = [], states = [], warnings = []
  const desktop = []
  const session = {
    async enableDesktopLyric(enabled) { desktop.push(enabled); if(device.unsupported) throw Error('unsupported') },
    on(key, callback) { listeners[key] = callback },
    async activate() { actions.push('activate') },
    async destroy() { actions.push('destroy') },
    async setLaunchAbility() {},
    async setAVMetadata(data) { metadata.push(data) },
    async setAVPlaybackState(data) { states.push(data) }
  }
  const avSession = {
    async createAVSession() { return session },
    LoopMode: { LOOP_MODE_SEQUENCE: 0, LOOP_MODE_SINGLE: 1, LOOP_MODE_LIST: 2, LOOP_MODE_SHUFFLE: 3 },
    PlaybackState: { PLAYBACK_STATE_PLAY: 2, PLAYBACK_STATE_PAUSE: 3, PLAYBACK_STATE_BUFFERING: 11 }
  }
  const wantAgent = { async getWantAgent() { return {} }, OperationType: {}, WantAgentFlags: {} }
  const modes = []
  const manager = {
    BackgroundMode: { AUDIO_PLAYBACK: 2 },
    async startBackgroundRunning(ctx, value) { modes.push(value); actions.push('start'); await start() },
    async updateBackgroundRunning(ctx, value) { modes.push(value) },
    async stopBackgroundRunning() { actions.push('stop') }
  }
  const SystemPlayback = build(avSession, wantAgent, manager, device, () => true)
  const controls = new Proxy({}, { get: (_, name) => (...args) => actions.push([name, ...args]) })
  const bridge = new SystemPlayback({ abilityInfo: {} }, controls, value => warnings.push(value))
  return { bridge, actions, listeners, metadata, states, warnings, modes, desktop }
}

test('cold queue restore does not start background playback or activate system controls', async () => {
  const { bridge, actions } = setup()
  bridge.update(state('paused'))
  await turn()
  await bridge.close()
  assert.deepEqual(actions, [])
})

test('pause received while a background request is pending releases the granted task', async () => {
  const delayed = Promise.withResolvers()
  const { bridge, actions } = setup(() => delayed.promise)
  bridge.update(state('playing'))
  await turn()
  bridge.update(state('paused'))
  delayed.resolve()
  await turn()
  assert.deepEqual(actions, ['start', 'stop'])
  await bridge.close()
})

test('playback controls remain idempotent commands and no callbacks survive disposal', async () => {
  const { bridge, actions, listeners, metadata, states } = setup()
  bridge.update(state('loading'))
  await turn()
  bridge.update(state('playing'))
  await turn()
  bridge.update(state('playing', 100))
  await turn()
  assert.equal(states.length, 2)
  assert.equal(metadata.length, 1)
  assert.doesNotMatch(JSON.stringify(metadata), /private-session/)
  listeners.play()
  listeners.pause()
  listeners.seek(1300)
  listeners.playNext()
  listeners.playPrevious()
  listeners.setLoopMode(3)
  listeners.stop()
  assert.deepEqual(actions.slice(-7), [['play'], ['pause'], ['seek', 1300], ['step', 1], ['step', -1], ['setMode', 'shuffle'], ['stop']])
  await bridge.close()
  listeners.play()
  assert.deepEqual(actions.slice(-2), ['stop', 'destroy'])
})

test('system notification failure does not prevent metadata publication', async () => {
  const { bridge, metadata, warnings } = setup(async () => { throw new Error() })
  bridge.update(state('playing'))
  await turn()
  assert.equal(warnings.at(-1), true)
  assert.equal(metadata.length, 1)
  await bridge.close()
})

test('switching tracks retains the task, while stalled loading releases it', async t => {
  t.mock.timers.enable({ apis: ['setTimeout'] })
  const { bridge, actions } = setup()
  for (const phase of ['playing', 'loading', 'playing', 'loading']) {
    bridge.update(state(phase))
    await turn()
  }
  assert.equal(actions.filter(a => a === 'start').length, 1)
  assert.ok(!actions.includes('stop'))
  t.mock.timers.tick(11000)
  await turn()
  assert.equal(actions.at(-1), 'stop')
  await bridge.close()
})


test('AVSession receives only the current track lyrics, including after a late network response', async () => {
  const { bridge, metadata } = setup()
  const a = state('playing')
  const b = { ...state('playing'), track: { ...song, id: '2', title: 'Second' } }
  bridge.update(a)
  await turn()
  bridge.lyrics(a, '[00:01.000]first')
  await turn()
  assert.equal(metadata.at(-1).lyric, '[00:01.000]first')
  bridge.update(b)
  await turn()
  bridge.lyrics(a, '[00:02.000]late')
  await turn()
  assert.equal(metadata.at(-1).title, 'Second')
  assert.equal(metadata.at(-1).lyric, undefined)
  await bridge.close()
})

test('API 22 on a 2in1 keeps background playback independent from unavailable session controls', async () => {
  const { bridge, actions, warnings } = setup(undefined, {deviceType: '2in1', sdkApiVersion: 22})
  bridge.update(state('playing'))
  await turn()
  assert.deepEqual(actions, ['start'])
  assert.deepEqual(warnings, [true])
  await bridge.close()
  assert.deepEqual(actions, ['start', 'stop'])
})

test('AVSession publishes art asynchronously, rejects stale decodes and releases the pixel maps', async () => {
  const { bridge, metadata } = setup()
  const first = Promise.withResolvers(), second = Promise.withResolvers()
  const released = []
  const bitmap = id => ({id,async release(){released.push(id)}})
  bridge.loadArtwork = track => track.id === '1' ? first.promise : second.promise
  bridge.update(state('playing'))
  await turn()
  assert.equal(metadata.at(-1).title,'Test')
  const next = {...state('playing'),track:{...song,id:'2',title:'Second'}}
  bridge.update(next)
  await turn()
  second.resolve(bitmap(2))
  await turn()
  first.resolve(bitmap(1))
  await turn()
  assert.deepEqual(released,[1])
  assert.equal(metadata.at(-1).mediaImage.id,2)
  bridge.lyrics(next,'[00:00]fine')
  await turn()
  assert.equal(metadata.at(-1).mediaImage.id,2)
  assert.equal(metadata.at(-1).lyric,'[00:00]fine')
  await bridge.close()
  assert.deepEqual(released,[1,2])
})

test('cold restore waits to load artwork until playback starts and never publishes a signed URL',async()=>{
  const { bridge, metadata }=setup()
  let loads=0
  bridge.loadArtwork=async()=>{ loads++; throw Error('offline') }
  const track={...song,cover:'https://example.invalid/art?token=private'}
  bridge.update({...state('paused'),track})
  await turn()
  assert.equal(loads,0)
  bridge.update({...state('loading'),track})
  await turn()
  assert.equal(loads,1)
  assert.doesNotMatch(JSON.stringify(metadata),/token=private/)
  await bridge.close()
})

test('downloads and playback share one task and release it only after both finish',async()=>{
  const {bridge,actions,modes}=setup()
  bridge.transfer(true)
  await turn()
  bridge.update(state('playing'))
  await turn()
  bridge.update(state('paused'))
  await turn()
  assert.deepEqual(modes,[['dataTransfer'],['audioPlayback','dataTransfer'],['dataTransfer']])
  assert.equal(actions.includes('stop'),false)
  bridge.transfer(false)
  await turn()
  await bridge.close()
  assert.equal(actions.filter(v=>v==='start').length,1)
  assert.equal(actions.filter(v=>v==='stop').length,1)
})

test('ending a download leaves background audio active',async()=>{
  const {bridge,actions,modes}=setup()
  bridge.update(state('playing'))
  await turn()
  bridge.transfer(true)
  await turn()
  bridge.transfer(false)
  await turn()
  assert.deepEqual(modes.at(-1),['audioPlayback'])
  assert.equal(actions.includes('stop'),false)
  await bridge.close()
})

test('desktop lyric support follows API 23 and the system play callback, without breaking playback on unsupported hardware',async()=>{
  for(const sdkApiVersion of [22,23]){
    const {bridge,listeners,desktop,states}=setup(undefined,{deviceType:'phone',sdkApiVersion,unsupported:true})
    bridge.update(state('playing'))
    await turn()
    listeners.play()
    bridge.desktopLyrics(false)
    listeners.play()
    assert.deepEqual(desktop,sdkApiVersion===22?[]:[true,true,false,false])
    assert.equal(states.at(-1).state,2)
    await bridge.close()
  }
})
