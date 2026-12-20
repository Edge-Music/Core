import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

async function load(name, prefix = '') {
  const code = readFileSync(new URL('../entry/src/main/ets/' + name + '.ets', import.meta.url), 'utf8')
  return import('data:text/javascript;base64,' +
    Buffer.from(prefix + stripTypeScriptTypes(code.replace(/^import .*$/gm, ''))).toString('base64'))
}
const { palette, luminance } = await load('theme/Palette')
const { Dynamics, monitorAudio } = await load('playback/Dynamics')
const rgb = (red, green, blue) => ({ red, green, blue })

test('the player reserves a single lyric row across gaps, track changes and split lyrics', () => {
  const page = readFileSync(new URL('../entry/src/main/ets/music/MusicPage.ets', import.meta.url), 'utf8')
  const getter = page.match(/get previewLyric\(\): string \{[\s\S]*?\n  \}/)[0]
  const view = Function(stripTypeScriptTypes('class Player { ' + getter + ' }') + '\nreturn new Player()')()
  view.model = { stageLine: undefined, showingLyrics:false }
  assert.equal(view.previewLyric, '')
  for (const text of ['第一句', '第一句', '下一句']) {
    view.model.stageLine = {text}
    assert.equal(view.previewLyric, text)
  }
  view.model.showingLyrics = true
  assert.equal(view.previewLyric, '')
  view.model.showingLyrics = false
  view.model.stageLine = undefined
  assert.equal(view.previewLyric, '')
  const row = page.slice(page.indexOf('Text(this.previewLyric)'), page.indexOf('PlaybackTimeline({'))
  assert.match(row, /\.height\('24fp'\)\.maxLines\(1\)/)
  assert.match(row, /Visibility\.Visible : Visibility\.Hidden/)
})

test('neutral artwork keeps the user accent, muted artwork can use a vivid detail', () => {
  assert.equal(palette(rgb(2, 2, 2), rgb(250, 252, 254)), '')
  assert.equal(palette(rgb(NaN, -1, 500), rgb(0, 0, 0)), '')
  const bright = rgb(255, 225, 60)
  assert.equal(palette(rgb(128, 128, 128), bright), palette(bright, bright))
})

test('derived SparkUI primary text and buttons have contrast in both modes', () => {
  let checked = 0
  for (let i = 0; i < 4096; i++) {
    const sample = rgb((i >> 8) * 17, ((i >> 4) & 15) * 17, (i & 15) * 17)
    const css = palette(sample, sample)
    if (!css) continue
    const colors = [...css.matchAll(/#(..)(..)(..)/g)].map(m =>
      luminance(rgb(...m.slice(1).map(v => parseInt(v, 16)))))
    const [light, lightFg, , dark, darkFg] = colors
    assert.equal(colors.length, 6)
    assert.ok((lightFg + 0.05) / (light + 0.05) >= 4.5)
    assert.ok((dark + 0.05) / (darkFg + 0.05) >= 4.5)
    checked++
  }
  assert.ok(checked > 3900)
})

test('16-bit and 32-bit stereo preserve anti-phase energy and settle on silence', () => {
  for (const format of [1, 3]) {
    const block = format === 1 ? new Int16Array([12000, -12000]) : new Int32Array([800000000, -800000000])
    const meter = new Dynamics()
    meter.capture(block.buffer, block.byteLength, format, 2)
    assert.equal(meter.tick(), 0)
    meter.enabled = true
    meter.capture(block.buffer, block.byteLength, format, 2)
    assert.equal(meter.tick(), 1)
    for (let n = 0; n < 20; n++) meter.tick()
    assert.equal(meter.tick(), 0)
    meter.capture(block.buffer, block.byteLength, format, 2)
    meter.reset()
    assert.equal(meter.tick(), 0)
  }
})

test('unknown formats, incomplete frames and old data beyond valid bytes are ignored', () => {
  const meter = new Dynamics()
  meter.enabled = true
  const buf = new Int16Array([0, 0, 32000, 32000]).buffer
  meter.capture(buf, 6, 1, 2)
  meter.capture(buf, 8, 2, 2)
  meter.capture(buf, -1, 1, 2)
  assert.equal(meter.tick(), 0)
})

test('renderer has exactly one underlying read, optional hooks and original bytes even on visual failure', async () => {
  const meter = new Dynamics()
  meter.enabled = true
  meter.capture = () => { throw new Error('simulated visual failure') }
  const calls = []
  const native = {
    fill: () => { calls.push('fill'); return 0 },
    fillForWriteData: buf => { calls.push('write'); new Uint8Array(buf).set([3, 4]); return 2 },
    seekToAsync: async ms => calls.push(ms)
  }
  const decoder = monitorAudio(native, meter, 1, 1)
  const buffer = new ArrayBuffer(4)
  assert.equal(decoder.fillForWriteData(buffer), 2)
  assert.deepEqual([...new Uint8Array(buffer)], [3, 4, 0, 0])
  await decoder.seekToAsync(525)
  assert.equal(decoder.fill(buffer), 0)
  assert.deepEqual(calls, ['write', 525, 'fill'])
  assert.equal(monitorAudio({ fill: native.fill }, meter, 1, 1).fillForWriteData, undefined)
})

function artworkHarness() {
  const component = readFileSync(new URL('../entry/src/main/ets/music/CoverArt.ets', import.meta.url), 'utf8')
    .split('  build()')[0].replace(/^import .*$/gm, '').replace(/@\w+(\(.*?\))?/g, '')
    .replace('export struct CoverArt', 'class CoverArt extends MockComponent') + '}'
  const releases = []
  const updates = []
  let resolvePicker
  const wait = new Promise(resolve => { resolvePicker = resolve })
  class MockComponent {
    getUniqueId() { return 1 }
    getUIContext() {
      return { getComponentSnapshot: () => ({ get: async () => ({ release: () => releases.push(1) }) }) }
    }
  }
  const view = Function('MockComponent', 'effectKit', 'palette',
    stripTypeScriptTypes(component) + '\nreturn new CoverArt()')(MockComponent, { createColorPicker: () => wait }, palette)
  view.url = 'first'
  view.sample = true
  view.picked = (...args) => updates.push(args)
  return { view, updates, releases, finish: () => resolvePicker({
    getMainColorSync: () => rgb(190, 60, 90), getHighestSaturationColor: () => rgb(240, 60, 80)
  }) }
}

test('an old cover cannot repaint the next track or a disposed page', async () => {
  for (const action of ['switch', 'dispose', 'disable', 'current']) {
    const { view, updates, releases, finish } = artworkHarness()
    const pending = view.extract(0)
    await Promise.resolve()
    if (action === 'switch') view.url = 'next'
    if (action === 'dispose') view.aboutToDisappear()
    if (action === 'disable') { view.sample = false; view.schedule() }
    finish()
    await pending
    assert.equal(updates.length, action === 'current' ? 1 : 0)
    assert.equal(releases.length, 1)
  }
})

test('a cancelled capture releases its bitmap without waiting for the color picker', async () => {
  const { view, updates, releases } = artworkHarness()
  const pending = view.extract(0)
  view.aboutToDisappear()
  await pending
  assert.equal(updates.length, 0)
  assert.equal(releases.length, 1)
})

test('old preferences keep their accent with both optional effects disabled', async () => {
  const { AppearanceStore, Appearance } = await load('theme/Appearance',
    'const entries = new Map([["accent","violet"]]); const preferences = {getPreferencesSync: () => ({getSync: (k,v) => entries.get(k) ?? v, putSync: (k,v) => entries.set(k,v), flush: async()=>{} })};')
  const store = new AppearanceStore({})
  assert.deepEqual(store.read(), new Appearance('system', 'violet', false, false))
  for (const accent of ['none','orange','red','yellow','green','violet','rose','blue']) {
    await store.save(new Appearance('dark', accent, true, true))
    assert.equal(store.read().accent, accent)
    assert.equal(store.read().matchCover, true)
    assert.equal(store.read().rhythm, true)
  }
  await store.save(new Appearance())
  assert.deepEqual(store.read(), new Appearance())
})

test('three bands separate bass, lead and high tones at real PCM sample rates', () => {
  for (const rate of [44100,48000,96000]) {
    for (const [band,hz] of [70,900,9500].entries()) {
      const meter = new Dynamics()
      meter.enabled = true
      const pcm = new Int16Array(8192)
      for (let i=0;i<4096;i++) {
        pcm[i*2]=11000*Math.sin(2*Math.PI*hz*i/rate)
        pcm[i*2+1]=-pcm[i*2]
      }
      const original = pcm.slice()
      meter.capture(pcm.buffer,pcm.byteLength,1,2,rate)
      meter.tick()
      assert.equal(meter.bands.indexOf(Math.max(...meter.bands)),band)
      assert.deepEqual(pcm,original)
      for(let i=0;i<16;i++) meter.tick()
      assert.deepEqual(meter.bands,[0,0,0])
    }
  }
})

test('clock releases late keep-awake requests and preserves a pre-existing window setting', async () => {
  const code = readFileSync(new URL('../entry/src/main/ets/music/NightClock.ets',import.meta.url),'utf8')
    .split('@ComponentV2')[0].replace(/^import .*$/gm,'').replace('export class','class')
  const lease = Function(stripTypeScriptTypes(code)+'\nreturn new WakeLease()')()
  const calls = []
  const win = {getWindowProperties:()=>({isKeepScreenOn:false}),setWindowKeepScreenOn:async v=>calls.push(v)}
  lease.set(win)
  lease.set(win)
  await lease.set()
  assert.deepEqual(calls,[true,false])
  await lease.set({...win,getWindowProperties:()=>({isKeepScreenOn:true})})
  await lease.set()
  assert.deepEqual(calls,[true,false])
})

test('player style validates stored fields and keeps overrides across restart and reset', async () => {
  const code = readFileSync(new URL('../entry/src/main/ets/theme/PlayerStyle.ets',import.meta.url),'utf8')
    .replace(/^import .*$/gm,'').replace(/@ObservedV2|@Trace/g,'').replace('export class','class')
  const data = {size:120,secondary:-1,clock:-1,gap:600,still:'true',
    user_preference_Playing_HorizontalMode_index:'2',user_preference_Lyic_desktop:'1',
    user_preference_playing_mix:'1',user_preference_fade_in_out:'1'}
  const Style = Function('preferences',stripTypeScriptTypes(code)+'\nreturn PlayerStyle')({
    getPreferencesSync:()=>({getSync:(k,v)=>data[k]??v,putSync:(k,v)=>data[k]=v,flush:async()=>{}})
  })
  const a = new Style()
  a.start({})
  assert.deepEqual([a.size,a.secondary,a.clockSize],[23,1,96])
  assert.deepEqual([a.desk,a.autoPip,a.mixAudio,a.fadeAudio],['clock',true,true,true])
  a.desk='plain'; a.autoPip=false; a.floatSize=22; a.floatSimple=true; a.systemLyrics=false
  assert.deepEqual([a.gap,a.still],[60,false])
  assert.equal(a.springPreset(),'default')
  await a.save()
  await a.importSpring(0.4,140,20)
  assert.equal(a.springPreset(),'smooth')
  a.spring('snappy')
  assert.deepEqual([a.stiffness,a.mass,a.damping],[280,0.22,12])
  a.spring('smooth')
  assert.equal(a.springPreset(),'smooth')
  a.damping=18
  a.gap=85; a.still=true
  a.particles=false; a.particleCount=72
  a.record=true; a.centered=true; a.secondary=2; a.size=28; a.clockSize=128
  await a.save()
  const b = new Style()
  b.start({})
  assert.deepEqual([b.record,b.centered,b.secondary,b.size,b.clockSize],[true,true,2,28,128])
  assert.deepEqual([b.gap,b.still],[85,true])
  assert.deepEqual([b.desk,b.autoPip,b.floatSize,b.floatSimple,b.systemLyrics],['plain',false,22,true,false])
  assert.deepEqual([b.particles,b.particleCount],[false,72])
  await b.importSpring(0.3,200,15)
  assert.deepEqual([b.springPreset(),b.damping,b.mass,b.stiffness],['custom',18,0.4,140])
  b.split = 0.55
  b.resetLyrics()
  a.start({})
  assert.deepEqual([a.gap,a.still,a.centered,a.size],[60,false,false,23])
  assert.deepEqual([a.split,a.record,a.secondary,a.clockSize],[0.55,true,2,128])
  assert.deepEqual([a.particles,a.particleCount],[false,72])
  b.reset()
  assert.equal(b.springPreset(),'default')
  a.start({})
  assert.deepEqual([a.gap,a.still],[60,false])
  assert.deepEqual([a.record,a.centered,a.secondary,a.size,a.clockSize],[false,false,1,23,96])
  assert.deepEqual([a.particles,a.particleCount],[true,48])
})


test('split handle stays bounded on resize, cover swipes ignore diagonals and respect split mode',async()=>{
  const {dragRatio,playerWidth,coverAction}=await load('music/StageLayout')
  for(const width of [568,688,930,1128]){
    const start=playerWidth(width,0.42)
    assert.ok(start>0 && start<=width-24)
    for(const delta of [-10000,0,10000]){
      const r=dragRatio(width,start,delta)
      assert.ok(r>=0.3 && r<=0.65)
      assert.ok(playerWidth(width,r)>=Math.min(308,(width-24)/2))
    }
  }
  assert.equal(coverAction(-90,10,true,true),'next')
  assert.equal(coverAction(90,10,false,false),'previous')
  assert.equal(coverAction(90,85,false,false),'')
  assert.equal(coverAction(1,90,false,true),'collapse')
  assert.equal(coverAction(1,-90,false,false),'expand')
  assert.equal(coverAction(1,-90,true,false),'')
})

test('search history is bounded, deduplicated and removed when recording is disabled',async()=>{
  const code=readFileSync(new URL('../entry/src/main/ets/music/Personal.ets',import.meta.url),'utf8')
    .replace(/^import .*$/gm,'').replace(/@ObservedV2|@Trace/g,'').replace('export class','class')
  const saved={}
  const Personal=Function('preferences','util',stripTypeScriptTypes(code)+'\nreturn Personal')({
    getPreferencesSync:()=>({getSync:(k,v)=>saved[k]??v,putSync:(k,v)=>saved[k]=v,flush:async()=>{}})
  },{generateRandomUUID:()=> 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'})
  const prefs=new Personal()
  prefs.start({})
  assert.equal(prefs.autoFill,true)
  await prefs.save()
  await prefs.setAutoFill(false,true)
  assert.equal(prefs.autoFill,false)
  await prefs.setAutoFill(true)
  await prefs.setAutoFill(false,true)
  assert.equal(prefs.autoFill,true)
  for(let i=0;i<16;i++) prefs.record(String(i))
  prefs.record(' 7 ')
  assert.equal(prefs.terms[0],'7')
  assert.equal(prefs.terms.length,12)
  prefs.clear('7')
  assert.equal(prefs.terms.length,11)
  prefs.remember=false
  prefs.clear()
  prefs.record('secret')
  await prefs.configure()
  const cold=new Personal()
  cold.start({})
  assert.equal(cold.slots.length,1)
  assert.deepEqual(cold.terms,[])
  assert.equal(cold.remember,false)
  await cold.configure(cold.slots[0])
  assert.equal(cold.slots.length,0)
})

test('OMSP aliases and ordering follow the slot across restarts, failures and removal',async()=>{
  const code=readFileSync(new URL('../entry/src/main/ets/music/Personal.ets',import.meta.url),'utf8')
    .replace(/^import .*$/gm,'').replace(/@ObservedV2|@Trace/g,'').replace('export class','class')
  const saved={}
  let fail=false
  const Personal=Function('preferences','util',stripTypeScriptTypes(code)+'\nreturn Personal')({
    getPreferencesSync:()=>({getSync:(k,v)=>saved[k]??v,putSync:(k,v)=>saved[k]=v,flush:async()=>{if(fail)throw Error()}})
  },{generateRandomUUID:()=>crypto.randomUUID()})
  const prefs=new Personal()
  prefs.start({})
  await prefs.configure()
  await prefs.configure()
  const [a,b]=prefs.slots
  assert.equal(await prefs.rename('__proto__','bad'),false)
  await prefs.rename(a,'  小屋   甲 ')
  await prefs.rename('omsp','🎵'.repeat(30))
  assert.equal(await prefs.move(a,-1),false)
  assert.equal(await prefs.move(b,-1),true)
  fail=true
  assert.equal(await prefs.move(b,1),false)
  assert.equal(await prefs.rename(a,'lost'),false)
  fail=false
  const cold=new Personal()
  cold.start({})
  assert.deepEqual(cold.slots,[b,a])
  assert.equal(cold.aliases[a],'小屋 甲')
  assert.equal(cold.aliases.omsp,'🎵'.repeat(18))
  await cold.configure(a)
  assert.equal(JSON.parse(saved.aliases)[a],undefined)
  assert.equal(await cold.rename(a,'gone'),false)
  assert.equal(await cold.rename('omsp',' '),true)
  assert.deepEqual(cold.aliases,{})
})

test('vinyl motor pauses and resumes without resetting its angle or consulting playback position', () => {
  const source = readFileSync(new URL('../entry/src/main/ets/music/DiscArt.ets', import.meta.url), 'utf8')
  const methods = source.slice(source.indexOf('  sync(): void'),source.indexOf('  build()'))
  const view = Function(stripTypeScriptTypes('class Disc { '+methods+' }')+'\nreturn new Disc()')()
  const calls = []
  const motor = {play(){calls.push('play')},pause(){calls.push('pause')},cancel(){calls.push('cancel')}}
  view.getUIContext = () => ({ createAnimator(options) {
    assert.equal(options.duration,30000)
    assert.equal(options.easing,'linear')
    assert.equal(options.iterations,-1)
    calls.push('create')
    return motor
  }})
  view.visible = true
  view.spinning = true
  view.sync()
  motor.onFrame(127)
  view.sync()
  view.spinning = false
  view.sync()
  view.spinning = true
  view.sync()
  assert.equal(view.angle,127)
  view.aboutToDisappear()
  assert.deepEqual(calls,['create','play','pause','play','cancel'])
})

test('the foldable shelf ignores stale queues, disabled songs and an already centered selection', () => {
  const source = readFileSync(new URL('../entry/src/main/ets/music/RecordRack.ets', import.meta.url), 'utf8')
  const methods = source.slice(source.indexOf('  get vinyl()'),source.indexOf('  aboutToAppear()')) + source.slice(source.indexOf('  private select('),source.indexOf('  @Builder'))
  const view = Function(stripTypeScriptTypes('class Rack { '+methods+' }')+'\nreturn new Rack()')()
  const changes=[]
  view.model = {playback:{index:0},transport:{queueRevision:2,jump:i=>changes.push(i)},style:{rack:'disc',save(){}}}
  view.revision=1
  view.tracks=[{playable:true},{playable:true},{playable:false}]
  view.select(1)
  view.revision=2
  for (const index of [-1,0,1,2,3]) view.select(index)
  assert.deepEqual(changes,[1])
  for (const style of ['cover','grid','disc']) {
    view.cycle()
    assert.equal(view.model.style.rack,style)
  }
})



test('forced widget updates hold the previous lyric through pause and gaps but clear on seek and track replacement', async () => {
  const {heldCue, lineAt} = await load('music/Lyrics')
  const code = readFileSync(new URL('../entry/src/main/ets/music/MusicModel.ets', import.meta.url),'utf8')
  const getter = code.match(/get stageLine\(\): LineCue \| undefined \{[\s\S]*?\n  \}/)[0]
  const update = code.match(/private surfaces\(.*?\): void \{[\s\S]*?\n  \}/)[0]
  const frames = []
  const player = Function('heldCue','Cards',stripTypeScriptTypes('class Player { '+getter+'\n'+update+' }')+';return new Player()')(
    heldCue,{update:(_,line,force)=>frames.push([line,force])})
  player.windows={refresh:()=>{}}
  player.lines=[{start:300,end:700,text:'A'},{start:2000,end:3000,text:'B'}]
  player.playback={track:{title:'song'},position:900,phase:'playing'}
  assert.equal(lineAt(player.lines,900),-1)
  player.surfaces()
  player.playback.phase='paused'
  player.surfaces(true)
  player.playback.position=3100
  player.surfaces(true)
  player.playback.position=800
  player.surfaces()
  player.playback.position=0
  player.surfaces()
  player.lines=[]
  player.playback={track:{title:'next'},position:900,phase:'playing'}
  player.surfaces(true)
  assert.deepEqual(frames,[['A',false],['A',true],['B',true],['A',false],['',false],['',true]])
  const card=readFileSync(new URL('../entry/src/main/ets/widget/NowPlaying.ets', import.meta.url),'utf8')
  assert.doesNotMatch(card,/this.playing && this.line/)
})
