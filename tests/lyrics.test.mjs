import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

const code = readFileSync(new URL('../entry/src/main/ets/music/Lyrics.ets', import.meta.url), 'utf8')
const { parseCues, lineAt, heldCue, buildLyrics, standardLyrics } = await import('data:text/javascript;base64,' +
  Buffer.from(stripTypeScriptTypes(code)).toString('base64'))

test('visualizer holds an entire cue across a gap, seeks backward and never reuses the previous song', () => {
  const lines=buildLyrics({wordforword:'[1000,400](1000,400,0)山\n[5000,200](5000,200,0)海',
    translation:'[00:01]mountain\n[00:05]sea'})
  assert.equal(heldCue(lines,999),undefined)
  assert.equal(lineAt(lines,2000),-1)
  assert.equal(heldCue(lines,2000).translation,'mountain')
  assert.equal(heldCue(lines,5000).text,'海')
  assert.equal(heldCue(lines,5800).text,'海')
  assert.equal(heldCue(lines,1400).text,'山')
  assert.equal(heldCue([],5800),undefined)
  assert.equal(heldCue([{...lines[0],text:'  '}],5800),undefined)
})

test('shared LRC cues honor global offsets, fractional seconds and backwards seeking', () => {
  const lines = parseCues('[00:08.12]B\n[00:01.5][00:10.345]A\n[offset:-80]')
  assert.deepEqual(lines.map(line => line.start), [1420, 8040, 10265])
  assert.deepEqual([900, 15000, 8040, 2400].map(t => lineAt(lines, t)), [-1, 2, 1, 0])
})

test('YRC words are absolute and an instrumental gap clears the active line', () => {
  const lines = buildLyrics({ wordforword: '[3500,820](3500,370,0)星(3870,450,0)河\n[5100,1000](5100,880,0)光' })
  assert.equal(lines[0].text, '星河')
  assert.deepEqual(lines[0].words.map(w => w.start), [3500, 3870])
  assert.equal(lineAt(lines, 4320), -1)
  assert.equal(lineAt(lines, 5190), 1)
})

test('OMSP relative timestamps shift independently on repeated lines', () => {
  const lines = buildLyrics({ wordforword: '[00:02.0][00:09.5](0)山(710)间(920)' })
  assert.deepEqual(lines.map(l => l.words[1].start), [2710, 10210])
  assert.equal(lines[0].end, 2920)
  assert.equal(lineAt(lines, 3000), -1)
})

test('enhanced LRC retains spaces and normal lyrics retain literal numbers in parentheses', () => {
  const lines = parseCues('[00:02.10]<00:02.10>one <00:02.55>two\n[00:05](123) text')
  assert.equal(lines[0].text, 'one two')
  assert.equal(lines[0].words[0].end, 2550)
  assert.equal(lines[1].text, '(123) text')
  assert.equal(lines[1].words.length, 0)
})

test('per-line fallback keeps plain lines when word timing is out of order or credits are malformed', () => {
  const normal = '[00:01]甲\n[00:04]乙\n[00:08]丙\n{bad}\n{"t":10000,"c":[{"tx":"制作人"}]}'
  const lines = buildLyrics({ normal, wordforword: '[00:01](0)甲\n[00:08](300)丙(10)误' })
  assert.deepEqual(lines.map(l => l.text), ['甲', '乙', '丙'])
  assert.deepEqual(lines.map(l => l.words.length), [1, 0, 0])
})

test('translations and pronunciation align near the matching line without crossing gaps', () => {
  const lines = buildLyrics({ normal: '[00:01]秋\n[00:05]月', translation: '[00:01.1]Autumn\n[00:04]bad',
    transliteration: '[00:05]yuè' })
  assert.equal(lines[0].translation, 'Autumn')
  assert.equal(lines[1].translation, '')
  assert.equal(lines[1].phonetic, 'yuè')
})

test('plain empty timestamps clear highlighting, markup remains plain text', () => {
  const lines = parseCues('[00:03]<tag>\n[00:04]\n[00:08]next')
  assert.equal(lines[0].text, '<tag>')
  assert.equal(lineAt(lines, 5000), -1)
})


test('system lyrics use chronological LRC timestamps and do not include word timing syntax', () => {
  const lines = buildLyrics({ wordforword: '[64230,900](64230,300,0)月(64530,600,0)明' })
  assert.equal(standardLyrics(lines), '[01:04.230]月明')
})

test('offset and masked editions share a translated cue, while YRC keeps its own word timing', () => {
  const lines = buildLyrics({normal:'[00:01]Find this word now\n[00:04]Next!\n[00:07]Last',
    wordforword:'[1720,900](1720,300,0)Find this (2020,600,0)**** now\n[4600,500](4600,500,0)Next\n[7550,500](7550,500,0)Last',
    translation:'[00:01]找到\n[00:04]下一句', transliteration:'[00:04]reading',
    wordTranslation:'[00:04.6]逐字优先\n[00:07.55]最后',wordTransliteration:'[00:01.72]first'})
  assert.deepEqual(lines.map(l => l.start), [1720,4600,7550])
  assert.deepEqual(lines.map(l => l.translation), ['找到','逐字优先','最后'])
  assert.deepEqual(lines.map(l => l.phonetic), ['first','reading',''])
  assert.equal(lines[0].words[1].start,2020)
})

test('short repeated phrases retain independent translations and missing rows stay empty', () => {
  const lines = buildLyrics({normal:'[00:01]Go\n[00:02]Go\n[00:03]Go',
    wordforword:'[1200,200](1200,200,0)Go\n[2200,200](2200,200,0)Go\n[3200,200](3200,200,0)Go',
    translation:'[00:01]first\n[00:01.22]stray\n[00:03]third',wordTranslation:''})
  assert.deepEqual(lines.map(l => l.translation),['first','','third'])
})

test('timestamped credits do not take the first translation or leak into system lyrics',()=>{
  const lines=buildLyrics({
    normal:'[00:00]作词: A/B\n[00:00]作曲：A/B\n[00:00]I can write seventeen songs in a day\n[00:02]Second',
    wordforword:'{"t":0,"c":[{"tx":"制作人：A"}]}\n[0,100](0,100,0)编曲：B\n[150,1200](150,1200,0)I can write seventeen songs in a day',
    translation:'[00:00]我可以一天之内写17首歌\n[00:02]第二句',
    transliteration:'[00:00]Lyrics by: A\n[00:00]reading'
  })
  assert.deepEqual(lines.map(l=>l.translation),['我可以一天之内写17首歌','第二句'])
  assert.equal(lines[0].phonetic,'reading')
  assert.equal(lines[0].start,150)
  assert.doesNotMatch(standardLyrics(lines),/作曲|作词|编曲|制作人/)
})

test('zero-time vocals and ordinary lyric phrases survive tagged provider metadata',()=>{
  const lines=buildLyrics({normal:'[00:00]我为你作词\n[00:01]混音 : A\n[00:02]Music is mine\n[00:03]未经许可不得翻唱\n[00:04]℗ 2025 Records'})
  assert.deepEqual(lines.map(l=>l.text),['我为你作词','Music is mine'])
  assert.equal(lines[0].end,2000)
})

test('colon fractions and repeated timed provider tags keep the original singing time',()=>{
  const lines=buildLyrics({normal:'[00:00:00][by:editor]\n[00:00:00][ar:artist]\n[00:00:15]Hello\n[00:02:450]World'})
  assert.deepEqual(lines.map(row=>row.start),[150,2450])
})

test('a zero-stamped translation can follow a short opening credit block but not a long instrumental introduction',()=>{
  const translation='[00:00]译文'
  assert.equal(buildLyrics({normal:'[00:00]作词：A\n[00:01.10]First',translation})[0].translation,'译文')
  assert.equal(buildLyrics({normal:'[00:00]作曲：B\n[00:10]First',translation})[0].translation,'')
  assert.equal(buildLyrics({normal:'[00:01]First',translation:'[00:00]old\n[00:01]exact'})[0].translation,'exact')
})
