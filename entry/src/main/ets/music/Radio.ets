import { Entry, Library, identity, serves } from './Catalog'
import { Discovery, personalizedMix } from './Discovery'
import { Listen } from './Listening'
import { Playback, Transport } from '../playback/Transport'

@ObservedV2
export class Radio {
  @Trace failed: boolean = false
  @Trace busy: boolean = false
  private epoch = 0
  private lastRevision = -1
  private lastIndex = -1
  private cursor = 0

  cancel(): void {
    this.epoch++
    this.busy = false
    this.failed = false
    this.lastRevision = -1
  }

  check(player: Transport, value: Playback, sources: Library[], home: Discovery, saved: () => Entry[],
    history: () => Listen[]): void {
    if (player.queueRevision !== this.lastRevision && this.lastRevision >= 0) { this.cancel() }
    if (value.phase !== 'playing' || this.busy ||
      (this.lastRevision === player.queueRevision && this.lastIndex === value.index) ||
      player.radioRemaining() >= 5) { return }
    this.lastRevision = player.queueRevision
    this.lastIndex = value.index
    this.busy = true
    this.failed = false
    const epoch = ++this.epoch
    const revision = player.queueRevision
    const enabled = sources.filter(service => service.enabled !== false && !!service.scope)
    this.collect(enabled, home, player.entries(), player.radioMode, saved, history, epoch).then(items => {
      if (this.epoch !== epoch || player.queueRevision !== revision) { return }
      if (!items.length) { this.failed = true }
      else {
        // extendRadio publishes synchronously. Mark this song before the new queue is rendered.
        this.lastRevision = revision + 1
        if (!player.extendRadio(revision, items)) {
          this.lastRevision = revision
          this.lastIndex = -1
        }
      }
    }).catch(() => {
      if (this.epoch === epoch) { this.failed = true }
    }).finally(() => {
      if (this.epoch === epoch) { this.busy = false }
    })
  }

  private async collect(enabled: Library[], home: Discovery, existing: Entry[], mode: string,
    saved: () => Entry[], history: () => Listen[], epoch: number): Promise<Entry[]> {
    const seen = new Set(existing.map(item => identity(item)))
    const pool: Entry[] = []
    const add = (items: Entry[]): void => {
      for (const item of items) {
        if (item.playable && item.kind === 'songs' && !seen.has(identity(item)) &&
          enabled.some(service => serves(service, item))) {
          seen.add(identity(item))
          pool.push(item)
        }
      }
    }
    add(home.mix.items)
    if (pool.length < 20) {
      const batches = await Promise.all(enabled.map(async (source: Library): Promise<Entry[]> => {
        try { return await source.read({ feed: 'mix', keyword: '', kind: 'songs' }) ?? [] }
        catch { return [] }
      }))
      if (epoch !== this.epoch) { return [] }
      for (const batch of batches) { add(batch) }
    }
    const rank = (): Entry[] => {
      const ranked = personalizedMix([], pool, mode === 'daily' ? [] : saved(), mode,
        mode === 'daily' ? [] : history())
      const allowed = new Map<string, Entry>()
      for (const entry of pool) { allowed.set(identity(entry), entry) }
      const result: Entry[] = []
      for (const song of ranked) {
        const candidate = allowed.get(identity(song))
        if (candidate) { result.push(candidate) }
        if (result.length === 20) { break }
      }
      return result
    }
    const first = rank()
    if (first.length >= 5) { return first }
    // A provider can repeat its daily mix. Rotate through the user's recommended playlists.
    const lists = home.picks.items.filter(list => enabled.some(source => serves(source, list)))
    if (!lists.length) { return first }
    const parent = lists[this.cursor++ % lists.length]
    const service = enabled.find(source => serves(source, parent))
    if (!service) { return first }
    try {
      const rows = await service.read({ parent, kind: 'songs', keyword: '' })
      if (epoch !== this.epoch) { return [] }
      add(rows ?? [])
      return rank()
    } catch { return first }
  }
}
