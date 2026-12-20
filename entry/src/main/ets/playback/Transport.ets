import { Entry, Provider } from '../music/Catalog'

export type PlayMode = 'sequence' | 'loop' | 'single' | 'shuffle'

export type Phase = 'idle' | 'loading' | 'playing' | 'paused' | 'ended' | 'failed'

export interface Playback {
  phase: Phase
  mode: PlayMode
  track?: Entry
  index: number
  total: number
  position: number
  duration: number
}

export interface Signals {
  progress: (position: number, duration: number) => void
  ended: () => void
  interrupted: (temporary?: boolean) => void
  focusReturned: () => void
  focusLost: () => void
  failed: () => void
}

export interface Output {
  start(address: string, events: Signals): Promise<void>
  cancelPreparation(): void
  close(): Promise<void>
  pause(smooth?: boolean): Promise<void>
  resume(): Promise<void>
  seek(position: number): Promise<void>
}

export function emptyPlayback(): Playback {
  return { phase: 'idle', mode: 'sequence', index: -1, total: 0, position: 0, duration: 0 }
}

// URL resolution is concurrent. Native start, seek, pause and release always run in order.
export class Transport {
  onListening?: (track: Entry, delta: number, ticket: number, duration: number) => void
  private seeking = -1
  private readonly output: Output
  private readonly resolve: (track: Entry) => Promise<string>
  private readonly render: (value: Playback) => void
  private queue: Entry[] = []
  private order: number[] = []
  private singleNext = false
  private state = emptyPlayback()
  private generation = 0
  queueRevision = 0
  radioMode = ''
  private detached = false
  private focusPaused = false
  private allowResume = false

  set resumeAfterInterrupt(enabled: boolean) {
    this.allowResume = enabled
    if (!enabled) { this.focusPaused = false }
  }

  get resumeAfterInterrupt(): boolean { return this.allowResume }
  private serial: Promise<void> = Promise.resolve()

  constructor(output: Output, resolve: (track: Entry) => Promise<string>, render: (value: Playback) => void) {
    this.output = output
    this.resolve = resolve
    this.render = render
  }

  private update(phase: Phase, position: number = this.state.position, duration: number = this.state.duration): void {
    this.state = { phase, mode: this.state.mode, track: this.state.track, index: this.state.index, total: this.queue.length, position, duration }
    this.render(this.state)
  }

  private run(ticket: number, action: () => Promise<void>): Promise<void> {
    this.serial = this.serial.then(async () => {
      if (ticket !== this.generation) { return }
      try {
        await action()
      } catch {
        this.fail(ticket)
      }
    })
    return this.serial
  }

  private release(): void {
    this.generation++
    this.focusPaused = false
    this.output.cancelPreparation()
    this.serial = this.serial.then(() => this.output.close()).catch(() => {})
  }

  private fail(ticket: number): void {
    if (ticket !== this.generation) { return }
    this.release()
    this.update('failed')
  }

  contains(provider: Provider): boolean {
    return this.queue.some(track => track.provider === provider)
  }

  clear(): void {
    this.release()
    this.queueRevision++
    this.radioMode = ''
    this.queue = []
    this.order = []
    const mode = this.state.mode
    this.state = emptyPlayback()
    this.state.mode = mode
    this.render(this.state)
  }

  async shutdown(): Promise<void> {
    this.release()
    await this.serial
  }

  async receive(track: Entry, mode: PlayMode, position: number, playing: boolean): Promise<void> {
    if (playing) {
      this.setMode(mode)
      await this.select([track], 0, position)
      return
    }
    this.release()
    this.queueRevision++
    this.radioMode = ''
    this.queue = [track]
    this.order = [0]
    this.detached = true
    this.state = { phase: 'paused', mode, track, position, duration: track.duration, index: 0, total: 1 }
    this.render(this.state)
  }

  restore(queue: Entry[], index: number, mode: PlayMode, position: number, order: number[], radio: string = ''): void {
    if (this.generation !== 0 || this.queue.length || !queue[index]) { return }
    this.queue = queue.slice()
    this.radioMode = radio
    this.detached = true
    const track = queue[index]
    this.state = { phase: 'paused', track, mode, index, total: queue.length, position, duration: track.duration }
    if (mode === 'shuffle') {
      if (order.length === queue.length && new Set(order).size === queue.length &&
        order.every(i => Number.isInteger(i) && i >= 0 && i < queue.length)) {
        this.order = order.slice()
      } else { this.shuffle() }
    }
    this.render(this.state)
  }

  shuffleOrder(): number[] {
    return this.state.mode === 'shuffle' ? this.order.slice() : []
  }

  entries(): Entry[] {
    return this.queue.slice()
  }

  playNext(song: Entry): boolean {
    if (song.kind !== 'songs' || !song.playable) { return false }
    const current = this.state.index
    if (!this.queue[current]) { this.select([song], 0); return true }
    const found = this.queue.findIndex(row => row.provider === song.provider && row.owner === song.owner && row.id === song.id)
    if (found === current) { return false }
    // Reorder indices first, so a shuffled queue retains its remaining playback order.
    const ids = this.queue.map((_, index: number) => index).filter(index => index !== found)
    const at = ids.indexOf(current)
    ids.splice(at + 1, 0, found)
    if (this.state.mode === 'shuffle') {
      const remap = new Map<number, number>()
      ids.forEach((old: number, index: number) => { remap.set(old, index) })
      const order = this.order.filter(index => index !== found)
      order.splice(order.indexOf(current) + 1, 0, found)
      this.order = order.map(index => remap.get(index) ?? index)
    }
    this.queue = ids.map(index => index === found ? song : this.queue[index])
    this.state = { phase: this.state.phase, mode: this.state.mode, track: this.state.track, index: at,
      total: this.queue.length, position: this.state.position, duration: this.state.duration }
    this.radioMode = ''
    this.singleNext = this.state.mode === 'single'
    this.queueRevision++
    this.render(this.state)
    return true
  }

  radioRemaining(): number {
    if (!this.radioMode || this.state.mode === 'single') { return Number.MAX_SAFE_INTEGER }
    const index = this.state.mode === 'shuffle' ? this.order.indexOf(this.state.index) : this.state.index
    return this.queue.length - index - 1
  }

  extendRadio(revision: number, songs: Entry[]): boolean {
    if (revision !== this.queueRevision || this.state.phase !== 'playing' || this.radioRemaining() >= 5 ||
      !songs.length) { return false }
    for (const song of songs) {
      if (this.state.mode === 'shuffle') { this.order.push(this.queue.length) }
      this.queue.push(song)
    }
    this.queueRevision++
    this.update(this.state.phase)
    return true
  }

  private shuffle(): void {
    this.order = this.queue.map((_, index: number) => index).filter(index => index !== this.state.index)
    for (let i = this.order.length - 1; i > 0; i--) {
      const pick = Math.floor(Math.random() * (i + 1))
      const temporary = this.order[i]
      this.order[i] = this.order[pick]
      this.order[pick] = temporary
    }
    this.order.unshift(this.state.index)
  }

  setMode(mode: PlayMode): void {
    if (this.state.mode === mode) { return }
    this.singleNext = false
    if (mode === 'shuffle' && this.queue.length) {
      this.shuffle()
      this.queueRevision++
    }
    this.state = { mode, track: this.state.track, phase: this.state.phase, index: this.state.index,
      total: this.state.total, position: this.state.position, duration: this.state.duration }
    this.render(this.state)
  }

  jump(index: number): void {
    this.select(this.queue, index)
  }

  async select(queue: Entry[], index: number, startAt: number = 0, radioMode: string = ''): Promise<void> {
    const track = queue[index]
    if (!track || !track.playable || track.kind !== 'songs') { return }
    this.release()
    const ticket = this.generation
    this.detached = false
    this.singleNext = false
    const replaced = queue !== this.queue
    if (replaced) { this.radioMode = radioMode; this.queue = queue.slice(); this.queueRevision++ }
    this.state = { phase: 'loading', mode: this.state.mode, track, index, total: queue.length, position: startAt, duration: track.duration }
    if (replaced && this.state.mode === 'shuffle') { this.shuffle() }
    this.render(this.state)
    try {
      const address = await this.resolve(track)
      if (ticket !== this.generation) { return }
      const events: Signals = {
        progress: (position: number, duration: number) => {
          if (ticket === this.generation && this.state.phase === 'playing' && this.seeking !== ticket) {
            const delta = position - this.state.position
            if (delta > 0 && delta <= 1500) {
              this.onListening?.(track, delta, ticket, duration > 0 ? duration : track.duration)
            }
            this.update('playing', position, duration > 0 ? duration : track.duration)
          }
        },
        ended: () => {
          if (ticket !== this.generation || this.state.phase !== 'playing') { return }
          if (this.state.mode === 'single' && !this.singleNext) {
            this.jump(this.state.index)
          } else if (this.state.mode !== 'sequence' || this.state.index + 1 < this.queue.length) {
            this.step(1)
          } else {
            this.release()
            this.update('ended', this.state.duration)
          }
        },
        interrupted: (temporary: boolean = false) => {
          if (ticket !== this.generation) { return }
          this.focusPaused = temporary && this.resumeAfterInterrupt && this.state.phase === 'playing'
          this.pauseRenderer()
        },
        focusLost: () => {
          if (ticket !== this.generation) { return }
          this.release()
          this.detached = true
          this.update('paused')
        },
        focusReturned: () => {
          if (ticket !== this.generation || !this.focusPaused || !this.resumeAfterInterrupt) { return }
          this.focusPaused = false
          this.resumeRenderer()
        },
        failed: () => this.fail(ticket)
      }
      await this.run(ticket, async () => {
        await this.output.start(address, events)
        if (ticket === this.generation && startAt > 0) { await this.output.seek(startAt) }
        if (ticket === this.generation) { this.update('playing') }
      })
    } catch {
      this.fail(ticket)
    }
  }

  private target(delta: number): number {
    const size = this.queue.length
    if (!size) { return -1 }
    const cursor = this.state.mode === 'shuffle' ? this.order.indexOf(this.state.index) : this.state.index
    const next = cursor + delta
    if (this.state.mode === 'sequence' && (next < 0 || next >= size)) { return -1 }
    const wrapped = (next % size + size) % size
    return this.state.mode === 'shuffle' ? this.order[wrapped] : wrapped
  }

  neighbor(delta: number): Entry | undefined {
    const index = this.target(delta)
    return index === this.state.index ? undefined : this.queue[index]
  }

  step(delta: number): void {
    const index = this.target(delta)
    if (index >= 0) { this.jump(index) }
  }

  stop(): void {
    if (!this.state.track) { return }
    this.release()
    this.detached = true
    this.update('paused', 0)
  }

  pause(): void {
    this.focusPaused = false
    if (this.state.phase === 'loading') {
      this.release()
      this.detached = true
      this.update('paused')
      return
    }
    this.pauseRenderer(true)
  }

  private pauseRenderer(smooth: boolean = false): void {
    const ticket = this.generation
    this.run(ticket, async () => {
      if (this.state.phase !== 'playing') { return }
      await this.output.pause(smooth)
      if (ticket === this.generation) { this.update('paused') }
    })
  }

  private resumeRenderer(): void {
    const ticket = this.generation
    this.run(ticket, async () => {
      if (this.state.phase !== 'paused' || this.detached) { return }
      await this.output.resume()
      if (ticket === this.generation) { this.update('playing') }
    })
  }

  play(): void {
    this.focusPaused = false
    if (this.state.phase === 'paused' && this.detached) {
      this.select(this.queue, this.state.index, this.state.position)
    } else if (this.state.phase === 'paused') {
      this.resumeRenderer()
    } else if (this.state.phase === 'failed' || this.state.phase === 'ended') {
      this.jump(this.state.index)
    }
  }

  toggle(): void {
    if (this.state.phase === 'playing' || this.state.phase === 'loading') { this.pause() } else { this.play() }
  }

  seek(position: number): void {
    if (!Number.isFinite(position) || this.state.duration <= 0 ||
      (this.state.phase !== 'playing' && this.state.phase !== 'paused')) { return }
    const ticket = this.generation
    const target = Math.round(Math.max(0, Math.min(position, this.state.duration)))
    if (this.detached) { this.update('paused', target); return }
    this.run(ticket, async () => {
      this.seeking = ticket
      try { await this.output.seek(target) } finally { this.seeking = -1 }
      if (ticket === this.generation) { this.update(this.state.phase, target) }
    })
  }
}
