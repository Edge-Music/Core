import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

const source = readFileSync(new URL('../entry/src/main/ets/system/Tabletop.ets', import.meta.url), 'utf8')
const make = Function('display', stripTypeScriptTypes(source.replace(/^import .*$/gm,'')
  .replace(/@ObservedV2|@Trace|export /g,'')) + '\nreturn { Tabletop, rackSplit }')

function fixture(status=3) {
  let listener
  const display = {
    FoldStatus:{FOLD_STATUS_UNKNOWN:0,FOLD_STATUS_HALF_FOLDED:3},
    status, isFoldable:()=>true, getFoldStatus:()=>display.status,
    on:(type,cb)=>{assert.equal(type,'foldStatusChange'); listener=cb},
    off:(type,cb)=>{assert.equal(listener,cb); listener=undefined},
    getDefaultDisplaySync:()=>({rotation:0,height:2584}),
    getCurrentFoldCreaseRegion:()=>({displayId:0,creaseRects:[{top:1194,left:0,width:1828,height:196}]})
  }
  const chrome={top:30,pixelsToVp:px=>px/3,bounds:()=>({displayId:0,windowRect:{top:0,height:2584}})}
  const {Tabletop,rackSplit}=make(display)
  const posture=new Tabletop()
  posture.attach(chrome)
  return {display,chrome,posture,rackSplit,change:value=>{display.status=value;listener(value)},listening:()=>!!listener}
}

test('cold half fold accepts a later track and subtracts window origin plus safe area exactly once',()=>{
  const {chrome,posture,rackSplit,listening}=fixture()
  assert.equal(posture.active(true,false),false)
  assert.equal(posture.active(true,true),true)
  assert.equal(posture.active(false,true),false)
  const split=rackSplit(800,posture.start,posture.end)
  assert.equal(split.upper,368)
  assert.equal(split.upper+split.gap,1390/3-30)
  chrome.bounds=()=>({displayId:0,windowRect:{top:120,height:2300}})
  posture.refresh()
  assert.equal(posture.start,328)
  posture.detach()
  assert.equal(listening(),false)
})

test('dismissal survives metrics and foreground changes until the next fold cycle',()=>{
  const {posture,display,change}=fixture(1)
  assert.equal(posture.active(true,true),false)
  change(3)
  assert.equal(posture.active(true,true),true)
  posture.close()
  change(3)
  posture.refresh()
  assert.equal(posture.active(true,true),false)
  change(1)
  assert.equal(posture.active(true,true),false)
  display.status=3
  posture.refresh()
  assert.equal(posture.active(true,true),true)
  change(2)
  assert.equal(posture.active(true,true),false)
  posture.detach()
})

test('manual mode works without a hinge or auto mode and never reopens itself after exit',()=>{
  const {posture,rackSplit,change}=fixture(1)
  posture.open()
  assert.equal(posture.active(false,true),true)
  assert.deepEqual(rackSplit(600,0,0),{upper:292,gap:16})
  posture.refresh()
  assert.equal(posture.active(true,true),true)
  posture.close()
  assert.equal(posture.active(true,true),false)
  change(3)
  posture.open()
  change(1)
  assert.equal(posture.active(true,true),false)
  posture.detach()
})

test('ordinary pages cannot be covered by inactive fold panes',()=>{
  const page=readFileSync(new URL('../entry/src/main/ets/music/MusicPage.ets',import.meta.url),'utf8')
  const build=page.slice(page.indexOf('  build() {'),page.indexOf('  standard() {'))
  assert.doesNotMatch(build,/FolderStack/)
  assert.match(build,/if \(this.tabletop\)[\s\S]*?RecordRack\([\s\S]*?\} else \{\s*this.standard\(\)/)
})


test('rotated crease and mismatched external display do not reuse the previous screen gap',()=>{
  const {posture,display,rackSplit}=fixture()
  display.getDefaultDisplaySync=()=>({rotation:1,height:2584})
  display.getCurrentFoldCreaseRegion=()=>({displayId:0,creaseRects:[{top:0,left:1194,width:196,height:1828}]})
  posture.refresh()
  assert.equal(posture.start,368)
  display.getCurrentFoldCreaseRegion=()=>({displayId:7,creaseRects:[{top:1194,left:0,width:1828,height:196}]})
  posture.refresh()
  assert.deepEqual(rackSplit(800,posture.start,posture.end),{upper:392,gap:16})
  display.getCurrentFoldCreaseRegion=()=>{throw Error('switching display')}
  posture.refresh()
  assert.equal(posture.active(true,true),true)
  assert.equal(posture.start,0)
  posture.detach()
})
