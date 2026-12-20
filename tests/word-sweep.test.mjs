import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

const source = readFileSync(new URL('../entry/src/main/ets/music/SweepTiming.ets',import.meta.url),'utf8')
const {wordEnd,distribute,sweepFraction,projectedPosition} = await import('data:text/javascript;base64,'+
  Buffer.from(stripTypeScriptTypes(source.replace(/^import .*$/gm,''))).toString('base64'))

test('a sustained word sweeps continuously and a rest does not borrow time from the next word',()=>{
  const line={end:6000,words:[{start:1000,end:3000},{start:4100,end:6300}]}
  const box={width:28}
  distribute([box],line.words[0].start,wordEnd(line,0))
  assert.deepEqual([900,1000,1500,2000,2500,3000,3900].map(time=>sweepFraction(box,time)),[0,0,.25,.5,.75,1,1])
  assert.equal(wordEnd(line,1),6000)
})

test('wrapped words cross lines by painted width and seeking backward restores the right amount',()=>{
  const [a,b]=[{width:30},{width:90}]
  distribute([a,b],500,1700)
  assert.equal(a.end,800)
  assert.equal(b.start,800)
  assert.equal(sweepFraction(b,1250),.5)
  assert.equal(sweepFraction(b,700),0)
  assert.equal(sweepFraction(a,650),.5)
})

test('untimed endings, a stalled renderer and pause stay bounded',()=>{
  const line={end:-1,words:[{start:1000,end:-1},{start:1500,end:-1}]}
  assert.equal(wordEnd(line,0),1500)
  assert.equal(wordEnd(line,1),1860)
  assert.equal(projectedPosition(1000,120,true),1120)
  assert.equal(projectedPosition(1000,8000,true),1300)
  assert.equal(projectedPosition(1000,120,false),1000)
  assert.equal(projectedPosition(200,-30,true),200)
})
