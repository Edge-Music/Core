import { AnimatorResult } from '@kit.ArkUI'
import { text } from '@kit.ArkGraphics2D'
import { SparkColor, SparkUI } from '@ospark/sparkui'
import { MusicModel } from './MusicModel'
import { LineCue, WordCue } from './Lyrics'
import { distribute, projectedPosition, SweepBox, sweepFraction, wordEnd } from './SweepTiming'

@ComponentV2
export struct WordSweep {
  @Param @Require model: MusicModel
  @Param @Require cue: LineCue
  @Local private lineHeight: number = 1
  private controller: TextController = new TextController()
  private canvas: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true))
  private frames?: AnimatorResult
  private boxes: SweepBox[] = []
  private ready: boolean = false
  private visible: boolean = false
  private running: boolean = false
  private measureTimer: number = -1
  private lastSample: number = -1
  private drawn: number = -1

  @Computed
  get content(): string {
    return this.cue.words.map((word: WordCue) => word.text).join('')
  }

  @Computed
  get primary(): string { return SparkUI.theme.colors.primary }

  @Computed
  get typography(): string { return this.model.style.size + ':' + this.model.style.centered }

  @Monitor('cue', 'typography', 'primary')
  relayout(): void {
    clearTimeout(this.measureTimer)
    this.boxes = []
    this.drawn = -1
    if (!this.ready) { return }
    this.measureTimer = setTimeout(() => this.measure(), 16)
  }

  private measure(): void {
    if (!this.ready) { return }
    const ui = this.getUIContext()
    const boxes: SweepBox[] = []
    try {
      const layout = this.controller.getLayoutManager()
      let offset = 0
      for (let i = 0; i < this.cue.words.length; i++) {
        const word = this.cue.words[i]
        const limit = offset + word.text.length
        const rects = layout.getRectsForRange({ start: offset, end: limit },
          text.RectWidthStyle.TIGHT, text.RectHeightStyle.MAX)
        offset = limit
        const parts: SweepBox[] = []
        for (const part of rects) {
          const rect = part.rect
          const width = ui.px2vp(rect.right - rect.left)
          if (width <= 0) { continue }
          parts.push({ x: ui.px2vp(rect.left), y: ui.px2vp(rect.top), width,
            height: ui.px2vp(rect.bottom - rect.top), rtl: part.direction === text.TextDirection.RTL,
            start: 0, end: 0 })
        }
        distribute(parts, word.start, wordEnd(this.cue, i))
        for (const part of parts) { boxes.push(part) }
      }
    } catch { /* The text node may have left the visible list during layout. */ }
    this.boxes = boxes
    this.drawn = -1
    this.sync()
  }

  @Monitor('model.playback', 'model.foreground')
  sync(): void {
    const playback = this.model.playback
    const active = this.ready && this.visible && this.model.foreground && playback.phase === 'playing'
    if (active !== this.running) {
      if (active) {
        if (!this.frames) {
          this.frames = this.getUIContext().createAnimator({ duration: 1000, easing: 'linear',
            delay: 0, fill: 'forwards', direction: 'normal', iterations: -1, begin: 0, end: 1 })
          this.frames.onFrame = () => this.draw()
        }
        this.frames.play()
      } else { this.frames?.pause() }
      this.running = active
    }
    if (this.lastSample !== playback.position) {
      if (playback.position < this.lastSample || playback.position - this.lastSample > 500) { this.drawn = -1 }
      this.lastSample = playback.position
    }
    this.draw()
  }

  private draw(): void {
    if (!this.ready || !this.boxes.length) { return }
    const c = this.canvas
    const sample = this.model.playback.position
    let position = projectedPosition(sample, Date.now() - this.model.playbackAt, this.running)
    if (position < this.drawn && this.drawn - position <= 300) { position = this.drawn }
    if (position === this.drawn) { return }
    this.drawn = position
    c.clearRect(0, 0, c.width, c.height)
    const color = this.primary
    for (const box of this.boxes) {
      const fraction = sweepFraction(box, position)
      if (fraction <= 0) { continue }
      if (fraction >= 1) {
        c.fillStyle = color
      } else {
        const feather = Math.min(12, box.width * 0.45)
        const front = (box.width + feather) * fraction
        const edge = box.rtl ? box.x + box.width - front : box.x + front
        const gradient = c.createLinearGradient(edge + (box.rtl ? feather : -feather), 0, edge, 0)
        gradient.addColorStop(0, color)
        gradient.addColorStop(1, SparkColor.alpha(color, 0))
        c.fillStyle = gradient
      }
      c.fillRect(box.x, box.y, box.width, box.height)
    }
  }

  aboutToDisappear(): void {
    this.ready = false
    this.running = false
    clearTimeout(this.measureTimer)
    this.frames?.cancel()
    this.frames = undefined
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Text(this.content, { controller: this.controller })
        .textAlign(this.model.style.centered ? TextAlign.Center : TextAlign.Start)
        .fontSize(this.model.style.size).fontWeight(FontWeight.Bold).fontColor($r('app.color.muted'))
        .width('100%').onSizeChange((_, size) => { this.lineHeight = Number(size.height); this.relayout() })
      Canvas(this.canvas).width('100%').height(this.lineHeight)
        .blendMode(BlendMode.SRC_ATOP, BlendApplyType.OFFSCREEN)
        .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
        .onReady(() => { this.ready = true; this.relayout() })
    }.width('100%').blendMode(BlendMode.SRC_OVER, BlendApplyType.OFFSCREEN)
    .onVisibleAreaChange([0], (visible: boolean) => { this.visible = visible; this.sync() })
  }
}
