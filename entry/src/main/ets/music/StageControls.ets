import { PlayerStyle } from '../theme/PlayerStyle'

@ObservedV2
export class StageControls {
  @Trace visible: boolean = true
  @Trace dimmed: boolean = false
  @Trace customizing: boolean = false
  private hideTimer: number = -1
  private dimTimer: number = -1
  private active: boolean = false
  private clock: boolean = false

  private cancel(): void {
    clearTimeout(this.hideTimer)
    clearTimeout(this.dimTimer)
  }

  start(style: PlayerStyle, clock: boolean): void {
    this.active = true
    this.clock = clock
    this.wake(style)
  }

  stop(): void {
    this.active = false
    this.cancel()
  }

  wake(style: PlayerStyle): void {
    this.cancel()
    this.dimmed = false
    this.visible = true
    if (!this.active || this.customizing) { return }
    if (!this.clock || style.autoHide) {
      this.hideTimer = setTimeout(() => { this.visible = false }, style.hideSeconds * 1000)
    }
    if (this.clock && style.dim) {
      this.dimTimer = setTimeout(() => { this.dimmed = true }, style.dimSeconds * 1000)
    }
  }

  tap(style: PlayerStyle): void {
    if (this.customizing) { return }
    if (!this.visible || this.dimmed) { this.wake(style); return }
    clearTimeout(this.hideTimer)
    this.visible = false
  }

  options(open: boolean, style: PlayerStyle): void {
    this.customizing = open
    this.wake(style)
  }
}
