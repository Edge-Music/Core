import { image } from '@kit.ImageKit'
import { Entry } from '../music/Catalog'
import { deviceInfo } from '@kit.BasicServicesKit'
import { common, wantAgent } from '@kit.AbilityKit'
import { avSession } from '@kit.AVSessionKit'
import { backgroundTaskManager } from '@kit.BackgroundTasksKit'
import { Playback, PlayMode, Transport } from './Transport'

function loopMode(mode: PlayMode): avSession.LoopMode {
  switch (mode) {
    case 'loop': return avSession.LoopMode.LOOP_MODE_LIST
    case 'single': return avSession.LoopMode.LOOP_MODE_SINGLE
    case 'shuffle': return avSession.LoopMode.LOOP_MODE_SHUFFLE
    default: return avSession.LoopMode.LOOP_MODE_SEQUENCE
  }
}

function status(value: Playback): avSession.PlaybackState {
  switch (value.phase) {
    case 'loading': return avSession.PlaybackState.PLAYBACK_STATE_BUFFERING
    case 'playing': return avSession.PlaybackState.PLAYBACK_STATE_PLAY
    case 'paused': return avSession.PlaybackState.PLAYBACK_STATE_PAUSE
    case 'ended': return avSession.PlaybackState.PLAYBACK_STATE_COMPLETED
    case 'failed': return avSession.PlaybackState.PLAYBACK_STATE_ERROR
    default: return avSession.PlaybackState.PLAYBACK_STATE_STOP
  }
}

export class SystemPlayback {
  private readonly context: common.UIAbilityContext
  private readonly controls: Transport
  private readonly report: (limited: boolean) => void
  private session?: avSession.AVSession
  private running = false
  private transferring = false
  private modes = ''

  transfer(active: boolean): void {
    if (this.closed || active === this.transferring) { return }
    this.transferring = active
    this.enqueue(this.pending ?? this.last ??
      { phase: 'idle', mode: 'sequence', index: -1, total: 0, position: 0, duration: 0 })
  }
  private closed = false
  private latest?: Playback
  private last?: Playback
  private lastTime = 0
  private pending?: Playback
  private worker?: Promise<void>
  loadArtwork?: (track: Entry) => Promise<image.PixelMap | undefined>
  private picture?: image.PixelMap
  private artRevision = 0
  private metadata = ''
  private lyric = ''
  private textRevision = 0
  private grace = -1

  constructor(context: common.UIAbilityContext, controls: Transport, report: (limited: boolean) => void) {
    this.context = context
    this.controls = controls
    this.report = report
  }

  private async launch() {
    try {
      return await wantAgent.getWantAgent({
        wants: [{ bundleName: this.context.abilityInfo.bundleName, abilityName: this.context.abilityInfo.name }],
        operationType: wantAgent.OperationType.START_ABILITY, requestCode: 35,
        wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      })
    } catch {
      throw new Error('launch_agent')
    }
  }

  private desktopEnabled = true

  desktopLyrics(enabled: boolean): void {
    this.desktopEnabled = enabled
    if (this.session) { this.applyDesktop(this.session) }
  }

  private async applyDesktop(session: avSession.AVSession): Promise<void> {
    if (deviceInfo.sdkApiVersion < 23 || this.closed || !canIUse('SystemCapability.Multimedia.AVSession.Core')) { return }
    try {
      // The system owns visibility. Do not override the user's status bar preference.
      await session.enableDesktopLyric(this.desktopEnabled)
    } catch {
      // Unsupported desktop lyrics must not disable media controls.
    }
  }

  private async connect(): Promise<avSession.AVSession> {
    if (this.session) { return this.session }
    if (deviceInfo.deviceType === '2in1' && deviceInfo.sdkApiVersion < 23) { throw new Error('session_unavailable') }
    if (canIUse('SystemCapability.Multimedia.AVSession.Core')) {
      let session: avSession.AVSession
      try {
        session = await avSession.createAVSession(this.context, 'MusicEnjoy', 'audio')
      } catch {
        throw new Error('session_create')
      }
      try {
        const valid = (): boolean => !this.closed && this.session === session
        session.on('play', () => { if (valid()) { this.applyDesktop(session); this.controls.play() } })
        session.on('pause', () => { if (valid()) { this.controls.pause() } })
        session.on('stop', () => { if (valid()) { this.controls.stop() } })
        session.on('seek', (ms: number) => { if (valid()) { this.controls.seek(ms) } })
        session.on('playNext', () => { if (valid()) { this.controls.step(1) } })
        session.on('playPrevious', () => { if (valid()) { this.controls.step(-1) } })
        session.on('setLoopMode', (mode: avSession.LoopMode) => {
          if (!valid()) { return }
          switch (mode) {
            case avSession.LoopMode.LOOP_MODE_LIST: this.controls.setMode('loop'); break
            case avSession.LoopMode.LOOP_MODE_SINGLE: this.controls.setMode('single'); break
            case avSession.LoopMode.LOOP_MODE_SHUFFLE: this.controls.setMode('shuffle'); break
            case avSession.LoopMode.LOOP_MODE_SEQUENCE: this.controls.setMode('sequence'); break
          }
        })
        await session.setLaunchAbility(await this.launch())
        await session.activate()
        this.session = session
        this.applyDesktop(session)
        return session
      } catch {
        await session.destroy().catch(() => {})
        throw new Error()
      }
    }
    throw new Error('session_unavailable')
  }

  private async background(active: boolean): Promise<void> {
    const modes: string[] = []
    if (active) { modes.push('audioPlayback') }
    if (this.transferring && !this.closed) { modes.push('dataTransfer') }
    const key = modes.join(',')
    if (key === this.modes) { return }
    try {
      if (!key) {
        await backgroundTaskManager.stopBackgroundRunning(this.context)
      } else if (this.modes) {
        await backgroundTaskManager.updateBackgroundRunning(this.context, modes)
      } else {
        await backgroundTaskManager.startBackgroundRunning(this.context, modes, await this.launch())
      }
    } catch { throw new Error('background_task') }
    this.modes = key
    this.running = active
  }

  private async disconnect(): Promise<void> {
    const session = this.session
    this.session = undefined
    this.metadata = ''
    if (canIUse('SystemCapability.Multimedia.AVSession.Core')) {
      if (session) { await session.destroy().catch(() => {}) }
    }
  }

  private async publish(value: Playback): Promise<void> {
    const track = value.track
    if (!track) { await this.disconnect(); return }
    // Do not take ownership of system media controls on cold restoration.
    if (!this.session && value.phase !== 'playing' && value.phase !== 'loading') { return }
    const session = await this.connect()
    if (this.closed || this.pending) { return }
    const assetId = JSON.stringify([track.provider, track.id, value.index])
    const signature = JSON.stringify([assetId, track.title, track.subtitle, value.duration, this.artRevision, !!this.picture, this.textRevision])
    if (signature !== this.metadata) {
      const metadata: avSession.AVMetadata = {
        assetId, title: track.title, artist: track.subtitle, duration: value.duration
      }
      if (this.picture) { metadata.mediaImage = this.picture }
      if (this.lyric) { metadata.lyric = this.lyric }
      try {
        await session.setAVMetadata(metadata)
      } catch {
        // A rejected image or lyric must not prevent the clock and transport buttons from updating.
        try {
          const basic: avSession.AVMetadata = { assetId, title: track.title, artist: track.subtitle, duration: value.duration }
          if (this.picture && this.lyric) {
            try {
              await session.setAVMetadata({ assetId, title: track.title, artist: track.subtitle, duration: value.duration,
                lyric: this.lyric })
            } catch {
              try {
                await session.setAVMetadata({ assetId, title: track.title, artist: track.subtitle, duration: value.duration,
                  mediaImage: this.picture })
              } catch { await session.setAVMetadata(basic) }
            }
          } else { await session.setAVMetadata(basic) }
        } catch {
          throw new Error('metadata_publish')
        }
      }
      this.metadata = signature
    }
    try {
      await session.setAVPlaybackState({
        state: status(value), speed: 1, loopMode: loopMode(value.mode),
        position: { elapsedTime: Math.round(value.position), updateTime: Date.now() }
      })
    } catch {
      throw new Error('state_publish')
    }
  }

  private async drain(): Promise<void> {
    while (!this.closed && this.pending) {
      const value = this.pending
      this.pending = undefined
      let limited = false
      const active = value.phase === 'playing' || (value.phase === 'loading' && this.running && this.grace !== -1)
      try { await this.background(active) } catch { limited = true }
      if (this.closed || this.pending) { continue }
      try { await this.publish(value) } catch { limited = true }
      if (!this.closed) { this.report(limited) }
    }
  }

  private enqueue(value: Playback): void {
    this.pending = value
    if (this.worker) { return }
    this.worker = this.drain().finally(() => {
      this.worker = undefined
      if (!this.closed && this.pending) { this.enqueue(this.pending) }
    })
  }

  lyrics(value: Playback, lrc: string): void {
    if (this.closed || !value.track || value.track !== this.last?.track || value.phase === 'loading') { return }
    this.lyric = lrc
    this.textRevision++
    this.enqueue(value)
  }

  private async changeArtwork(track?: Entry): Promise<void> {
    const ticket = ++this.artRevision
    const previous = this.picture
    this.picture = undefined
    if (previous) {
      await this.worker
      await previous.release().catch(() => {})
    }
    if (!track || !this.loadArtwork || this.closed || ticket !== this.artRevision) { return }
    try {
      const picture = await this.loadArtwork(track)
      if (!picture) { return }
      if (this.closed || ticket !== this.artRevision || this.last?.track !== track) {
        await picture.release()
        return
      }
      this.picture = picture
      this.enqueue(this.latest ?? this.last)
    } catch { /* Missing artwork must never block transport commands. */ }
  }

  update(value: Playback): void {
    if (this.closed) { return }
    this.latest = value
    const prev = this.last
    if (value.track !== prev?.track || value.phase === 'loading') { this.lyric = ''; this.textRevision++ }
    const now = Date.now()
    // AVSession advances the clock itself. Refresh on a seek or discontinuity, not every PCM tick.
    if (prev && prev.phase === 'playing' && value.phase === 'playing' && prev.track === value.track &&
      prev.mode === value.mode && prev.duration === value.duration && now - this.lastTime < 5000 &&
      Math.abs(value.position - prev.position - (now - this.lastTime)) < 500) { return }
    this.last = value
    if (value.track !== prev?.track || (['loading', 'playing'].includes(value.phase) && prev?.phase === 'paused' && !this.session)) {
      this.changeArtwork(value.phase === 'paused' && !this.session ? undefined : value.track)
    }
    this.lastTime = now
    clearTimeout(this.grace)
    this.grace = -1
    if (value.phase === 'loading' && (this.running || prev?.phase === 'playing')) {
      this.grace = setTimeout(() => {
        this.grace = -1
        if (!this.closed && this.last === value) { this.enqueue(value) }
      }, 10000)
    }
    this.enqueue(value)
  }

  async close(): Promise<void> {
    this.closed = true
    clearTimeout(this.grace)
    this.pending = undefined
    this.latest = undefined
    await this.worker
    await this.changeArtwork()
    await this.background(false).catch(() => {})
    await this.disconnect()
  }
}
