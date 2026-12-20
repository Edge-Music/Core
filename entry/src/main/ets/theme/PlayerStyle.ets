import { preferences } from '@kit.ArkData'
import { common } from '@kit.AbilityKit'

@ObservedV2
export class PlayerStyle {
  @Trace visual: string = 'bars'
  @Trace intensity: number = 75
  @Trace autoHide: boolean = true
  @Trace hideSeconds: number = 4
  @Trace dimSeconds: number = 12
  @Trace clockLyric: boolean = true
  @Trace clockArtist: boolean = true
  @Trace clockMeter: boolean = false
  @Trace clockOnly: boolean = false
  @Trace rack: string = 'disc'
  @Trace neighbors: boolean = true
  @Trace roundness: number = 24
  @Trace blur: number = 78
  @Trace opacity: number = 16
  @Trace reduceMotion: boolean = false
  @Trace haptic: boolean = false
  @Trace fadeAudio: boolean = false
  @Trace mixAudio: boolean = false
  @Trace systemLyrics: boolean = true
  @Trace autoPip: boolean = false
  @Trace moveLines: boolean = true
  @Trace softDense: boolean = true
  @Trace desk: string = 'art'
  @Trace floatSize: number = 18
  @Trace floatDetail: boolean = true
  @Trace floatSimple: boolean = false
  @Trace floatOpacity: number = 84
  @Trace playerLeft: boolean = false
  @Trace split: number = 0.42
  @Trace size: number = 23
  @Trace gap: number = 60
  @Trace stiffness: number = 200
  @Trace damping: number = 15
  @Trace mass: number = 0.3
  @Trace sweep: boolean = true
  @Trace still: boolean = false
  @Trace centered: boolean = false
  @Trace secondary: number = 1
  @Trace particles: boolean = true
  @Trace particleCount: number = 48
  @Trace record: boolean = false
  @Trace dim: boolean = true
  @Trace clockSize: number = 96
  @Trace failed: boolean = false
  private springChosen = false
  private store?: preferences.Preferences

  start(context: common.Context): void {
    try {
      const db = preferences.getPreferencesSync(context, { name: 'player_style_v1' })
      this.store = db
      let previous: preferences.Preferences | undefined = undefined
      try { previous = preferences.getPreferencesSync(context, { name: 'SP_HARMONY_UTILS_PREFERENCES' }) } catch {}
      const old = (key: string, fallback: string): string => {
        try { return String(previous?.getSync('user_preference_' + key, fallback) ?? fallback) } catch { return fallback }
      }
      const visual = String(db.getSync('visual', 'bars'))
      this.visual = ['bars','wave','ring','stars','plain'].includes(visual) ? visual : 'bars'
      const intensity = Number(db.getSync('intensity', 75))
      this.intensity = intensity >= 10 && intensity <= 100 ? intensity : 75
      this.autoHide = db.getSync('autoHide', true) === true
      const hideSeconds = Number(db.getSync('hideSeconds', 4))
      this.hideSeconds = hideSeconds >= 2 && hideSeconds <= 12 ? hideSeconds : 4
      const dimSeconds = Number(db.getSync('dimSeconds', 12))
      this.dimSeconds = dimSeconds >= 5 && dimSeconds <= 60 ? dimSeconds : 12
      this.clockLyric = db.getSync('clockLyric', true) === true
      this.clockArtist = db.getSync('clockArtist', true) === true
      this.clockMeter = db.getSync('clockMeter', false) === true
      this.clockOnly = db.getSync('clockOnly', false) === true
      const rack = String(db.getSync('rack', 'disc'))
      this.rack = ['disc', 'cover', 'grid', 'off'].includes(rack) ? rack : 'disc'
      this.neighbors = db.getSync('neighbors', true) === true
      const roundness = Number(db.getSync('roundness', 24))
      this.roundness = roundness >= 0 && roundness <= 64 ? roundness : 24
      const blur = Number(db.getSync('blur', 78))
      this.blur = blur >= 0 && blur <= 120 ? blur : 78
      const opacity = Number(db.getSync('opacity', 16))
      this.opacity = opacity >= 0 && opacity <= 50 ? opacity : 16
      this.reduceMotion = db.getSync('reduceMotion', false) === true
      this.haptic = db.getSync('haptic', false) === true
      this.fadeAudio = db.getSync('fadeAudio', old('fade_in_out', '0') === '1') === true
      this.mixAudio = db.getSync('mixAudio', old('playing_mix', '0') === '1') === true
      this.systemLyrics = db.getSync('systemLyrics', true) === true
      this.autoPip = db.getSync('autoPip', old('Lyic_desktop', '0') === '1') === true
      this.moveLines = db.getSync('moveLines', true) === true
      this.softDense = db.getSync('softDense', true) === true
      const preset = old('Playing_HorizontalMode_index', '0')
      const layout = String(db.getSync('desk', preset === '2' ? 'clock' : preset === '1' ? 'player' : 'art'))
      this.desk = ['art', 'player', 'clock', 'plain'].includes(layout) ? layout : 'art'
      this.floatDetail = db.getSync('floatDetail', true) === true
      this.floatSimple = db.getSync('floatSimple', false) === true
      this.floatSize = Math.max(14, Math.min(28, Number(db.getSync('floatSize', 18)) || 18))
      this.floatOpacity = Math.max(35, Math.min(100, Number(db.getSync('floatOpacity', 84)) || 84))
      this.playerLeft = db.getSync('playerLeft', false) === true
      const split = Number(db.getSync('split', 0.42))
      this.split = split >= 0.3 && split <= 0.65 ? split : 0.42
      const size = Number(db.getSync('size', 23))
      this.springChosen = db.getSync('springChosen', false) === true
      const stiffness = Number(db.getSync('stiffness', 200))
      const damping = Number(db.getSync('damping', 15))
      const mass = Number(db.getSync('mass', 0.3))
      this.stiffness = stiffness >= 100 && stiffness <= 320 ? stiffness : 200
      this.damping = damping >= 8 && damping <= 30 ? damping : 15
      this.mass = mass >= 0.2 && mass <= 0.5 ? mass : 0.3
      const gap = Number(db.getSync('gap', 60))
      this.gap = [35, 60, 85].includes(gap) ? gap : 60
      this.sweep = db.getSync('lyricSweep', true) === true
      this.still = db.getSync('still', false) === true
      const secondary = Number(db.getSync('secondary', 1))
      const clock = Number(db.getSync('clock', 96))
      this.size = [19, 23, 28].includes(size) ? size : 23
      this.secondary = [0, 1, 2].includes(secondary) ? secondary : 1
      this.clockSize = [72, 96, 128].includes(clock) ? clock : 96
      this.centered = db.getSync('center', false) === true
      this.particles = db.getSync('particles', true) === true
      const count = Number(db.getSync('particleCount', 48))
      this.particleCount = Number.isInteger(count) && count >= 16 && count <= 96 ? count : 48
      this.record = db.getSync('disc', false) === true
      this.dim = db.getSync('dim', old('v3_saver_dim', '1') !== '0') === true
    } catch { this.failed = true }
  }

  springPreset(): string {
    if (this.mass === 0.4 && this.stiffness === 140 && this.damping === 20) { return 'smooth' }
    if (this.mass === 0.22 && this.stiffness === 280 && this.damping === 12) { return 'snappy' }
    if (this.mass === 0.3 && this.stiffness === 200 && this.damping === 15) { return 'default' }
    return 'custom'
  }

  async saveSpring(): Promise<void> {
    this.springChosen = true
    await this.save()
  }

  async importSpring(mass: number, stiffness: number, damping: number): Promise<void> {
    if (this.springChosen) { return }
    this.mass = mass
    this.stiffness = stiffness
    this.damping = damping
    await this.saveSpring()
    if (this.failed) {
      this.springChosen = false
      throw new Error('spring_import')
    }
  }

  spring(preset: string): void {
    this.springChosen = true
    this.mass = preset === 'smooth' ? 0.4 : preset === 'snappy' ? 0.22 : 0.3
    this.stiffness = preset === 'smooth' ? 140 : preset === 'snappy' ? 280 : 200
    this.damping = preset === 'smooth' ? 20 : preset === 'snappy' ? 12 : 15
  }

  resetLyrics(): void {
    this.spring('default')
    this.size = 23
    this.gap = 60
    this.sweep = true
    this.still = false
    this.centered = false
    this.save()
  }

  resetVisual(): void {
    this.moveLines = true
    this.softDense = true
    this.visual = 'bars'
    this.intensity = 75
    this.save()
  }

  resetClock(): void {
    this.autoHide = true
    this.hideSeconds = 4
    this.dimSeconds = 12
    this.clockLyric = true
    this.clockArtist = true
    this.clockMeter = false
    this.clockOnly = false
    this.dim = true
    this.clockSize = 96
    this.save()
  }

  resetArtwork(): void {
    this.playerLeft = false
    this.split = 0.42
    this.rack = 'disc'
    this.neighbors = true
    this.roundness = 24
    this.blur = 78
    this.opacity = 16
    this.reduceMotion = false
    this.haptic = false
    this.particles = true
    this.particleCount = 48
    this.record = false
    this.save()
  }

  reset(): void {
    this.fadeAudio = false
    this.mixAudio = false
    this.autoPip = false
    this.moveLines = true
    this.softDense = true
    this.desk = 'art'
    this.floatSize = 18
    this.floatSimple = false
    this.floatDetail = true
    this.floatOpacity = 84
    this.visual = 'bars'
    this.intensity = 75
    this.autoHide = true
    this.hideSeconds = 4
    this.dimSeconds = 12
    this.clockLyric = true
    this.clockArtist = true
    this.clockMeter = false
    this.clockOnly = false
    this.rack = 'disc'
    this.neighbors = true
    this.roundness = 24
    this.blur = 78
    this.opacity = 16
    this.reduceMotion = false
    this.haptic = false
    this.playerLeft = false
    this.split = 0.42
    this.secondary = 1
    this.particles = true
    this.particleCount = 48
    this.record = false
    this.dim = true
    this.clockSize = 96
    this.resetLyrics()
  }

  async save(): Promise<void> {
    try {
      const db = this.store
      if (!db) { throw new Error() }
      db.putSync('visual', this.visual)
      db.putSync('intensity', this.intensity)
      db.putSync('autoHide', this.autoHide)
      db.putSync('hideSeconds', this.hideSeconds)
      db.putSync('dimSeconds', this.dimSeconds)
      db.putSync('clockLyric', this.clockLyric)
      db.putSync('clockArtist', this.clockArtist)
      db.putSync('clockMeter', this.clockMeter)
      db.putSync('clockOnly', this.clockOnly)
      db.putSync('rack', this.rack)
      db.putSync('neighbors', this.neighbors)
      db.putSync('roundness', this.roundness)
      db.putSync('blur', this.blur)
      db.putSync('opacity', this.opacity)
      db.putSync('reduceMotion', this.reduceMotion)
      db.putSync('haptic', this.haptic)
      db.putSync('fadeAudio', this.fadeAudio)
      db.putSync('mixAudio', this.mixAudio)
      db.putSync('systemLyrics', this.systemLyrics)
      db.putSync('autoPip', this.autoPip)
      db.putSync('moveLines', this.moveLines)
      db.putSync('softDense', this.softDense)
      db.putSync('desk', this.desk)
      db.putSync('floatSize', this.floatSize)
      db.putSync('floatDetail', this.floatDetail)
      db.putSync('floatSimple', this.floatSimple)
      db.putSync('floatOpacity', this.floatOpacity)
      db.putSync('playerLeft', this.playerLeft)
      db.putSync('split', this.split)
      db.putSync('size', this.size)
      db.putSync('springChosen', this.springChosen)
      db.putSync('mass', this.mass)
      db.putSync('stiffness', this.stiffness)
      db.putSync('damping', this.damping)
      db.putSync('gap', this.gap)
      db.putSync('lyricSweep', this.sweep)
      db.putSync('still', this.still)
      db.putSync('secondary', this.secondary)
      db.putSync('clock', this.clockSize)
      db.putSync('center', this.centered)
      db.putSync('particles', this.particles)
      db.putSync('particleCount', this.particleCount)
      db.putSync('disc', this.record)
      db.putSync('dim', this.dim)
      await db.flush()
      this.failed = false
    } catch { this.failed = true }
  }
}
