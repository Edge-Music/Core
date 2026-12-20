import { sessionArtwork } from '../system/SessionArtwork'
import { Radio } from './Radio'
import { Personal } from './Personal'
import { filterTracks } from './Catalog'
import { DeviceSession } from '../account/DeviceSession'
import { PlayerStyle } from '../theme/PlayerStyle'
import { Discovery, personalizedMix } from './Discovery'
import { Listening } from './Listening'
import { combineLists, ImportPlan } from '../upgrade/Migration'
import { Cards } from '../system/Cards'
import { Sleep } from '../system/Sleep'
import { LyricWindows } from '../system/Windows'
import { PlaylistSync } from '../system/PlaylistSync'
import { unpackHandoff } from '../system/TransferData'
import { Offline } from './Offline'
import { Shelf } from './Shelf'
import { buildLyrics, heldCue, LineCue, lineAt, standardLyrics } from './Lyrics'
import { common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { SystemPlayback } from '../playback/SystemPlayback'
import { QueueStore } from '../playback/QueueStore'
import { Catalog, CatalogState, Entry, identity, Kind, Library, Provider, Query, queueFor } from './Catalog'
import { NetEaseLibrary, OmspLibrary } from './Libraries'
import { emptyPlayback, Playback, Transport } from '../playback/Transport'
import { PcmOutput } from '../playback/PcmOutput'

interface CatalogVisit {
  results: CatalogState
  selected: string
  order: string
  filter: string
  filtering: boolean
}

@ObservedV2
export class MusicModel {
  readonly windows = new LyricWindows()
  readonly sync = new PlaylistSync()
  readonly sleep = new Sleep(() => this.transport.pause())
  ready: Promise<void> = Promise.resolve()
  @Trace handoffFailed: boolean = false
  private received = 0
  @Trace showingLyrics: boolean = false
  @Trace lines: LineCue[] = []
  @Trace activeLine: number = -1
  @Trace lyricState: string = 'waiting'
  private lyricRequest = 0
  @Trace systemLimited: boolean = false
  @Trace storageFailed: boolean = false
  @Trace resumeOnFocus: boolean = false
  @Trace optionFailed: boolean = false
  private bridge?: SystemPlayback
  private history?: QueueStore
  private options?: preferences.Preferences
  private queueFromLyrics: boolean = false
  private shownRevision: number = -1
  @Trace showingQueue: boolean = false
  @Trace queue: Entry[] = []
  @Trace keyword: string = ''
  @Trace results: CatalogState = { query: { kind: 'playlists', keyword: '' }, items: [], failed: [],
    connected: 0, loading: true }
  playbackAt: number = 0
  @Trace playback: Playback = emptyPlayback()
  @Trace mode: Kind = 'songs'
  readonly radio = new Radio()
  private closed = false
  readonly personal = new Personal()
  readonly style = new PlayerStyle()
  readonly net = new NetEaseLibrary()
  private readonly sources: Library[] = [this.net, new OmspLibrary()]
  private readonly catalog = new Catalog(this.sources)
  readonly shelf = new Shelf(this.sources)
  readonly offline = new Offline(this.shelf, this.sources)
  readonly listening = new Listening(this.shelf)
  readonly discovery = new Discovery(this.sources)
  @Trace tab: string = 'home'
  @Trace listOrder: string = 'default'
  @Trace filtering: boolean = false
  @Trace filter: string = ''
  @Trace searchSource: string = 'all'
  @Trace cloudSource: string = 'all'

  private restoreSlots(): void {
    this.radio.cancel()
    const extras = this.personal.slots.map(slot =>
      this.sources.find(service => service.slot === slot) ?? new OmspLibrary(slot))
    this.sources.splice(2, this.sources.length - 2, ...extras)
    for (const service of this.sources) {
      service.enabled = !this.personal.hidden.includes(service.slot ?? service.provider)
    }
  }

  include(slot: string, enabled: boolean): void {
    const hidden = this.personal.hidden.filter(key => key !== slot)
    if (!enabled) { hidden.push(slot) }
    this.personal.hidden = hidden
    this.personal.save()
    this.restoreSlots()
    this.clearCache()
    this.searchSource = 'all'
    this.cloudSource = 'all'
    this.navigate('home')
  }

  async configureSlot(remove: string = ''): Promise<void> {
    if (await this.personal.configure(remove)) {
      this.restoreSlots()
      this.searchSource = 'all'
      this.cloudSource = 'all'
    }
  }

  async moveSource(slot: string, delta: number): Promise<void> {
    if (await this.personal.move(slot, delta)) {
      this.restoreSlots()
      this.clearCache()
      if (this.tab === 'home') { this.discovery.start() }
    }
  }

  neighbor(delta: number): Entry | undefined {
    return this.playback.track ? this.transport.neighbor(delta) : undefined
  }

  sourceSlot(owner: string): string {
    const source = this.sources.find(item => item.provider === 'omsp' && item.scope === owner)
    return source?.slot ?? 'omsp'
  }

  private ordered(tracks: Entry[]): Entry[] {
    const visible = filterTracks(tracks, this.filter)
    if (this.listOrder === 'title') { return visible.slice().sort((a: Entry, b: Entry) => a.title.localeCompare(b.title)) }
    if (this.listOrder === 'artist') {
      return visible.slice().sort((a: Entry, b: Entry) =>
        (a.artistNames?.[0] ?? a.subtitle).localeCompare(b.artistNames?.[0] ?? b.subtitle))
    }
    return visible
  }

  @Computed
  get visibleResults(): Entry[] {
    if (this.results.query.parent) { return this.ordered(this.results.items) }
    const source = this.tab === 'search' ? this.searchSource : this.tab === 'library' ? this.cloudSource : 'all'
    if (source === 'all') { return this.results.items }
    const selected = source.split(',')
    const slots = selected.some(value => value.startsWith('omsp:'))
    return this.results.items.filter(item => selected.includes(item.provider) ||
      (slots && item.provider === 'omsp' && selected.includes('omsp:' + this.sourceSlot(item.owner))))
  }

  setSearchSources(values: string[]): void {
    const prior = this.searchSource.split(',')
    const added = values.find(value => !prior.includes(value))
    const selected = values.filter(value => value !== 'all' && !(added === 'omsp' && value.startsWith('omsp:')) &&
      !(added?.startsWith('omsp:') && value === 'omsp'))
    this.searchSource = added === 'all' || !selected.length ? 'all' : selected.join(',')
  }

  private savedTracks(): Entry[] {
    const saved: Entry[] = []
    for (const list of this.shelf.lists) {
      for (const song of list.tracks) { saved.push(song) }
    }
    return saved
  }

  @Computed
  get homeTracks(): Entry[] {
    const saved = this.savedTracks()
    return personalizedMix(this.discovery.daily.items,
      this.discovery.mode === 'daily' && this.discovery.daily.items.length ? [] : this.discovery.mix.items,
      saved, this.discovery.mode, this.discovery.mode === 'daily' || !this.personal.listening ? [] : this.listening.recent)
  }

  @Computed
  get localName(): string {
    return this.shelf.lists.find(list => list.id === this.shelf.selected)?.name ?? ''
  }

  @Computed
  get localTracks(): Entry[] {
    const tracks = this.shelf.lists.find(list => list.id === this.shelf.selected)?.tracks ?? []
    return this.ordered(tracks)
  }

  activate(item: Entry, index: number): void {
    if (this.showingQueue || this.results.query.parent || this.tab === 'search' || this.tab === 'library') {
      this.open(item, index)
      return
    }
    const tracks = this.tab === 'offline' ? this.offline.tracks : this.tab === 'home' ? this.homeTracks :
      this.tab === 'history' ? this.listening.tracks : this.localTracks
    if (tracks[index] && identity(tracks[index]) === identity(item)) {
      this.playFrom(tracks, index, this.tab === 'home' ? this.discovery.mode : '')
    }
  }

  private libraryOrigin: string = 'home'

  navigate(tab: string): void {
    this.closePanels()
    if (['home', 'mine', 'search'].includes(this.tab)) { this.libraryOrigin = this.tab }
    this.offline.removing = undefined
    this.listening.cancelRemoval()
    this.visits = []
    this.catalog.cancel()
    this.filtering = false
    this.filter = ''
    this.listOrder = 'default'
    this.tab = tab
    this.results = { query: { keyword: '', kind: 'playlists' }, items: [], failed: [], connected: 0, loading: false }
    this.shelf.selected = ''
    if (tab === 'library') { this.mine() }
    if (tab === 'search') { this.search(false) }
    if (tab === 'home') { this.discovery.start() }
  }

  related(song: Entry, album: boolean): void {
    const id = album ? song.albumId : song.artistId
    const title = album ? song.albumName : song.artistNames?.[0]
    if (!id || !title) { return }
    this.shelf.action = undefined
    this.closePanels()
    this.detail({ id, title, provider: song.provider, owner: song.owner, kind: album ? 'albums' : 'artists',
      subtitle: album ? song.artistNames?.[0] ?? '' : '', duration: 0, playable: false, cover: album ? song.cover : '' })
  }

  detail(entry: Entry): void {
    this.visits.push({ results: this.results, selected: this.shelf.selected, order: this.listOrder,
      filter: this.filter, filtering: this.filtering })
    this.shelf.selected = ''
    this.filtering = false
    this.filter = ''
    this.listOrder = 'default'
    this.load({ keyword: '', kind: 'songs', parent: entry })
  }

  playFrom(items: Entry[], index: number, radio: string = ''): void {
    if (!items[index]?.playable) { return }
    this.transport.select(queueFor(items), queueFor(items.slice(0, index)).length, 0, radio)
  }

  shuffleList(items: Entry[]): void {
    const tracks = queueFor(items)
    if (!tracks.length) { return }
    this.transport.setMode('shuffle')
    this.transport.select(tracks, Math.floor(Math.random() * tracks.length))
  }

  playAll(items: Entry[], radio: string = ''): void {
    const tracks = queueFor(items)
    if (tracks.length) { this.transport.select(tracks, 0, 0, radio) }
  }
  private readonly output = new PcmOutput(this.style)
  readonly sound = this.output.sound
  @Trace bitrate: number = 0
  private streamRevision = 0

  private async address(track: Entry): Promise<string> {
    const ticket = ++this.streamRevision
    this.bitrate = 0
    if (track.provider === 'local' || track.offlineId) { return this.offline.pathFor(track) }
    return this.catalog.resolve(track, this.sound.value.stream, (br: number) => {
      if (ticket === this.streamRevision && Number.isFinite(br)) { this.bitrate = br }
    })
  }

  download(track: Entry): void {
    this.offline.enqueue(track, this.sound.value.download)
    this.shelf.action = undefined
    this.navigate('offline')
  }
  readonly dynamics = this.output.dynamics
  @Trace foreground: boolean = true
  readonly transport = new Transport(this.output, (track: Entry) => this.address(track),
    (value: Playback) => {
      const previous = this.playback
      this.playbackAt = Date.now()
      this.playback = value
      if (this.showingQueue && this.shownRevision !== this.transport.queueRevision) { this.readQueue() }
      this.fillRadio()
      if (previous.phase === 'playing' && value.phase !== 'playing') { this.listening.flush() }
      this.syncLyrics(previous, value)
      this.surfaces()
      this.bridge?.update(value)
      this.history?.update(value)
    })
  setAutoFill(enabled: boolean): void {
    this.personal.setAutoFill(enabled)
    this.radio.cancel()
    this.fillRadio()
  }

  fillRadio(retry: boolean = false): void {
    if (this.closed || !this.personal.autoFill) { return }
    if (retry) { this.radio.cancel() }
    this.radio.check(this.transport, this.playback, this.sources, this.discovery,
      () => this.savedTracks(), () => this.personal.listening ? this.listening.recent : [])
  }

  private visits: CatalogVisit[] = []

  setSystemLyrics(enabled: boolean): void {
    this.style.systemLyrics = enabled
    this.style.save()
    this.bridge?.desktopLyrics(enabled)
  }

  private surfaces(force: boolean = false): void {
    const track = this.playback.track
    const line = this.stageLine
    this.windows.refresh(line?.text || track?.title || '', line?.translation || track?.subtitle || '',
      this.playback.phase === 'playing')
    Cards.update(this.playback, line?.text.trim() ?? '', force)
  }

  async receive(payload: string): Promise<void> {
    const ticket = ++this.received
    const before = this.transport.queueRevision
    await this.ready
    if (ticket !== this.received || before !== this.transport.queueRevision) { return }
    try {
      const data = unpackHandoff(payload, this.shelf, Date.now())
      this.history?.cancelRestore()
      this.handoffFailed = false
      await this.transport.receive(data.track, data.mode, data.position, data.playing)
    } catch { this.handoffFailed = true }
  }

  attach(context: common.UIAbilityContext): void {
    DeviceSession.attach(context)
    Cards.attach(this.shelf, context.cacheDir)
    Cards.artwork = (track: Entry) => this.offline.coverFor(track, 320)
    this.shelf.onPublished = () => this.surfaces(true)
    this.bridge = new SystemPlayback(context, this.transport, (limited: boolean) => { this.systemLimited = limited })
    this.offline.onTransfer = (active: boolean) => this.bridge?.transfer(active)
    this.bridge.loadArtwork = async (song: Entry) => {
      let url = this.offline.coverFor(song, 480)
      if (!url && song.provider !== 'local' && !song.offlineId) {
        const service = this.sources.find(item => item.provider === song.provider && item.scope === song.owner)
        if (service?.artwork) { url = await service.artwork(song) }
        if (this.playback.track !== song) { return undefined }
        if (url) { this.offline.currentArt(song, url); Cards.refresh() }
      }
      return sessionArtwork(url)
    }
    this.history = new QueueStore(context.filesDir, this.transport, (failed: boolean) => { this.storageFailed = failed })
    try {
      this.options = preferences.getPreferencesSync(context, { name: 'playback_options_v1' })
      this.resumeOnFocus = this.options.getSync('resume_on_focus', false) === true
      this.transport.resumeAfterInterrupt = this.resumeOnFocus
    } catch { this.optionFailed = true }
    this.personal.start(context)
    this.catalog.cacheEnabled = this.personal.remember
    this.restoreSlots()
    this.style.start(context)
    this.bridge.desktopLyrics(this.style.systemLyrics)
    this.sound.start(context)
    this.ready = Promise.all([this.shelf.start(context.filesDir), this.offline.start(context.filesDir),
      this.listening.start(context.filesDir)]).then(async () => {
      await this.history?.restore((provider, owner) => this.sources.some(source => source.provider === provider && source.scope === owner))
      this.surfaces(true)
    })
    this.transport.onListening = (song: Entry, delta: number, ticket: number, duration: number) => {
      if (!this.personal.listening) { return }
      try { this.listening.advance(song, delta, ticket, duration) } catch { this.listening.issue = 'write' }
    }
    this.discovery.start()
  }

  async setResumeOnFocus(enabled: boolean): Promise<void> {
    this.resumeOnFocus = enabled
    this.transport.resumeAfterInterrupt = enabled
    try {
      if (!this.options) { throw new Error() }
      this.options.putSync('resume_on_focus', enabled)
      await this.options.flush()
      this.optionFailed = false
    } catch { this.optionFailed = true }
  }

  async checkpoint(): Promise<void> {
    await Promise.all([this.history?.flush(this.playback), this.listening.flush()])
  }

  async importLegacy(plan: ImportPlan): Promise<number> {
    await this.ready
    if (plan.lists.length) {
      const saved = await this.shelf.mergeIncoming(existing => combineLists(existing, plan.lists, this.shelf))
      if (!saved) { throw new Error() }
    }
    let skipped = plan.history.length ? await this.listening.importHistory(plan.history) : 0
    if (plan.autoFill !== undefined) {
      await this.personal.setAutoFill(plan.autoFill, true)
      if (!this.personal.autoFill) { this.radio.cancel() }
    }
    if (plan.spring) { await this.style.importSpring(plan.spring.mass, plan.spring.stiffness, plan.spring.damping) }
    if (plan.sound) { await this.sound.importIfUnset(plan.sound) }
    try {
      if (plan.resume !== undefined && this.options && this.options.getSync('resume_on_focus', '') === '') {
        await this.setResumeOnFocus(plan.resume)
        if (this.optionFailed) { throw new Error() }
      }
    } catch {
      throw new Error('legacy_resume')
    }
    if (plan.queue.length && !this.playback.track && !this.storageFailed &&
      plan.queue.every(song => !!this.shelf.storedSong(song))) {
      this.transport.restore(plan.queue, plan.index, plan.mode, 0, [])
      if (!this.playback.track) { skipped += plan.queue.length }
      await this.checkpoint()
      if (this.storageFailed) { throw new Error() }
    } else { skipped += plan.queue.length }
    return skipped
  }

  @Computed
  get stageLine(): LineCue | undefined {
    return heldCue(this.lines, this.playback.position)
  }

  private syncLyrics(previous: Playback, value: Playback): void {
    if (value.track !== previous.track || value.phase === 'loading' || !value.track) {
      this.lyricRequest++
      this.lines = []
      this.activeLine = -1
      this.lyricState = 'waiting'
      if (!value.track) {
        this.closePanels()
        if (this.windows.lyrics.active) { this.windows.lyrics.leave() }
      }
    }
    if (value.track && value.phase === 'playing' && this.lyricState === 'waiting') { this.fetchLyrics() }
    if (this.lines.length) { this.activeLine = lineAt(this.lines, value.position) }
  }

  async fetchLyrics(): Promise<void> {
    const track = this.playback.track
    if (!track) { return }
    const ticket = ++this.lyricRequest
    this.lyricState = 'loading'
    try {
      const raw = track.provider === 'local' || track.offlineId ?
        await this.offline.lyrics(track) : await this.catalog.lyrics(track)
      if (ticket !== this.lyricRequest) { return }
      this.lines = buildLyrics(raw)
      this.activeLine = lineAt(this.lines, this.playback.position)
      this.surfaces()
      this.lyricState = this.lines.length ? 'ready' : 'empty'
      if (this.lines.length) { this.bridge?.lyrics(this.playback, standardLyrics(this.lines)) }
    } catch {
      if (ticket === this.lyricRequest) { this.lyricState = 'error' }
    }
  }

  toggleLyrics(): void {
    if (this.windows.lyrics.active) { this.windows.lyrics.leave(); return }
    const open = !this.showingLyrics
    this.closePanels()
    this.showingLyrics = open
  }

  closePanels(): void {
    this.showingLyrics = false
    this.showingQueue = false
    this.queueFromLyrics = false
    if (this.queue?.length) { this.queue = [] }
  }

  private readQueue(): void {
    this.shownRevision = this.transport.queueRevision
    this.queue = this.transport.entries()
  }

  toggleQueue(): void {
    if (this.showingQueue) {
      const restore = this.queueFromLyrics
      this.closePanels()
      this.showingLyrics = restore
      return
    }
    this.queueFromLyrics = this.showingLyrics
    this.showingLyrics = false
    this.readQueue()
    this.showingQueue = true
  }

  changeMode(): void {
    switch (this.playback.mode) {
      case 'sequence': this.transport.setMode('loop'); break
      case 'loop': this.transport.setMode('single'); break
      case 'single': this.transport.setMode('shuffle'); break
      default: this.transport.setMode('sequence')
    }
  }

  private load(query: Query): void {
    this.catalog.load(query, (value: CatalogState) => { this.results = value })
  }

  more(): void {
    const state = this.results
    if (!state.query.keyword || state.query.parent || state.loading || !state.pages?.size) { return }
    this.catalog.load(state.query, value => { this.results = value }, state)
  }

  search(remember: boolean = true): void {
    this.visits = []
    const keyword = this.keyword.trim()
    if (remember && this.tab === 'search') { this.personal.record(keyword) }
    if (this.tab === 'search' && !keyword) {
      this.catalog.cancel()
      this.results = { query: { kind: this.mode, keyword }, items: [], failed: [], loading: false, connected: 0 }
      return
    }
    this.load({ keyword, kind: keyword ? this.mode : 'playlists' })
  }

  selectKind(kind: string): void {
    if (kind !== 'songs' && kind !== 'artists' && kind !== 'albums' && kind !== 'playlists') { return }
    this.mode = kind
    this.search(false)
  }

  mine(): void {
    this.keyword = ''
    this.mode = 'songs'
    this.search()
  }

  retry(): void {
    if (this.results.pages?.size && this.results.query.keyword) { this.more() } else { this.load(this.results.query) }
  }

  open(entry: Entry, index: number): void {
    if (this.showingQueue) {
      if (this.queue[index] && identity(this.queue[index]) === identity(entry)) { this.transport.jump(index) }
      return
    }
    if (!this.visibleResults[index] || identity(this.visibleResults[index]) !== identity(entry)) { return }
    if (entry.kind !== 'songs') {
      this.detail(entry)
      return
    }
    this.playFrom(this.visibleResults, index)
  }

  back(): boolean {
    if (this.shelf.action) { this.shelf.action = undefined; return true }
    if (this.showingLyrics) { this.toggleLyrics(); return true }
    if (this.showingQueue) { this.toggleQueue(); return true }
    if (this.offline.removing) { this.offline.removing = undefined; return true }
    if (this.listening.clearing || this.listening.removing) { this.listening.cancelRemoval(); return true }
    if (this.filtering || this.filter) {
      this.filtering = false
      this.filter = ''
      return true
    }
    if (this.shelf.selected) { this.listOrder = 'default'; this.filter = ''; this.shelf.selected = ''; return true }
    if (!this.visits?.length) {
      if (this.tab !== 'home') {
        const root = this.tab === 'mine' || this.tab === 'search' ? 'home' : this.libraryOrigin
        this.navigate(root)
        return true
      }
      return false
    }
    this.catalog.cancel()
    const visit = this.visits.pop()!
    this.shelf.selected = visit.selected
    this.filter = visit.filter
    this.filtering = visit.filtering
    this.listOrder = visit.order
    const prior = visit.results
    if (prior.loading && (this.tab !== 'home' || prior.query.parent)) { this.load(prior.query) } else { this.results = prior }
    return true
  }

  rememberSearch(on: boolean): void {
    this.personal.remember = on
    this.catalog.cacheEnabled = on
    if (!on) { this.personal.clear(); this.clearCache() } else { this.personal.save() }
  }

  cacheCount(): number { return this.catalog.cacheCount() }

  clearCache(): void { this.catalog.clearCache() }

  changed(provider: Provider, slot: string = 'omsp'): void {
    this.radio.cancel()
    this.received++
    this.sync.status = ''
    this.clearCache()
    this.offline.stop(false)
    this.history?.cancelRestore()
    // Account changes invalidate any mixed queue, even when another service is currently audible.
    const before = this.sources.find(item => provider === 'netease' ? item.provider === provider : item.slot === slot)
    if (before?.scope && this.transport.entries().some(item => item.provider === provider && item.owner === before.scope)) {
      if (this.showingQueue) { this.toggleQueue() }
      this.transport.clear()
    }
    this.shelf.refresh()
    this.searchSource = 'all'
    this.cloudSource = 'all'
    this.keyword = ''
    this.results = { query: { keyword: '', kind: 'playlists' }, items: [], failed: [], connected: 0, loading: false }
    this.navigate('home')
  }

  async dispose(): Promise<void> {
    this.closed = true
    this.radio.cancel()
    this.received++
    this.sleep.cancel()
    this.shelf.onPublished = undefined
    Cards.detach()
    Cards.update(emptyPlayback(), '', true)
    this.offline.stop(true)
    this.discovery.stop()
    this.lyricRequest++
    this.history?.cancelRestore()
    this.catalog.cancel()
    const bridge = this.bridge
    this.bridge = undefined
    await Promise.all([this.checkpoint(), this.transport.shutdown(), bridge?.close(), this.windows.close(), this.sync.close()])
  }
}

// The ability owns playback. Recreating the ArkUI page must not tear down the active renderer.
export class MusicRuntime {
  private static model?: MusicModel

  static current(): MusicModel {
    if (!MusicRuntime.model) { MusicRuntime.model = new MusicModel() }
    return MusicRuntime.model
  }

  static async destroy(): Promise<void> {
    const model = MusicRuntime.model
    MusicRuntime.model = undefined
    await model?.dispose()
  }
}
