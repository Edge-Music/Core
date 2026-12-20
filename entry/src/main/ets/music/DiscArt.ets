import { AnimatorResult } from '@kit.ArkUI'
import { CoverArt } from './CoverArt'

@ComponentV2
export struct DiscArt {
  @Param url: string = ''
  @Param spinning: boolean = false
  @Param sample: boolean = false
  @Event picked: (url: string, css: string) => void = () => {}
  @Local angle: number = 0
  private motor?: AnimatorResult
  private visible: boolean = false
  private running: boolean = false

  @Monitor('spinning')
  sync(): void {
    const active = this.visible && this.spinning
    if (active === this.running) { return }
    if (!this.motor) {
      this.motor = this.getUIContext().createAnimator({
        duration: 30000, easing: 'linear', delay: 0, fill: 'forwards', direction: 'normal',
        iterations: -1, begin: 0, end: 360
      })
      this.motor.onFrame = (value: number) => { this.angle = value }
    }
    if (active) { this.motor.play() } else { this.motor.pause() }
    this.running = active
  }

  aboutToDisappear(): void {
    this.visible = false
    this.running = false
    this.motor?.cancel()
    this.motor = undefined
  }

  build() {
    Stack() {
      CoverArt({ url: this.url, large: true, radius: 0, sample: this.sample,
        picked: (url: string, css: string) => this.picked(url, css) })
    }.width('65%').aspectRatio(1).borderRadius('50%').clip(true)
    .rotate({ angle: this.angle })
    .onVisibleAreaChange([0], (visible: boolean) => { this.visible = visible; this.sync() })
  }
}
