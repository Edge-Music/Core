import { SparkAnim, SparkColor, SparkUI, SSpinner } from '@ospark/sparkui'
import { MusicModel } from './MusicModel'

@ComponentV2
export struct HeartButton {
  @Param @Require model: MusicModel
  @Param night: boolean = false
  @Event toggle: () => void = () => {}

  @Computed
  get liked(): boolean {
    const track = this.model.playback.track
    return !!track && this.model.shelf.displayHeart(track)
  }

  @Computed
  get pending(): boolean {
    const track = this.model.playback.track
    return !!track && this.model.shelf.heartPending(track)
  }

  private tap(): void {
    if (this.pending) { return }
    if (this.model.shelf.busy || !this.model.shelf.ready) {
      try { this.getUIContext().getPromptAction().showToast({ message: $r('app.string.heart_busy') }) } catch {}
      return
    }
    this.toggle()
  }

  build() {
    Button({ type: ButtonType.Circle }) {
      Stack() {
        Image(this.liked ? $r('app.media.card_liked') : $r('app.media.card_like'))
          .width(21).height(21)
          .fillColor(this.liked ? $r('app.color.card_heart') : this.night ? $r('app.color.clock_text') : $r('app.color.ink'))
          .scale({ x: this.pending ? 0.84 : this.liked ? 1.1 : 1, y: this.pending ? 0.84 : this.liked ? 1.1 : 1 })
          .animation(this.model.style.reduceMotion ? null : SparkAnim.attr(SparkUI.theme, 'player', 'fast'))
        if (this.pending) { SSpinner({ sizing: 34, label: $r('app.string.heart_check') }) }
      }.width('100%').height('100%').hitTestBehavior(HitTestMode.None)
    }.width(44).height(44).padding(0)
    .backgroundColor(this.liked ? SparkColor.alpha(SparkUI.theme.colors.primary, 0.12) : Color.Transparent)
    .accessibilitySelected(this.liked)
    .accessibilityText(this.pending ? $r('app.string.heart_check') :
      this.liked ? $r('app.string.heart_yes') : $r('app.string.heart_no'))
    .onClick(() => this.tap())
  }
}
