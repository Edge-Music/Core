@ObservedV2
export class Sleep {
  @Trace seconds: number = 0
  private due = 0
  private timer = -1
  private readonly pause: () => void

  constructor(pause: () => void) { this.pause = pause }

  start(minutes: number): void {
    if (!Number.isInteger(minutes) || minutes < 1 || minutes > 720) { return }
    this.cancel()
    this.due = Date.now() + minutes * 60000
    this.tick()
    this.timer = setInterval(() => this.tick(), 1000)
  }

  tick(): void {
    if (!this.due) { return }
    this.seconds = Math.max(0, Math.ceil((this.due - Date.now()) / 1000))
    if (this.seconds === 0) {
      this.cancel()
      this.pause()
    }
  }

  cancel(): void {
    if (this.timer !== -1) { clearInterval(this.timer) }
    this.timer = -1
    this.due = 0
    this.seconds = 0
  }
}
