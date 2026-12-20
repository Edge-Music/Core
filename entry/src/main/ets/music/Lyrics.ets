export interface LyricText {
  normal?: string
  wordforword?: string
  wordTranslation?: string
  wordTransliteration?: string
  translation?: string
  transliteration?: string
}

export interface WordCue {
  start: number
  end: number
  text: string
}

export interface LineCue {
  start: number
  end: number
  text: string
  words: WordCue[]
  translation: string
  phonetic: string
}

// Filter timed credits before computing cue boundaries or matching auxiliary tracks.
function isCredit(text: string): boolean {
  const label = text.replace(/[\u200B-\u200F\uFEFF]/g, '').trim()
  if (/^\[(?:ar|ti|al|by|offset|kana|tool|length|re|ve|id|hash|sign|qq|language|artist|album|author):/i.test(label)) { return true }
  if (/^(?:作[词詞曲]|[词詞曲]|[编編]曲|[词詞]曲|填[词詞]|[译譯][词詞]|[译譯]者|作[词詞]人|作曲人|制作人?|製作人?|制作统筹|混音(?:师)?|母带(?:工程师)?|录音(?:师|室)?|和声(?:编写)?|演唱|原唱|歌手|专辑|歌曲|发行|出品(?:人|方)?|监制|音乐总监|版权(?:所有)?|企划|策划|吉他|贝斯|鼓|键盘|弦乐|歌词(?:制作|提供|编辑|翻译)?|翻译|音译|人声|配唱制作人|OP|SP|ISRC)\s*[:：]/i.test(label)) { return true }
  if (/^(?:lyrics?(?:\s+by)?|written by|composed by|composer|lyricist|arranged by|produced by|producer|music by|mixed by|mastered by|recorded by|vocals?|copyright|artist|album|title|translation|translated by|作詞|編曲|唄)\s*[:：]/i.test(label)) { return true }
  return /^(?:未经(?:著作权人|版权方|许可方)?(?:授权|许可)|本歌曲来自|(?:本歌词由|歌词提供[：:]?)\s*(?:QQ音乐|酷狗音乐|酷我音乐|网易云音乐)|(?:QQ音乐|酷狗音乐|酷我音乐|网易云音乐)\s*(?:独家|提供|出品)|[©℗]\s*\d{4})/i.test(label)
}

function millis(stamp: string): number {
  const parts = stamp.replace(/^(\d+:\d{1,2}):(\d+)$/, '$1.$2').split(':')
  return Number(parts[0]) * 60000 + Math.round(Number(parts[1]) * 1000)
}

function cue(start: number, end: number, text: string): LineCue {
  return { start: Math.max(0, start), end, text, words: [], translation: '', phonetic: '' }
}

function timed(start: number, end: number, body: string, offset: number, relative: boolean): LineCue {
  const absolute = body.startsWith('<')
  const pattern = absolute ? /<(\d+:\d{1,2}(?:\.\d+)?)>/g :
    relative ? /\((\d+)\)/g : /\((\d+),(\d+),\d+\)/g
  const line = cue(start, end, body)
  const first = pattern.exec(body)
  if (!first || first.index !== 0) { return line }
  pattern.lastIndex = 0
  let mark = pattern.exec(body)
  let previous = start
  let valid = true
  let text = ''
  while (mark) {
    const at = absolute ? millis(mark[1]) + offset : Number(mark[1]) + (relative ? start : offset)
    const until = mark[2] === undefined ? -1 : at + Number(mark[2])
    const from = pattern.lastIndex
    const next = pattern.exec(body)
    const part = body.slice(from, next ? next.index : body.length)
    if (!Number.isSafeInteger(at) || at < previous || (end >= 0 && at > end)) { valid = false }
    const last = line.words[line.words.length - 1]
    if (last && last.end < 0) { last.end = at }
    if (part) {
      line.words.push({ start: at, end: until, text: part })
      text += part
    } else if (!next && valid) {
      line.end = at
    }
    previous = at
    mark = next
  }
  line.text = text.trim()
  if (!valid) { line.words = [] }
  return line
}

export function parseCues(input?: string, relative: boolean = false): LineCue[] {
  if (typeof input !== 'string' || !input) { return [] }
  const offset = Number(input.match(/\[offset:\s*([+-]?\d+)\]/i)?.[1] ?? 0)
  const rows: LineCue[] = []
  for (const source of input.split(/\r?\n/)) {
    const raw = source.trim()
    if (raw.startsWith('{')) { continue }
    const yrc = raw.match(/^\[(\d+),(\d+)\]/)
    if (yrc) {
      const start = Number(yrc[1]) + offset
      rows.push(timed(start, start + Number(yrc[2]), raw.slice(yrc[0].length), offset, false))
      continue
    }
    const head = raw.match(/^(?:\[\d+:\d{1,2}(?:[.:]\d+)?\])+/)
    if (!head) { continue }
    const body = raw.slice(head[0].length).trim()
    for (const tag of head[0].split('][')) {
      const start = millis(tag.replace(/[\[\]]/g, '')) + offset
      if (!Number.isSafeInteger(start)) { continue }
      rows.push(relative || body.startsWith('<') ? timed(start, -1, body, offset, relative) : cue(start, -1, body))
    }
  }
  const clean = rows.filter(line => !isCredit(line.text)).sort((a, b) => a.start - b.start)
  for (let i = 0; i + 1 < clean.length; i++) {
    const line = clean[i]
    const next = clean[i + 1].start
    if (line.end < 0 || line.end > next) { line.end = next }
  }
  return clean.filter(line => line.text.length > 0)
}

// Match editions before attaching translations. A masked word may differ between LRC and YRC.
function samePhrase(a: string, b: string): boolean {
  const left = a.toLowerCase().replace(/['’.,!?，。！？\s]/g, '')
  const right = b.toLowerCase().replace(/['’.,!?，。！？\s]/g, '')
  if (left === right) { return true }
  const masked = left.includes('**') ? left : right
  const plain = masked === left ? right : left
  const parts = masked.split(/\*{2,}/)
  return parts.length === 2 && parts[0].length + parts[1].length >= 4 &&
    plain.length > parts[0].length + parts[1].length && plain.startsWith(parts[0]) && plain.endsWith(parts[1])
}

function mergeLines(normal: LineCue[], real: LineCue[]): LineCue[] {
  const lines = real.slice()
  let first = 0
  for (const row of normal) {
    while (first < real.length && real[first].start < row.start - 1800) { first++ }
    let best = -1
    for (let i = first; i < real.length && real[i].start <= row.start + 1800; i++) {
      if (best >= 0 && Math.abs(real[i].start - row.start) >= Math.abs(real[best].start - row.start)) { continue }
      if (samePhrase(row.text, real[i].text)) { best = i }
    }
    if (best < 0) {
      const index = previousStart(real, row.start)
      if (index >= 0) {
        const line = real[index]
        const last = line.words[line.words.length - 1]
        if (line.start === row.start || row.start < Math.max(last.start, last.end)) { best = index }
      }
    }
    if (best < 0) {
      lines.push(row)
    } else {
      const target = real[best]
      if (!target.translation) { target.translation = row.translation }
      if (!target.phonetic) { target.phonetic = row.phonetic }
      first = Math.max(first, best + 1)
    }
  }
  return lines.sort((a, b) => a.start - b.start)
}

function align(lines: LineCue[], extra: LineCue[], phonetic: boolean): LineCue[] {
  const unmatched: LineCue[] = []
  let i = 0
  let distance = Infinity
  for (const row of extra) {
    while (i + 1 < lines.length && Math.abs(lines[i + 1].start - row.start) <
      Math.abs(lines[i].start - row.start)) {
      i++
      distance = Infinity
    }
    if (!lines.length || Math.abs(lines[i].start - row.start) > 400) {
      unmatched.push(row)
      continue
    }
    const delta = Math.abs(lines[i].start - row.start)
    if (delta >= distance) { continue }
    if (distance === Infinity && (phonetic ? lines[i].phonetic : lines[i].translation)) { continue }
    distance = delta
    if (phonetic) { lines[i].phonetic = row.text } else { lines[i].translation = row.text }
  }
  return unmatched
}

export function buildLyrics(input: LyricText): LineCue[] {
  const normal = parseCues(input.normal)
  const enhanced = parseCues(input.wordforword, true)
  const real = enhanced.filter(line => line.words.length > 0)
  const translated = align(normal, parseCues(input.translation), false)
  const phonetic = align(normal, parseCues(input.transliteration), true)
  const timed = real.length ? real : (normal.length ? normal : enhanced)
  align(timed, parseCues(input.wordTranslation), false)
  align(timed, parseCues(input.wordTransliteration), true)
  const lines = real.length ? mergeLines(normal.length ? normal : enhanced.filter(line => !line.words.length), real) : timed
  for (let i = 0; i + 1 < lines.length; i++) {
    if (lines[i].end < 0 || lines[i].end > lines[i + 1].start) { lines[i].end = lines[i + 1].start }
  }
  align(lines, translated, false)
  align(lines, phonetic, true)
  // Some providers stamp the first translation at zero underneath discarded credits.
  // Only recover this orphan when the first vocal starts soon and has no better match.
  if (lines.length && lines[0].start > 400 && lines[0].start <= 1800) {
    if (!lines[0].translation && translated[0]?.start === 0) { lines[0].translation = translated[0].text }
    if (!lines[0].phonetic && phonetic[0]?.start === 0) { lines[0].phonetic = phonetic[0].text }
  }
  return lines
}

function previousStart(lines: LineCue[], position: number): number {
  let low = 0
  let high = lines.length
  while (low < high) {
    const mid = Math.floor((low + high) / 2)
    if (lines[mid].start <= position) { low = mid + 1 } else { high = mid }
  }
  return low - 1
}

// A display-only fallback. Word timing, seeking and system lyrics still use exact cue boundaries.
export function heldCue(lines: LineCue[], position: number): LineCue | undefined {
  for (let i = previousStart(lines, position); i >= 0; i--) {
    if (lines[i].text.trim()) { return lines[i] }
  }
  return undefined
}

export function lineAt(lines: LineCue[], position: number): number {
  const index = previousStart(lines, position)
  return index >= 0 && lines[index].end >= 0 && position >= lines[index].end ? -1 : index
}


export function standardLyrics(lines: LineCue[]): string {
  const output: string[] = []
  for (const line of lines) {
    const minutes = String(Math.floor(line.start / 60000)).padStart(2, '0')
    const seconds = String(Math.floor(line.start / 1000) % 60).padStart(2, '0')
    const fraction = String(line.start % 1000).padStart(3, '0')
    output.push('[' + minutes + ':' + seconds + '.' + fraction + ']' + line.text.replace(/[\r\n]+/g, ' '))
  }
  return output.join('\n')
}
