import { SparkUI } from '@ospark/sparkui'
import { MusicModel } from './MusicModel'

@ComponentV2
export struct Spectrum {
  @Param @Require model: MusicModel
  @Param mini: boolean = false
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true))
  private ready: boolean = false
  private timer: number = -1
  private phase: number = 0

  aboutToDisappear(): void {
    this.ready = false
    this.sync()
  }

  @Computed
  get live(): boolean {
    return this.model.foreground && this.model.playback.phase === 'playing' && !this.model.style.reduceMotion
  }

  @Computed
  get visual(): string { return this.model.style.visual }

  @Monitor('live', 'visual')
  sync(): void {
    const running = this.ready && this.live
    if (running && this.timer === -1) {
      this.model.dynamics.subscribe(this.getUniqueId(), true)
      this.timer = setInterval(() => this.paint(true), this.mini ? 100 : 50)
    } else if (!running && this.timer !== -1) {
      clearInterval(this.timer)
      this.timer = -1
      this.model.dynamics.subscribe(this.getUniqueId(), false)
    }
    if (this.ready && !running) { this.paint(false) }
  }

  private paint(live: boolean): void {
    const c = this.ctx
    const w = c.width
    const h = c.height
    if (!this.ready || w <= 0 || h <= 0) { return }
    const mode = this.mini ? 'bars' : this.model.style.visual
    const meter = this.model.dynamics
    const gain = this.model.style.intensity / 75
    const beat = live ? Math.min(1, meter.tick() * gain) : 0
    const low = live ? Math.min(1, meter.bands[0] * gain) : 0
    const mid = live ? Math.min(1, meter.bands[1] * gain) : 0
    const high = live ? Math.min(1, meter.bands[2] * gain) : 0
    if (live) { this.phase += 0.045 + beat * 0.08 }
    c.clearRect(0, 0, w, h)
    c.fillStyle = SparkUI.theme.colors.primary
    c.strokeStyle = SparkUI.theme.colors.primary
    c.lineCap = 'round'
    if (mode === 'wave') {
      for (let band = 0; band < 3; band++) {
        c.globalAlpha = 0.9 - band * 0.21
        c.lineWidth = 3 - band * 0.55
        c.beginPath()
        for (let x = 0; x <= w; x += 2) {
          const u = x / w
          const a = this.phase + band * 0.9
          const v = (0.08 + low * 0.39) * Math.sin(10 * u + a) + mid * 0.32 * Math.sin(23 * u - a) +
            high * 0.18 * Math.cos(44 * u + a)
          const y = h * (0.5 + v * Math.sin(Math.PI * u) * 0.49)
          if (x === 0) { c.moveTo(x, y) } else { c.lineTo(x, y) }
        }
        c.stroke()
      }
    } else if (mode === 'stars') {
      for (let i = 0; i < this.model.style.particleCount; i++) {
        const u = (i * 0.618 + this.phase * 0.001) % 1
        const t = (i * 0.3827 + this.phase * (0.026 + i % 5 * 0.006)) % 1
        const amplitude = i % 3 === 0 ? low : i % 3 === 1 ? mid : high
        c.globalAlpha = Math.sin(Math.PI * t) * (0.5 + 0.5 * amplitude)
        c.beginPath()
        c.arc(w * u + 7 * Math.sin(i + this.phase), h * (1 - t), 1 + amplitude * 3 + beat, 0, Math.PI * 2)
        c.fill()
      }
    } else {
      const ring = mode === 'ring'
      const count = this.mini ? 13 : ring ? 72 : 41
      const radius = Math.min(w, h) * 0.32
      c.lineWidth = ring ? 3 : Math.min(9, w / count * 0.6)
      for (let i = 0; i < count; i++) {
        const x = Math.abs(i / (count - 1) - 0.5) * 4
        const strength = x < 1 ? low * (1 - x) + mid * x : mid * (2 - x) + high * (x - 1)
        const level = strength * (0.8 + 0.2 * Math.sin(i * 1.35 + this.phase))
        c.globalAlpha = 0.6 + level * 0.4
        c.beginPath()
        if (ring) {
          const a = i * Math.PI * 2 / count
          const outer = radius + 2 + radius * 0.39 * level
          c.moveTo(w / 2 + Math.cos(a) * radius, h / 2 + Math.sin(a) * radius)
          c.lineTo(w / 2 + Math.cos(a) * outer, h / 2 + Math.sin(a) * outer)
        } else {
          const pos = (i + 0.5) * w / count
          const half = Math.max(0.5, level * h * 0.43)
          c.moveTo(pos, h / 2 - half)
          c.lineTo(pos, h / 2 + half)
        }
        c.stroke()
      }
    }
    c.globalAlpha = 1
  }

  build() {
    Stack() {
      if (!this.mini && this.model.style.visual === 'ring' && this.model.offline.coverFor(this.model.playback.track, 320)) {
        Image(this.model.offline.coverFor(this.model.playback.track, 320)).height('55%').aspectRatio(1)
          .objectFit(ImageFit.Cover).borderRadius('50%')
      }
      Canvas(this.ctx).width('100%').height('100%').onReady(() => { this.ready = true; this.sync() })
    }.width('100%').height('100%').accessibilityLevel('no').hitTestBehavior(HitTestMode.None)
  }
}
