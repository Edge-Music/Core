import { MediaExtras, coverBytes, embedded, readLrc, saveExtras, readWords, pickWords } from './Sidecars'
import { LyricText } from './Lyrics'
import { AudioCopy } from '../upgrade/Migration'
import { receive, cursor, clearSegments } from './Segments'
import { fileIo as fs, picker, fileUri } from '@kit.CoreFileKit'
import { util } from '@kit.ArkTS'
import { common } from '@kit.AbilityKit'
import { media } from '@kit.MediaKit'
import { rcp } from '@kit.RemoteCommunicationKit'
import { cover, Entry, filterTracks, identity, Library, serves } from './Catalog'
import { Shelf, copySong } from './Shelf'
import { replaceFile, readFile } from '../playback/QueueStore'

export interface FileRecord {
  id: string
  song: Entry
  artwork?: boolean
  added: number
  size: number
  level: string
}

const validId = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

export function decodeFile(text: string, id: string): FileRecord {
  const raw = JSON.parse(text) as FileRecord
  if (!validId.test(id) || raw.id !== id || !Number.isSafeInteger(raw.size) || raw.size < 0 ||
    !Number.isSafeInteger(raw.added) || typeof raw.level !== 'string') { throw new Error() }
  const song = copySong(raw.song, raw.song.owner)
  if (song.provider === 'local' && (song.id !== id || song.owner !== 'device')) { throw new Error() }
  return { id, song, artwork: raw.artwork === true, size: raw.size, added: raw.added, level: raw.level }
}

@ObservedV2
export class Transfer {
  readonly record: FileRecord
  cover: string = ''
  @Trace phase: string = 'queued'
  @Trace progress: number = 0
  revision: number = 0
  constructor(record: FileRecord) { this.record = record }
}

async function discard(path: string): Promise<void> {
  try { await fs.unlink(path) } catch {}
}

async function metadata(path: string, extras: MediaExtras): Promise<media.AVMetadata> {
  try {
    const file = await fs.open(path, fs.OpenMode.READ_ONLY)
    try {
      let extractor: media.AVMetadataExtractor
      if (canIUse('SystemCapability.Multimedia.Media.AVMetadataExtractor')) {
        extractor = await media.createAVMetadataExtractor()
      } else { throw new Error('extractor_unavailable') }
      try {
        extractor.fdSrc = { fd: file.fd, offset: 0, length: (await fs.stat(file.fd)).size }
        const info = await extractor.fetchMetadata()
        const audio = String(info.hasAudio).toLowerCase()
        if (!['yes', 'true', '1'].includes(audio) && !info.mimeType?.startsWith('audio/')) { throw new Error() }
        try { extras.art = await embedded(extractor) } catch {}
        return info
      } finally { await extractor.release() }
    } finally { await fs.close(file) }
  } catch {
    throw new Error('audio_metadata')
  }
}

@ObservedV2
export class Offline {
  @Trace private files: FileRecord[] = []
  @Trace private jobs: Transfer[] = []
  @Trace ready: boolean = false
  @Trace importing: boolean = false
  @Trace issue: boolean = false
  @Trace batching: boolean = false
  @Trace repairing: boolean = false
  @Trace removing?: Entry
  @Trace query: string = ''
  private folder = ''
  private active?: Transfer
  private session?: rcp.Session
  private closed = false
  private holdBatch = false
  private generation = 0
  private readonly shelf: Shelf
  private readonly sources: Library[]

  constructor(shelf: Shelf, sources: Library[]) {
    this.shelf = shelf
    this.sources = sources
  }

  @Computed
  get tasks(): Transfer[] {
    if (!this.shelf.ready) { return [] }
    return this.jobs.filter(job => !!this.shelf.currentSong(job.record.song))
  }

  @Computed
  get sizes(): Map<string, number> {
    const result = new Map<string, number>()
    for (const file of this.files) { result.set(file.id, file.size) }
    return result
  }

  @Computed
  get tracks(): Entry[] { return filterTracks(this.allTracks, this.query) }

  @Computed
  get allTracks(): Entry[] {
    if (!this.shelf.ready) { return [] }
    const result: Entry[] = []
    for (const record of this.files) {
      const item = this.shelf.currentSong(record.song)
      if (!item) { continue }
      item.offlineId = record.id
      if (record.artwork) { item.cover = fileUri.getUriFromPath(this.folder + record.id + '.jpg') }
      result.push(item)
    }
    return result
  }

  async start(directory: string): Promise<void> {
    this.folder = directory + '/music-v1/'
    try {
      if (!await fs.access(this.folder)) { await fs.mkdir(this.folder) }
      const files: FileRecord[] = []
      const waiting: Transfer[] = []
      for (const name of await fs.listFile(this.folder)) {
        if ((name.endsWith('.chunk') || name.endsWith('.part') || name.endsWith('.resume')) &&
          validId.test(name.split('.')[0]) && (name.endsWith('.chunk') || !await fs.access(this.folder + name.split('.')[0] + '.job'))) {
          await discard(this.folder + name)
          continue
        }
        if (!name.endsWith('.json') && !name.endsWith('.job')) { continue }
        const id = name.split('.')[0]
        if (!validId.test(id)) { continue }
        try {
          const record = decodeFile(await readFile(this.folder + name), id)
          if (name === id + '.job') {
            const job = new Transfer(record)
            job.phase = 'paused'
            const saved = await cursor(this.folder + id)
            if (saved) { job.progress = Math.floor(saved.offset * 100 / saved.total) }
            waiting.push(job)
          } else if (name === id + '.json' && record.size > 0 &&
            (await fs.stat(this.folder + id + '.audio')).size === record.size) {
            if (record.artwork) {
              try { record.artwork = (await fs.stat(this.folder + id + '.jpg')).size > 0 } catch { record.artwork = false }
            }
            files.push(record)
          } else { this.issue = true }
        } catch { this.issue = true }
      }
      this.files = files.sort((a, b) => b.added - a.added)
      this.jobs = waiting.filter(job => !files.some(file => file.id === job.record.id))
      this.ready = true
    } catch { this.issue = true }
  }

  pathFor(track: Entry): string {
    const id = track.provider === 'local' ? track.id : track.offlineId
    const record = this.files.find(file => file.id === id)
    const current = record ? this.shelf.currentSong(record.song) : undefined
    if (!record || !current || identity(current) !== identity(track) || !validId.test(record.id)) { throw new Error() }
    return this.folder + record.id + '.audio'
  }

  @Computed
  get artworkBySong(): Map<string, string> {
    const covers = new Map<string, string>()
    for (const track of this.allTracks) {
      if (track.cover && !covers.has(identity(track))) { covers.set(identity(track), track.cover) }
    }
    return covers
  }

  @Trace private currentArtKey: string = ''
  @Trace private currentArtUrl: string = ''

  currentArt(song: Entry, url: string): void {
    this.currentArtKey = identity(song)
    this.currentArtUrl = url
  }

  coverFor(track?: Entry, pixels: number = 800): string {
    if (!track) { return '' }
    if (!track.offlineId && track.provider !== 'local') {
      return this.artworkBySong.get(identity(track)) ?? cover(track.cover || (this.currentArtKey === identity(track) ? this.currentArtUrl : ''), pixels)
    }
    try {
      const base = this.pathFor(track).slice(0, -6)
      return this.files.find(f => f.id === (track.offlineId ?? track.id))?.artwork ?
        fileUri.getUriFromPath(base + '.jpg') : ''
    } catch { return '' }
  }

  lyrics(track: Entry): Promise<LyricText> {
    return readWords(this.pathFor(track).slice(0, -6))
  }

  async attachLrc(context: common.Context, track: Entry): Promise<boolean> {
    if (this.importing || this.closed) { return false }
    this.importing = true
    this.issue = false
    try {
      const words = await pickWords(context)
      if (!words || this.closed) { return false }
      const base = this.pathFor(track).slice(0, -6)
      await replaceFile(base + '.lyrics', JSON.stringify(words))
      return true
    } catch { this.issue = true; return false } finally { this.importing = false }
  }

  private async publish(record: FileRecord, temp: string, extras: MediaExtras, cover: string = ''): Promise<void> {
    const target = this.folder + record.id
    try {
      record.size = (await fs.stat(temp)).size
      if (!record.size) { throw new Error() }
      await fs.rename(temp, target + '.audio')
    } catch {
      throw new Error('audio_publish')
    }
    try {
      record.artwork = await saveExtras(target, extras, cover)
      await replaceFile(target + '.json', JSON.stringify(record))
    } catch {
      await discard(target + '.audio')
      await discard(target + '.jpg')
      await discard(target + '.lyrics')
      throw new Error()
    }
    this.files = [record].concat(this.files)
  }

  private async fetchArt(source: Library, song: Entry, hint: string): Promise<ArrayBuffer | undefined> {
    const direct = await coverBytes(hint)
    if (direct || !source.artwork || !serves(source, song)) { return direct }
    try { return await coverBytes(await source.artwork(song)) } catch { return undefined }
  }

  @Computed
  get missingArt(): number {
    return this.allTracks.filter(item => item.provider !== 'local' && !item.cover).length
  }

  async repairArt(): Promise<number> {
    if (!this.ready || this.closed || this.repairing) { return 0 }
    this.repairing = true
    const generation = this.generation
    let restored = 0
    try {
      for (const file of this.files.slice()) {
        if (this.closed || generation !== this.generation) { break }
        if (file.artwork || file.song.provider === 'local') { continue }
        const song = this.shelf.currentSong(file.song)
        if (!song) { continue }
        const source = this.sources.find(item => serves(item, song))
        if (!source) { continue }
        const extras = new MediaExtras()
        extras.art = await this.fetchArt(source, song, '')
        if (!extras.art || !this.files.some(item => item.id === file.id) || generation !== this.generation ||
          !this.shelf.currentSong(file.song)) { continue }
        const base = this.folder + file.id
        if (!await saveExtras(base, extras, '')) { continue }
        const updated: FileRecord = { id: file.id, song: file.song, size: file.size, added: file.added,
          level: file.level, artwork: true }
        try {
          if (this.files.some(item => item.id === file.id)) { await replaceFile(base + '.json', JSON.stringify(updated)) }
          if (!this.files.some(item => item.id === file.id)) {
            await discard(base + '.json')
            await discard(base + '.jpg')
            continue
          }
          this.files = this.files.map(item => item.id === file.id ? updated : item)
          restored++
        } catch { await discard(base + '.jpg') }
      }
    } finally { this.repairing = false }
    return restored
  }

  async copyOld(context: common.Context, rows: AudioCopy[]): Promise<number> {
    if (!this.ready || this.importing || this.closed) { throw new Error() }
    this.importing = true
    let copied = 0
    try {
      const options = new picker.DocumentSaveOptions()
      options.pickerMode = picker.DocumentPickerMode.DOWNLOAD
      const root = (await new picker.DocumentViewPicker(context).save(options))[0]
      if (!root) { throw new Error() }
      const directory = new fileUri.FileUri(root + '/Music').path
      for (const row of rows) {
        if (this.closed) { break }
        const song = this.shelf.storedSong(row.song)
        if (!song || song.provider !== 'omsp' || this.has(row.song) ||
          row.path.slice(0, row.path.lastIndexOf('/')) !== directory) { continue }
        const id = util.generateRandomUUID()
        const temp = this.folder + id + '.part'
        try {
          const file = await fs.open(row.path, fs.OpenMode.READ_ONLY)
          try {
            if ((await fs.stat(file.fd)).size !== row.size) { continue }
            await fs.copyFile(file.fd, temp)
          } finally { await fs.close(file) }
          if ((await fs.stat(temp)).size !== row.size) { continue }
          const extras = new MediaExtras()
          const info = await metadata(temp, extras)
          if (this.closed || !this.shelf.storedSong(row.song) || this.has(row.song)) { continue }
          const lrc = row.path.replace(/\.[^/.]+$/, '.lrc')
          if (lrc !== row.path) {
            try { extras.words = await readLrc(lrc) } catch {}
          }
          song.playable = true
          if (Number(info.duration) > 0) { song.duration = Number(info.duration) }
          await this.publish({ id, song, added: row.added, level: '', size: 0 }, temp, extras)
          copied++
        } catch { this.issue = true } finally { await discard(temp) }
      }
      return copied
    } finally { this.importing = false }
  }

  async choose(context: common.Context): Promise<void> {
    if (!this.ready || this.importing) { return }
    this.importing = true
    this.issue = false
    try {
      const view = new picker.AudioViewPicker(context)
      const options = new picker.AudioSelectOptions()
      options.maxSelectNumber = 100
      const selected = await view.select(options)
      for (const uri of selected) {
        if (this.closed) { break }
        const id = util.generateRandomUUID()
        const temp = this.folder + id + '.part'
        try {
          const file = await fs.open(uri, fs.OpenMode.READ_ONLY)
          try { await fs.copyFile(file.fd, temp) } finally { await fs.close(file) }
          const extras = new MediaExtras()
          const info = await metadata(temp, extras)
          const title = info.title?.trim() || decodeURIComponent(uri.split('/').pop() ?? id).replace(/\.[^.]+$/, '')
          const artist = info.artist?.trim() ?? ''
          const duration = Number(info.duration)
          const song: Entry = { id, kind: 'songs', provider: 'local', owner: 'device', title,
            artistNames: artist ? [artist] : [], subtitle: [artist, info.album ?? ''].filter(v => !!v).join(' · '),
            cover: '', playable: true, duration: Number.isFinite(duration) && duration > 0 ? duration : 0 }
          await this.publish({ id, song, level: '', size: 0, added: Date.now() }, temp, extras)
        } catch { this.issue = true } finally { await discard(temp) }
      }
    } catch { this.issue = true } finally { this.importing = false }
  }

  async remove(): Promise<void> {
    const song = this.removing
    this.removing = undefined
    if (!song) { return }
    try {
      const path = this.pathFor(song)
      await fs.unlink(path)
      this.files = this.files.filter(file => file.id !== song.offlineId)
      await discard(this.folder + song.offlineId + '.jpg')
      await discard(this.folder + song.offlineId + '.lyrics')
      await discard(this.folder + song.offlineId + '.json')
      await discard(this.folder + song.offlineId + '.job')
    } catch { this.issue = true }
  }

  has(track: Entry): boolean {
    const song = this.shelf.storedSong(track)
    if (!song) { return false }
    const key = identity(song)
    return this.jobs.some(job => identity(job.record.song) === key) || this.files.some(file => identity(file.song) === key)
  }

  pendingDownloads(items: Entry[]): Entry[] {
    const known = new Set<string>()
    for (const job of this.jobs) { known.add(identity(job.record.song)) }
    for (const file of this.files) { known.add(identity(file.song)) }
    const result: Entry[] = []
    for (const item of items) {
      if (item.kind !== 'songs' || item.provider === 'local' || !item.playable || item.offlineId) { continue }
      const stored = this.shelf.storedSong(item)
      if (!stored) { continue }
      const key = identity(stored)
      if (known.has(key)) { continue }
      known.add(key)
      result.push(item)
    }
    return result
  }

  async batch(items: Entry[], level: string): Promise<void> {
    if (this.batching || !this.ready) { return }
    const generation = this.generation
    this.batching = true
    this.holdBatch = false
    try {
      const seen = new Set<string>()
      for (const song of items) {
        if (this.closed || generation !== this.generation) { break }
        const key = identity(song)
        if (seen.has(key) || song.kind !== 'songs' || song.offlineId) { continue }
        seen.add(key)
        await this.enqueue(song, level)
      }
    } finally { if (generation === this.generation) { this.batching = false } }
  }

  async enqueue(track: Entry, level: string): Promise<void> {
    if (!this.ready || !track.playable || track.provider === 'local' || this.has(track)) { return }
    const song = this.shelf.storedSong(track)
    if (!song) { return }
    if (!this.batching && !this.tasks.length) { this.holdBatch = false }
    const generation = this.generation
    const job = new Transfer({ id: util.generateRandomUUID(), song, added: Date.now(), size: 0, level })
    job.cover = track.cover || (this.currentArtKey === identity(track) ? this.currentArtUrl : '')
    this.jobs = this.jobs.concat([job])
    job.phase = 'preparing'
    try {
      await replaceFile(this.folder + job.record.id + '.job', JSON.stringify(job.record))
      job.phase = this.closed || generation !== this.generation || this.holdBatch ||
        !this.shelf.currentSong(song) ? 'paused' : 'queued'
    } catch {
      job.phase = 'failed'
      return
    }
    this.pump()
  }

  @Trace cleaning: boolean = false

  async partialBytes(clear: boolean = false): Promise<number> {
    if (this.cleaning) { throw new Error() }
    this.cleaning = true
    let size = 0
    try {
      for (const job of this.tasks) {
        if (job === this.active || !['paused', 'failed'].includes(job.phase) ||
          !this.shelf.currentSong(job.record.song)) { continue }
        const base = this.folder + job.record.id
        if (clear) {
          await clearSegments(base)
          job.progress = 0
        }
        try {
          if (await fs.access(base + '.part')) { size += (await fs.stat(base + '.part')).size }
        } catch {
          throw new Error('partial_size')
        }
      }
      return size
    } finally { this.cleaning = false }
  }

  pauseAll(): void {
    this.holdBatch = true
    for (const job of this.tasks) { this.pause(job) }
  }

  resumeAll(): void {
    if (this.cleaning) { return }
    this.holdBatch = false
    for (const job of this.tasks) {
      if (job.phase === 'paused' || job.phase === 'failed') { job.phase = 'queued' }
    }
    this.pump()
  }

  pause(job: Transfer): void {
    if (job.phase !== 'running' && job.phase !== 'queued') { return }
    job.phase = 'paused'
    job.revision++
    if (this.active === job) {
      try { this.session?.cancel() } catch {}
    }
  }

  resume(job: Transfer): void {
    if (this.cleaning) { return }
    if (!['paused', 'failed'].includes(job.phase)) { return }
    this.holdBatch = false
    job.phase = 'queued'
    this.pump()
  }

  async cancel(job: Transfer): Promise<void> {
    if (job.phase === 'saving' || job.phase === 'preparing') { return }
    this.pause(job)
    job.phase = 'cancelled'
    this.jobs = this.jobs.filter(item => item !== job)
    await discard(this.folder + job.record.id + '.job')
    if (job !== this.active) { await clearSegments(this.folder + job.record.id) }
  }

  stop(closed: boolean): void {
    this.generation++
    this.batching = false
    this.holdBatch = false
    this.closed = closed
    for (const job of this.jobs) { this.pause(job) }
    this.removing = undefined
    this.query = ''
  }

  onTransfer?: (active: boolean) => void

  private async pump(): Promise<void> {
    if (this.active || this.closed) { return }
    const job = this.jobs.find(item => item.phase === 'queued')
    if (!job) { return }
    this.active = job
    this.onTransfer?.(true)
    const ticket = ++job.revision
    const record = job.record
    const base = this.folder + record.id
    job.phase = 'running'
    try {
      await replaceFile(base + '.job', JSON.stringify(record))
      if (ticket !== job.revision) { return }
      const song = this.shelf.currentSong(record.song)
      if (!song) { throw new Error() }
      const source = this.sources.find(item => serves(item, song))
      if (!source) { throw new Error() }
      const extras = new MediaExtras()
      const url = await source.download(song, record.level, words => { extras.words = words })
      if (ticket !== job.revision) { return }
      if (!/^https?:\/\/[^\s]+$/i.test(url)) { throw new Error() }
      await receive(base, url, () => ticket === job.revision, session => { this.session = session },
        percent => { if (ticket === job.revision) { job.progress = percent } })
      if (ticket !== job.revision) { return }
      let info: media.AVMetadata
      try { info = await metadata(base + '.part', extras) } catch {
        await clearSegments(base)
        throw new Error()
      }
      if (ticket !== job.revision) { return }
      job.phase = 'saving'
      if (Number(info.duration) > 0) { record.song.duration = Number(info.duration) }
      if (!extras.words && song.provider === 'netease') {
        try { extras.words = await source.lyrics(song) } catch {}
      }
      if (!extras.art?.byteLength) { extras.art = await this.fetchArt(source, song, job.cover) }
      await this.publish(record, base + '.part', extras)
      this.jobs = this.jobs.filter(item => item !== job)
      await discard(base + '.job')
    } catch {
      if (ticket === job.revision) { job.phase = 'failed' }
    } finally {
      this.session = undefined
      if (!this.jobs.includes(job)) {
        await clearSegments(base)
        await discard(base + '.job')
      }
      this.active = undefined
      this.pump()
      if (!this.active) { this.onTransfer?.(false) }
    }
  }
}
