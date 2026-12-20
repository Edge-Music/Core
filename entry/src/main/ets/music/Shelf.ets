import { util } from '@kit.ArkTS'
import { bindKey } from './AccountDigest'
import { DeviceSession } from '../account/DeviceSession'
import { readFile, replaceFile } from '../playback/QueueStore'
import { Entry, identity, Library, Provider, serves } from './Catalog'

export interface Collection {
  id: string
  name: string
  tracks: Entry[]
}

interface Archive {
  version: number
  lists: Collection[]
}

interface PendingHeart {
  key: string
  wanted: boolean
}

interface Binding {
  scope: string
  account: string
}

export function copySong(song: Entry, owner: string): Entry {
  if (song.kind !== 'songs' || !['netease', 'omsp', 'local'].includes(song.provider) ||
    !owner || typeof owner !== 'string' || !song.id || typeof song.id !== 'string' ||
    typeof song.title !== 'string' || typeof song.subtitle !== 'string' ||
    !Number.isFinite(song.duration) || typeof song.playable !== 'boolean') { throw new Error() }
  return { kind: 'songs', id: song.id, title: song.title, subtitle: song.subtitle, provider: song.provider,
    offlineId: song.offlineId && /^[0-9a-f-]{36}$/i.test(song.offlineId) ? song.offlineId : undefined,
    artistId: typeof song.artistId === 'string' && /^[\w.-]{1,128}$/.test(song.artistId) ? song.artistId : undefined,
    albumId: typeof song.albumId === 'string' && /^[\w.-]{1,128}$/.test(song.albumId) ? song.albumId : undefined,
    albumName: typeof song.albumName === 'string' ? song.albumName : undefined,
    artistNames: song.artistNames?.filter(name => typeof name === 'string'),
    owner, playable: song.playable, duration: song.duration, cover: '' }
}

export function readLists(text: string): Collection[] {
  if (!text) { return [{ id: 'hearts', name: '', tracks: [] }] }
  const data = JSON.parse(text) as Archive
  if (data.version !== 1 || !Array.isArray(data.lists) || data.lists[0]?.id !== 'hearts') { throw new Error() }
  const ids = new Set<string>()
  return data.lists.map((list: Collection): Collection => {
    if (typeof list.id !== 'string' || !list.id || ids.has(list.id) || typeof list.name !== 'string' ||
      !Array.isArray(list.tracks)) { throw new Error() }
    ids.add(list.id)
    return { id: list.id, name: list.name, tracks: list.tracks.map(song => copySong(song, song.owner)) }
  })
}

@ObservedV2
export class Shelf {
  @Trace lists: Collection[] = []
  @Trace selected: string = ''
  @Trace action?: Entry
  @Trace status: string = ''
  @Trace busy: boolean = false
  @Trace ready: boolean = false
  @Trace cloud?: boolean
  @Trace private pendingHeart?: PendingHeart
  @Trace checking: boolean = false
  private bindings = new Map<string, Binding>()
  private revision = 0
  private path = ''
  private saved: Collection[] = []
  private writing: Promise<void> = Promise.resolve()

  async start(directory: string): Promise<void> {
    this.path = directory + '/collections-v1.json'
    await this.refresh()
  }

  async refresh(): Promise<void> {
    const ticket = ++this.revision
    this.pendingHeart = undefined
    this.ready = false
    this.action = undefined
    this.busy = false
    this.selected = ''
    this.status = ''
    this.lists = []
    this.bindings.clear()
    await this.writing
    try {
      const data = readLists(await readFile(this.path))
      const bindings = new Map<string, Binding>()
      bindings.set('local', { scope: 'device', account: 'device' })
      for (const source of this.sources.slice()) {
        const slot = source.slot ?? source.provider
        const session = await new DeviceSession(slot).read().catch(() => undefined)
        if (ticket !== this.revision) { return }
        source.scope = session ? session.scope ?? session.user.id : ''
        if (session) {
          bindings.set(slot, { scope: source.scope, account: bindKey(source.provider, session.endpoint, session.user.id) })
        }
      }
      if (ticket !== this.revision) { return }
      this.bindings = bindings
      this.publish(data)
      this.ready = true
    } catch {
      if (ticket === this.revision) { this.status = 'read' }
    }
  }

  private readonly sources: Library[]
  constructor(sources: Library[]) { this.sources = sources }

  onPublished?: () => void

  heartPending(song: Entry): boolean {
    return this.pendingHeart?.key === identity(song)
  }

  displayHeart(song: Entry): boolean {
    const pending = this.pendingHeart
    return pending && pending.key === identity(song) ? pending.wanted : this.contains('hearts', song)
  }

  async cardFavorite(song: Entry, wanted: boolean, current: () => boolean): Promise<boolean> {
    const service = this.sources.find(item => serves(item, song))
    if (!service || this.action || this.busy || !this.storedSong(song) || !current()) { return false }
    this.busy = true
    const ticket = ++this.revision
    this.pendingHeart = { key: identity(song), wanted }
    try {
      const liked = await service.liked(song)
      if (ticket !== this.revision || !current()) { return false }
      if (liked !== wanted) { await service.favorite(song, wanted) }
      if (ticket !== this.revision) { return false }
      return await this.commit(this.updated('hearts', song, wanted))
    } catch { return false } finally {
      if (ticket === this.revision) {
        this.pendingHeart = undefined
        this.busy = false
      }
    }
  }

  private binding(song: Entry): Binding | undefined {
    const main = this.bindings.get(song.provider)
    if (song.provider !== 'omsp' || main?.scope === song.owner || main?.account === song.owner) { return main }
    for (const source of this.sources) {
      if (source.provider !== 'omsp' || !source.slot) { continue }
      const binding = this.bindings.get(source.slot)
      if (binding?.scope === song.owner || binding?.account === song.owner) { return binding }
    }
    return undefined
  }

  private publish(data: Collection[]): void {
    this.saved = data
    this.lists = data.map((list: Collection): Collection => {
      const tracks: Entry[] = []
      for (const song of list.tracks) {
        const binding = this.binding(song)
        if (binding && binding.account === song.owner) { tracks.push(copySong(song, binding.scope)) }
      }
      return { id: list.id, name: list.name, tracks }
    })
    this.onPublished?.()
  }

  storedSong(song: Entry): Entry | undefined {
    const binding = this.binding(song)
    return this.ready && binding && binding.scope === song.owner ? copySong(song, binding.account) : undefined
  }

  currentSong(song: Entry): Entry | undefined {
    const binding = this.binding(song)
    return this.ready && binding && binding.account === song.owner ? copySong(song, binding.scope) : undefined
  }

  private async commit(data: Collection[]): Promise<boolean> {
    const ticket = this.revision
    this.busy = true
    this.status = ''
    const archive: Archive = { version: 1, lists: data }
    const job = replaceFile(this.path, JSON.stringify(archive))
    this.writing = job.catch(() => {})
    try {
      await job
      if (ticket !== this.revision) { return false }
      this.publish(data)
      return true
    } catch {
      if (ticket === this.revision) { this.status = 'write' }
      return false
    } finally {
      if (ticket === this.revision) { this.busy = false }
    }
  }

  netScope(): string {
    return this.ready ? this.bindings.get('netease')?.scope ?? '' : ''
  }

  async syncHearts(fetch: (scope: string) => Promise<Entry[]>): Promise<number> {
    const scope = this.netScope()
    if (!scope || this.busy || this.action) { throw new Error() }
    const ticket = ++this.revision
    this.busy = true
    try {
      const rows = await fetch(scope)
      const binding = this.bindings.get('netease')
      if (ticket !== this.revision || !binding || binding.scope !== scope) { throw new Error() }
      const retained = this.saved[0].tracks.filter(item => item.provider !== 'netease' || item.owner !== binding.account)
      const incoming = rows.map((item: Entry): Entry => {
        if (item.provider !== 'netease' || item.owner !== scope) { throw new Error() }
        const stored = copySong(item, binding.account)
        stored.offlineId = undefined
        return stored
      })
      const next = this.saved.slice()
      next[0] = { id: 'hearts', name: '', tracks: incoming.concat(retained) }
      if (!await this.commit(next)) { throw new Error() }
      return incoming.length
    } finally { if (ticket === this.revision) { this.busy = false } }
  }

  async mergeIncoming(merge: (lists: Collection[]) => Collection[]): Promise<boolean> {
    if (!this.ready || this.busy || this.action) { return false }
    return this.commit(merge(this.saved))
  }

  async nameList(id: string, input: string): Promise<boolean> {
    if (this.busy || !this.ready || id === 'hearts') { return false }
    const name = input.trim()
    if (!name || name.length > 60 || this.saved.some(list => list.id !== id && list.name === name)) {
      this.status = 'name'
      return false
    }
    const next = this.saved.slice()
    if (!id) {
      next.push({ id: util.generateRandomUUID(), name, tracks: [] })
    } else {
      const index = next.findIndex(list => list.id === id)
      if (index < 0) { return false }
      next[index] = { id, name, tracks: next[index].tracks }
    }
    return this.commit(next)
  }

  async deleteList(id: string): Promise<void> {
    if (this.busy || !this.ready || id === 'hearts' || !id) { return }
    if (await this.commit(this.saved.filter(list => list.id !== id))) { this.selected = '' }
  }

  contains(id: string, song: Entry): boolean {
    return this.lists.find(list => list.id === id)?.tracks.some(row => identity(row) === identity(song)) ?? false
  }

  private updated(id: string, song: Entry, add: boolean): Collection[] {
    const binding = this.binding(song)
    if (!binding || binding.scope !== song.owner) { throw new Error() }
    const item = copySong(song, binding.account)
    const next = this.saved.slice()
    const index = next.findIndex(list => list.id === id)
    if (index < 0) { throw new Error() }
    const list = next[index]
    const tracks = list.tracks.filter(row => identity(row) !== identity(item))
    if (add) { tracks.unshift(item) }
    next[index] = { id, name: list.name, tracks }
    return next
  }

  async membership(id: string, song: Entry, add: boolean): Promise<void> {
    if (!this.ready || this.busy || id === 'hearts' || this.action !== song) { return }
    try {
      if (await this.commit(this.updated(id, song, add))) { this.action = undefined }
    } catch { this.status = 'write' }
  }

  async inspect(song: Entry): Promise<void> {
    if (this.busy || !this.ready) { return }
    const ticket = ++this.revision
    this.action = song
    this.cloud = undefined
    if (song.provider === 'local') {
      this.status = ''
      this.checking = false
      return
    }
    this.checking = true
    this.status = ''
    const service = this.sources.find(source => serves(source, song))
    if (!service) { this.checking = false; this.status = 'unknown'; return }
    try {
      const liked = await service.liked(song)
      if (ticket !== this.revision || this.action !== song) { return }
      this.cloud = liked
      if (!this.busy && this.contains('hearts', song) !== liked) {
        await this.commit(this.updated('hearts', song, liked))
      }
    } catch {
      if (ticket === this.revision && this.action === song && !this.busy) { this.status = 'unknown' }
    } finally {
      if (ticket === this.revision) { this.checking = false }
    }
  }

  async favorite(wanted: boolean): Promise<void> {
    const song = this.action
    if (!song || !this.ready || this.busy) { return }
    const service = this.sources.find(source => serves(source, song))
    if (!service) { return }
    const ticket = ++this.revision
    this.checking = false
    this.busy = true
    try {
      const next = this.updated('hearts', song, wanted)
      await service.favorite(song, wanted)
      if (ticket !== this.revision) { return }
      this.cloud = wanted
      if (!await this.commit(next) && ticket === this.revision) { this.status = 'cache' }
    } catch {
      if (ticket === this.revision) { this.status = 'cloud' }
    } finally {
      if (ticket === this.revision) { this.busy = false }
    }
  }
}
