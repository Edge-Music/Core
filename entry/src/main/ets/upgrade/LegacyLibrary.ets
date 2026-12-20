// Only identifiers and display metadata cross the 3.2 boundary. Never spread a legacy song:
// source.auth, media URLs and cookies can also occur inside the playback queue and history.
type Row = Record<string, Object>

export interface TrackRef {
  id: string
  sourceId: string
  title: string
  artists: string[]
  album: string
  duration: number
  playable: boolean
}

export interface LegacyAccount {
  id: string
  digest: string
}

export interface LegacyKeys {
  account: (endpoint: string, uid: string) => string
  playlist: (id: string) => string
}

export interface Collection {
  id: string
  name: string
  tracks: TrackRef[]
  alternate?: TrackRef[]
}

export interface HistoryEntry {
  track: TrackRef
  plays: number
  first: number
  last: number
}

export interface OldAudio {
  track: TrackRef
  path: string
  size: number
  added: number
}

export class LibrarySummary {
  downloadError: boolean = false
  downloads: number = 0
  detected: boolean = false
  sources: number = 0
  queued: number = 0
  collections: number = 0
  collected: number = 0
  history: number = 0
  invalid: number = 0
  conflicts: number = 0
  unresolved: number = 0
  orphans: number = 0
}

export interface LegacySpring {
  mass: number
  stiffness: number
  damping: number
}

export class LegacyLibrary {
  spring?: LegacySpring
  readonly summary = new LibrarySummary()
  readonly sourceIds: string[] = []
  readonly accounts: LegacyAccount[] = []
  readonly settings: Record<string, string> = {}
  readonly visibleIds: string[] = []
  readonly queue: TrackRef[] = []
  readonly collections: Collection[] = []
  readonly audio: OldAudio[] = []
  readonly history: HistoryEntry[] = []
  last?: TrackRef
  mode?: number
}

function identifier(value?: Object): string {
  if (typeof value === 'string') { return value.trim() }
  if (typeof value === 'number' && Number.isSafeInteger(value)) { return String(value) }
  return ''
}

function text(value?: Object): string {
  return typeof value === 'string' ? value : ''
}

function row(value?: Object): Row | undefined {
  if (!value || typeof value !== 'object' || Array.isArray(value)) { return undefined }
  return value as Row
}

function matching(a: TrackRef[], b: TrackRef[]): boolean {
  return a.length === b.length && a.every((song: TrackRef, index: number) =>
    song.id === b[index].id && song.sourceId === b[index].sourceId)
}

const SONGS_PREFIX = 'aggregation_playlist_songs_'

class Reader {
  private readonly library = new LegacyLibrary()
  private readonly stats = this.library.summary
  private readonly known = new Set<string>()
  private readonly lists = new Set<string>()
  private readonly values: Row

  private readonly keys?: LegacyKeys
  private readonly blocked = new Set<string>()
  private readonly registry = new Map<string, Row>()

  constructor(values: Row, keys?: LegacyKeys) {
    this.values = values
    this.keys = keys
  }

  private account(source?: Row): string {
    const endpoint = text(source?.['url']).trim()
    const uid = identifier(row(row(source?.['auth'])?.['user'])?.['id'])
    if (!this.keys || !uid || !/^https:\/\//i.test(endpoint)) { return '' }
    return this.keys.account(endpoint, uid)
  }

  private decode(key: string): Object | undefined {
    const raw = this.values[key]
    if (raw === undefined) { return undefined }
    this.stats.detected = true
    if (typeof raw === 'string') {
      try {
        const parsed = JSON.parse(raw) as Object
        if (parsed !== null) { return parsed }
        if (key === 'last_song') { return undefined }
      } catch {
        // Isolate a damaged entry without echoing its potentially sensitive contents.
      }
    }
    this.stats.invalid++
    return undefined
  }

  private array(value?: Object): Object[] {
    if (value === undefined) { return [] }
    if (Array.isArray(value)) { return value as Object[] }
    this.stats.invalid++
    return []
  }

  private sources(key: string, target: string[]): void {
    const ids = new Set<string>()
    for (const item of this.array(this.decode(key))) {
      const id = identifier(row(item)?.['id'])
      if (!id || ids.has(id)) {
        if (key === 'user_data_source' && id) { this.blocked.add(id) }
        this.stats.invalid++
        continue
      }
      ids.add(id)
      target.push(id)
      if (key === 'user_data_source') {
        this.registry.set(id, item as Row)
        const digest = this.account(row(item))
        if (digest) { this.library.accounts.push({ id, digest }) }
      }
    }
  }

  private track(value: Object): TrackRef | undefined {
    const item = row(value)
    const id = identifier(item?.['id'])
    if (!item || !id) {
      this.stats.invalid++
      return undefined
    }
    const direct = identifier(item['sourceID'])
    const nested = identifier(row(item['source'])?.['id'])
    if (direct && nested && direct !== nested) {
      this.stats.conflicts++
      return undefined
    }
    const sourceId = direct || nested
    const source = row(item['source'])
    const registered = this.registry.get(sourceId)
    const endpoint = text(source?.['url']).trim()
    const uid = identifier(row(row(source?.['auth'])?.['user'])?.['id'])
    if (this.keys && (this.blocked.has(sourceId) ||
      (endpoint && endpoint !== text(registered?.['url']).trim()) ||
      (uid && uid !== identifier(row(row(registered?.['auth'])?.['user'])?.['id'])))) {
      this.stats.conflicts++
      return undefined
    }
    const artists = this.array(item['artists']).map(artist => text(row(artist)?.['name']).trim()).filter(name => !!name)
    const duration = item['duration']
    return { id, sourceId, title: text(item['name']), artists, album: text(row(item['album'])?.['name']),
      duration: typeof duration === 'number' && Number.isFinite(duration) && duration > 0 ? duration : 0,
      playable: row(item['privilege'])?.['playable'] !== false }
  }

  private tracks(value?: Object): TrackRef[] {
    const result: TrackRef[] = []
    for (const item of this.array(value)) {
      const ref = this.track(item)
      if (ref) { result.push(ref) }
    }
    return result
  }

  private collection(value: Object): void {
    const item = row(value)
    const id = identifier(item?.['id'])
    if (!item || !id || this.lists.has(id)) {
      this.stats.invalid++
      return
    }
    this.lists.add(id)
    const inline = this.tracks(item['songs'])
    const separate = this.tracks(this.decode(SONGS_PREFIX + id))
    // An empty inline array is normal after the 3.2 conversion, even if the flag was not flushed.
    const selected = separate.length ? separate : inline
    const list: Collection = { id: this.keys ? this.keys.playlist(id) : id, name: text(item['name']), tracks: selected }
    if (inline.length && separate.length && !matching(inline, separate)) {
      list.alternate = inline
      this.stats.conflicts++
    }
    const size = item['size']
    if (typeof size === 'number' && size !== selected.length) { this.stats.invalid++ }
    this.library.collections.push(list)
    this.stats.collected += selected.length
    this.countUnresolved(selected)
  }

  private countUnresolved(tracks: TrackRef[]): void {
    for (const ref of tracks) {
      if (!this.known.has(ref.sourceId)) { this.stats.unresolved++ }
    }
  }

  private history(): void {
    const data = this.decode('play_records')
    if (data === undefined) { return }
    const records = row(data)
    if (!records) { this.stats.invalid++; return }
    for (const key of Object.keys(records)) {
      const record = row(records[key])
      const plays = record?.['playCount']
      const first = record?.['firstPlayTime']
      const last = record?.['lastPlayTime']
      if (!record || typeof plays !== 'number' || !Number.isSafeInteger(plays) || plays < 0 ||
        typeof first !== 'number' || typeof last !== 'number' || !Number.isSafeInteger(first) ||
        !Number.isSafeInteger(last) || first < 0 || last < first) {
        this.stats.invalid++
        continue
      }
      const track = this.track(record['song'])
      if (track) {
        this.library.history.push({ track, plays, first, last })
        this.countUnresolved([track])
      }
    }
  }

  private downloads(values: Row): void {
    for (const key of Object.keys(values)) {
      if (!key.startsWith('download_')) { continue }
      this.stats.detected = true
      this.stats.downloads++
      try {
        const data = JSON.parse(text(values[key])) as Row
        const track = this.track(data['song'])
        const path = text(data['path'])
        const size = data['size']
        const added = data['downloadTime']
        if (!track || 'download_' + track.id !== key || !path.startsWith('/') ||
          path.includes('/../') || !/\/Music\/[^/\\]+$/.test(path) ||
          typeof size !== 'number' || !Number.isSafeInteger(size) || size <= 0 ||
          typeof added !== 'number' || !Number.isSafeInteger(added) || added < 0) { throw new Error() }
        this.library.audio.push({ track, path, size, added })
      } catch { this.stats.invalid++ }
    }
  }

  read(downloads?: Row): LegacyLibrary {
    for (const key of ['playing_level', 'download_level', 'eq_enabled', 'eq_gains_db', 'vol_left', 'vol_right',
      'drc_enabled', 'drc_preset', 'interrupting_continue', 'v3_auto_topup', 'v3_theme_override']) {
      const value = this.values['user_preference_' + key]
      if (typeof value === 'string' && value.length <= 160 && /^[a-zA-Z0-9., -]+$/.test(value)) {
        this.library.settings[key] = value
        this.stats.detected = true
      }
    }
    const spring = this.values['user_preference_spring_animation_params']
    if (typeof spring === 'string' && spring.length <= 1024) {
      try {
        const params = JSON.parse(spring) as LegacySpring
        if (Number.isFinite(params.mass) && params.mass >= 0.2 && params.mass <= 0.5 &&
          Number.isInteger(params.stiffness) && params.stiffness >= 100 && params.stiffness <= 320 &&
          Number.isInteger(params.damping) && params.damping >= 8 && params.damping <= 30) {
          this.library.spring = { mass: params.mass, stiffness: params.stiffness, damping: params.damping }
          this.stats.detected = true
        }
      } catch {
        // Invalid optional animation data must not block recovery of playlists.
      }
    }
    this.sources('user_data_source', this.library.sourceIds)
    this.sources('show_user_data_source', this.library.visibleIds)
    this.library.sourceIds.forEach((id: string) => { this.known.add(id) })
    const mode = this.values['user_preference_play_mode']
    if (mode !== undefined) {
      this.stats.detected = true
      if (/^[0-3]$/.test(identifier(mode))) { this.library.mode = Number(mode) } else { this.stats.invalid++ }
    }
    for (const track of this.tracks(this.decode('playlist'))) { this.library.queue.push(track) }
    this.countUnresolved(this.library.queue)
    const last = this.decode('last_song')
    if (last !== undefined) {
      this.library.last = this.track(last)
      if (this.library.last) { this.countUnresolved([this.library.last]) }
    }
    for (const item of this.array(this.decode('aggregation_playlist'))) { this.collection(item) }
    for (const key of Object.keys(this.values)) {
      if (key.startsWith(SONGS_PREFIX) && !this.lists.has(key.slice(SONGS_PREFIX.length))) {
        this.stats.detected = true
        this.stats.orphans++
      }
    }
    this.history()
    if (downloads) { this.downloads(downloads) }
    this.stats.sources = this.library.sourceIds.length
    this.stats.queued = this.library.queue.length
    this.stats.collections = this.library.collections.length
    this.stats.history = this.library.history.length
    return this.library
  }
}

export function inspectLibrary(values: Record<string, Object>, keys?: LegacyKeys, downloads?: Row): LegacyLibrary {
  return new Reader(values, keys).read(downloads)
}
