import test from 'node:test'
import assert from 'node:assert/strict'
import { stripTypeScriptTypes } from 'node:module'
import { readFileSync } from 'node:fs'

const source = readFileSync(new URL('../entry/src/main/ets/system/Windows.ets', import.meta.url), 'utf8')
  .split('export class LyricWindows')[1].replaceAll('@Trace', '')
const stage = readFileSync(new URL('../entry/src/main/ets/system/LyricStage.ets',import.meta.url),'utf8')
  .replace(/^import .*$/gm,'').replace(/@ObservedV2|@Trace|export /g,'')
const chrome = readFileSync(new URL('../entry/src/main/ets/system/WindowUtils.ets',import.meta.url),'utf8')
  .replace(/^import .*$/gm,'').replace(/@ObservedV2|@Trace|export /g,'')
const AvoidAreaType={TYPE_SYSTEM:0,TYPE_NAVIGATION_INDICATOR:1,TYPE_CUTOUT:2}
const build = Function('abilityAccessCtrl','display','window','PiPWindow','typeNode','XComponentController','CaptionNode',
  stripTypeScriptTypes(chrome + stage + 'class LyricWindows' + source) + '\nreturn LyricWindows')

function setup(grant = false) {
  const log = []
  const handlers = new Map()
  const win = {
    async resize(w,h){log.push([w,h])}, async moveWindowTo(){},
    async setUIContent(path){log.push(path)}, async showWindow(){log.push('show')},
    async destroyWindow(){log.push('destroy')}, async startMoving(){log.push('move')}
  }
  const controller = {
    on(key, fn) {handlers.set(key,fn)}, off(key){handlers.delete(key)},
    setAutoStartEnabled(value){log.push(['auto',value])},
    async startPiP(){handlers.get('stateChange')('started')},
    async stopPiP(){handlers.get('stateChange')('stopped')},
    updatePiPControlStatus(_, status){ log.push(status) }
  }
  const pip = { isPiPEnabled:()=>true, create:async()=>controller, PiPTemplateType:{}, VideoPlayControlGroup:{},
    PiPState:{STARTED:'started',STOPPED:'stopped',ERROR:'error'},
    PiPControlType:{VIDEO_PLAY_PAUSE:0,VIDEO_NEXT:1,VIDEO_PREVIOUS:2}, PiPControlStatus:{PLAY:'play',PAUSE:'pause'} }
  const Windows = build({createAtManager:()=>({checkAccessTokenSync:()=>grant?0:-1})},
    {getDefaultDisplaySync:()=>({densityPixels:2,width:1080,height:2000})},
    {AvoidAreaType,WindowType:{}, createWindow:async()=>{log.push('global');return win}},pip,
    {createNode:()=>({dispose(){log.push('dispose')}})},class {},
    class { set(line,detail){log.push([line,detail])} release(){log.push('release')} })
  const windows = new Windows()
  windows.stage = {createSubWindow:async()=>{log.push('child');return win}}
  return {windows,handlers,pip,log,win}
}

test('floating lyrics select a child window without the privileged grant, support dragging and clean up', async () => {
  for (const grant of [false,true]) {
    const {windows,log} = setup(grant)
    await windows.toggleFloat({applicationInfo:{accessTokenId:1}})
    assert.equal(windows.floating,true)
    assert.equal(windows.inApp,!grant)
    assert.equal(log[0],grant?'global':'child')
    assert.deepEqual(log[1],[720,208])
    windows.move()
    await windows.hide()
    assert.deepEqual(log.slice(-2),['move','destroy'])
    assert.equal(windows.inApp,false)
  }
})

test('failed window setup frees the partially created window', async () => {
  const {windows,win,log} = setup()
  win.setUIContent = async () => { throw Error() }
  await windows.toggleFloat({applicationInfo:{accessTokenId:1}})
  assert.equal(windows.error,'float')
  assert.equal(windows.busy,false)
  assert.equal(windows.floating,false)
  assert.equal(log.at(-1),'destroy')
})

test('PiP follows captions, routes commands, and detaches both listeners on disposal', async () => {
  const {windows,handlers,log} = setup()
  const controls = []
  const player = {play:()=>controls.push('play'),pause:()=>controls.push('pause'),step:v=>controls.push(v)}
  globalThis.XComponentType = {SURFACE:1}
  try {
    await windows.togglePip({getHostContext:()=>({})},player)
    assert.equal(windows.pip,true)
    windows.refresh('first','translation',true)
    assert.deepEqual(log.slice(-2),[['first','translation'],'play'])
    const handler = handlers.get('controlEvent')
    handler({controlType:0,status:'pause'})
    handler({controlType:0,status:'play'})
    handler({controlType:1})
    handler({controlType:2})
    await windows.close()
    handler({controlType:1})
    assert.deepEqual(controls,['pause','play',1,-1])
    assert.equal(handlers.size,0)
    assert.equal(windows.pip,false)
    assert.deepEqual(log.slice(-2),['release','dispose'])
  } finally { delete globalThis.XComponentType }
})

test('immersive window serializes icon updates and ignores writes after detach',async()=>{
  const WindowUtils = Function('SparkColor','SparkUI','deviceInfo','window',stripTypeScriptTypes(chrome)+'\nreturn WindowUtils')(
    {alpha:(_,alpha)=>String(alpha)},{theme:{colors:{background:'canvas'}}},{deviceType:'phone'},{AvoidAreaType})
  const utils = new WindowUtils()
  const log = []
  const handlers=new Map()
  const area=(top=0,bottom=0,left=0,right=0)=>({
    topRect:{height:top},bottomRect:{height:bottom},leftRect:{width:left},rightRect:{width:right}
  })
  let areas=[area(108,18),area(0,48),area(90)]
  const main = {
    on(key,cb){handlers.set(key,cb)},
    off(key,cb){assert.equal(handlers.get(key),cb);handlers.delete(key)},
    getUIContext:()=>({px2vp:px=>px/3}),
    getWindowAvoidArea:type=>areas[type],
    async setWindowLayoutFullScreen(value){log.push(value)},
    async setWindowSystemBarProperties(props){log.push([props.isStatusBarLightIcon,props.isNavigationBarLightIcon])}
  }
  await utils.attach({getMainWindowSync:()=>main})
  const edges=()=>[utils.top,utils.bottom,utils.left,utils.right]
  assert.deepEqual(edges(),[36,16,0,0])
  areas=[area(),area(0,30),area(0,0,96)]
  handlers.get('windowSizeChange')()
  assert.deepEqual(edges(),[0,10,32,0])
  handlers.get('avoidAreaChange')({type:2,area:area(0,0,0,96)})
  assert.deepEqual(edges(),[0,10,0,32])
  await utils.icons(true)
  const pending = utils.icons(false)
  utils.detach()
  assert.equal(handlers.size,0)
  await pending
  assert.deepEqual(log,[true,[false,false],[true,true]])
})

test('automatic picture-in-picture arms without taking over the foreground and disarms on pause',async()=>{
  const {windows,log}=setup()
  const ui={getHostContext:()=>({})}
  globalThis.XComponentType={SURFACE:1}
  try{
    windows.autoPip(ui,{},true)
    await new Promise(resolve=>setImmediate(resolve))
    assert.equal(windows.pip,false)
    windows.autoPip(ui,{},false)
    assert.deepEqual(log.filter(v=>Array.isArray(v)&&v[0]==='auto'),[['auto',true],['auto',false]])
    await windows.close()
  }finally{delete globalThis.XComponentType}
})
