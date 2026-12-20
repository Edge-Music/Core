import { readFile, replaceFile } from '../playback/QueueStore'
import { Entry, identity } from './Catalog'
import { copySong, Shelf } from './Shelf'

export interface Listen {
  legacy?: number
  song: Entry
  last: number
  millis: number
  slots: number[]
  plays: number
}

interface Ledger {
  version: number
  records: Listen[]
}

export interface ArtistTotal {
  name: string
  plays: number
}

export class Totals {
  imported: number = 0
  plays: number = 0
  millis: number = 0
  slots: number[] = [0, 0, 0, 0]
  artists: ArtistTotal[] = []

  constructor(rows: Listen[]) {
    const counts = new Map<string, number>()
    for (const row of rows) {
      this.imported += row.legacy ?? 0
      this.plays += row.plays
      this.millis += row.millis
      for (let i = 0; i < 4; i++) { this.slots[i] += row.slots[i] }
      if (!row.plays) { continue }
      const unique = new Set(row.song.artistNames ?? [])
      unique.forEach(name => { counts.set(name, (counts.get(name) ?? 0) + row.plays) })
    }
    counts.forEach((plays: number, name: string) => { this.artists.push({ name, plays }) })
    this.artists.sort((a, b) => b.plays - a.plays)
  }
}

export function parseLedger(text: string): Listen[] {
  if (!text) { return [] }
  const data = JSON.parse(text) as Ledger
  if (data.version !== 1 || !Array.isArray(data.records)) { throw new Error() }
  const seen = new Set<string>()
  return data.records.map((row: Listen): Listen => {
    const legacy = row.legacy ?? 0
    if (!Number.isSafeInteger(legacy) || legacy < 0 || !Number.isSafeInteger(row.plays) ||
      !Number.isSafeInteger(row.last) || row.last < 0 || !Number.isSafeInteger(row.millis) || row.millis < 0 ||
      (!row.millis && !legacy && row.plays !== 0) ||
      !Array.isArray(row.slots) || row.slots.length !== 4 ||
      !row.slots.every(n => Number.isSafeInteger(n) && n >= 0) ||
      row.plays !== legacy + row.slots.reduce((a, b) => a + b, 0)) { throw new Error() }
    const song = copySong(row.song, row.song.owner)
    const key = identity(song)
    if (seen.has(key)) { throw new Error() }
    seen.add(key)
    return { song, plays: row.plays, millis: row.millis, last: row.last, slots: row.slots, legacy }
  })
}

@ObservedV2
export class Listening {
  @Trace private records: Listen[] = []
  @Trace issue: string = ''
  @Trace ready: boolean = false
  private readonly shelf: Shelf
  private path: string = ''
  private ticket = -1
  private suppressed = -1
  private active?: Entry
  @Trace clearing: boolean = false
  @Trace removing?: Entry
  private elapsed = 0
  private recorded = false
  private counted = false
  private countedKey = ''
  private started = 0
  private dirty = false
  private serial: Promise<void> = Promise.resolve()

  constructor(shelf: Shelf) { this.shelf = shelf }

  async start(directory: string): Promise<void> {
    this.path = directory + '/listening-v1.json'
    try {
      this.records = parseLedger(await readFile(this.path))
      this.ready = true
    } catch { this.issue = 'read' }
  }

  @Computed
  get recent(): Listen[] {
    const rows: Listen[] = []
    if (!this.shelf.ready) { return rows }
    for (const row of this.records) {
      const song = this.shelf.currentSong(row.song)
      if (song) { rows.push({ song, last: row.last, plays: row.plays, millis: row.millis, slots: row.slots, legacy: row.legacy }) }
    }
    return rows
  }

  @Computed
  get totals(): Totals { return new Totals(this.recent) }

  @Computed
  get tracks(): Entry[] { return this.recent.map(row => row.song) }

  cancelRemoval(): void {
    this.clearing = false
    this.removing = undefined
  }

  erase(): Promise<void> {
    const target = this.removing
    if (!this.ready || !this.shelf.ready || (!this.clearing && !target)) { return this.serial }
    this.drain()
    const key = target ? identity(target) : ''
    const next = this.records.filter(row => {
      const current = this.shelf.currentSong(row.song)
      return !current || (!!key && identity(current) !== key)
    })
    if (this.active && (!key || identity(this.active) === key)) {
      this.suppressed = this.ticket
      this.counted = false
      this.elapsed = 0
    }
    this.cancelRemoval()
    this.records = next
    this.dirty = true
    return this.save()
  }

  // Only renderer progress enters here. A new playback ticket includes a natural single-song repeat.
  advance(track: Entry, delta: number, ticket: number, duration: number, now: number = Date.now()): void {
    if (!this.ready || delta <= 0 || !Number.isFinite(delta) || ticket === this.suppressed) { return }
    if (ticket !== this.ticket) {
      this.drain()
      this.elapsed = 0
      this.started = now
      this.ticket = ticket
      this.recorded = false
      this.active = track
      this.counted = false
    }
    this.elapsed += Math.round(delta)
    const threshold = duration > 0 ? Math.min(5000, duration / 2) : 5000
    const qualified = this.elapsed >= threshold
    if (this.recorded && (this.counted ? this.elapsed < 15000 : !qualified)) { return }
    const song = this.shelf.storedSong(track)
    if (!song) { return }
    const key = identity(song)
    const index = this.records.findIndex(row => identity(row.song) === key)
    const old = this.records[index]
    const slots = old ? old.slots.slice() : [0, 0, 0, 0]
    if (!this.counted && qualified) { slots[Math.floor(new Date(this.started).getHours() / 6)]++ }
    const row: Listen = { song, last: now, millis: (old?.millis ?? 0) + (qualified ? this.elapsed : 0), slots, legacy: old?.legacy,
      plays: (old?.plays ?? 0) + (!this.counted && qualified ? 1 : 0) }
    const next = this.records.slice()
    if (index >= 0) { next.splice(index, 1) }
    next.unshift(row)
    let retained = 0
    this.records = next.filter(item => item.song.owner !== song.owner || ++retained <= 1000)
    this.recorded = true
    if (qualified) { this.elapsed = 0; this.counted = true }
    this.countedKey = key
    this.dirty = true
    this.save()
  }

  private drain(): void {
    if (!this.counted || !this.elapsed || !this.records.length) { return }
    const index = this.records.findIndex(item => identity(item.song) === this.countedKey)
    if (index < 0) { this.elapsed = 0; return }
    const head = this.records[index]
    const updated: Listen = { song: head.song, last: head.last, plays: head.plays, slots: head.slots,
      millis: head.millis + this.elapsed, legacy: head.legacy }
    const next = this.records.slice()
    next[index] = updated
    this.records = next
    this.elapsed = 0
    this.dirty = true
  }

  flush(): Promise<void> {
    this.drain()
    return this.save()
  }

  async importHistory(rows: Listen[], restoring: boolean = false): Promise<number> {
    if (!this.ready || !this.shelf.ready) { throw new Error() }
    this.drain()
    const byKey = new Map<string, Listen>()
    const counts = new Map<string, number>()
    for (const row of this.records) {
      byKey.set(identity(row.song), row)
      counts.set(row.song.owner, (counts.get(row.song.owner) ?? 0) + 1)
    }
    let skipped = 0
    for (const item of rows.slice().sort((a, b) => b.last - a.last)) {
      const song = this.shelf.storedSong(item.song)
      if (!song) { throw new Error() }
      const key = identity(song)
      const prior = byKey.get(key)
      const count = counts.get(song.owner) ?? 0
      if (!prior && count >= 1000) { skipped++; continue }
      if (restoring) {
        // A backup and the current ledger can overlap. Keep the larger cumulative record intact.
        const chosen = prior && (prior.plays > item.plays || (prior.plays === item.plays &&
          prior.millis >= item.millis)) ? prior : item
        if (!prior) { counts.set(song.owner, count + 1) }
        byKey.set(key, { song: prior?.song ?? song, plays: chosen.plays, legacy: chosen.legacy,
          last: Math.max(prior?.last ?? 0, item.last), slots: chosen.slots.slice(), millis: chosen.millis })
        continue
      }
      const legacy = Math.max(item.plays, prior?.legacy ?? 0)
      const plays = (prior?.plays ?? 0) - (prior?.legacy ?? 0) + legacy
      if (!Number.isSafeInteger(plays) || plays <= 0) { skipped++; continue }
      if (!prior) { counts.set(song.owner, count + 1) }
      byKey.set(key, { song: prior?.song ?? song, plays, legacy, last: Math.max(prior?.last ?? 0, item.last),
        millis: prior?.millis ?? 0, slots: prior?.slots ?? [0, 0, 0, 0] })
    }
    this.records = Array.from(byKey.values()).sort((a, b) => b.last - a.last)
    this.dirty = true
    await this.save()
    if (this.issue) { throw new Error() }
    return skipped
  }

  private save(): Promise<void> {
    if (!this.ready || !this.dirty) { return this.serial }
    this.dirty = false
    const data: Ledger = { version: 1, records: this.records }
    this.serial = this.serial.then(async () => {
      try {
        await replaceFile(this.path, JSON.stringify(data))
        this.issue = ''
      } catch {
        this.dirty = true
        this.issue = 'write'
      }
    })
    return this.serial
  }
}
