import { pageMotion } from '../theme/PageMotion'
import { SparkAnim, SparkUI, SButton } from '@ospark/sparkui'
import { MusicModel } from './MusicModel'
import { Spectrum } from './Spectrum'
import { StageControls } from './StageControls'
import { StageSheet } from './StageOptions'

@ComponentV2
export struct RhythmStage {
  @Param @Require model: MusicModel
  @Event close: () => void = () => {}
  @Local controls: StageControls = new StageControls()
  @Local private lineShift: number = 0

  @Computed
  get cueTime(): number { return this.model.stageLine?.start ?? -1 }

  @Monitor('cueTime')
  changeLine(): void {
    const style = this.model.style
    if (this.cueTime < 0 || !style.moveLines || style.reduceMotion || !this.model.foreground) { return }
    const next = this.model.lines[this.model.activeLine + 1]
    const dense = style.softDense && next && next.start - this.cueTime < 1050
    this.lineShift = dense ? 3 : 14
    this.getUIContext().animateTo({ duration: dense ? 120 : 320, curve: Curve.EaseOut }, () => { this.lineShift = 0 })
  }

  @Local short: boolean = false

  aboutToAppear(): void { this.sync() }
  aboutToDisappear(): void { this.controls.stop() }

  @Monitor('model.foreground')
  sync(): void {
    if (this.model.foreground) { this.controls.start(this.model.style, false) } else { this.controls.stop() }
  }

  build() {
    Stack() {
      Column({ space: this.short ? 6 : 16 }) {
        if (this.model.style.visual !== 'plain') {
          Column() { Spectrum({ model: this.model }) }
            .width('96%').layoutWeight(1).constraintSize({ maxWidth: 680, maxHeight: this.short ? 112 : 280 })
        }
        Text(this.model.stageLine?.text ?? (this.model.lines.length ? '' : this.model.playback.track?.title ?? ''))
          .fontSize(this.model.style.size + (this.short ? 0 : 6)).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.clock_text')).maxLines(this.short ? 1 : 3).textAlign(TextAlign.Center)
          .width('100%').height((this.model.style.size + 16) * (this.short ? 1 : 3))
          .opacity(this.model.activeLine < 0 && this.model.stageLine ? 0.72 : 1)
          .animation(this.model.style.reduceMotion ? null : SparkAnim.attr(SparkUI.theme, 'rhythm', 'normal'))
        if (!this.short && this.model.style.secondary !== 0) {
          Text(this.model.style.secondary === 1 ? this.model.stageLine?.translation ?? '' :
            this.model.stageLine?.phonetic ?? '').height(46)
            .fontColor($r('app.color.clock_text')).opacity(0.68).maxLines(2).fontSize(16).textAlign(TextAlign.Center)
        }
      }.translate({ y: this.lineShift }).width('88%').height('100%').padding({ top: this.short ? 52 : 72, bottom: this.short ? 58 : 86 })
        .justifyContent(FlexAlign.Center)
      Column().width('100%').height('100%')
        .gesture(GestureGroup(GestureMode.Exclusive,
          LongPressGesture().onAction(() => this.controls.options(true, this.model.style)),
          PanGesture({ direction: PanDirection.Horizontal, distance: 64 })
            .onActionEnd((event: GestureEvent) => this.model.transport.step(event.offsetX < 0 ? 1 : -1)),
          TapGesture().onAction(() => this.controls.tap(this.model.style))))
      if (this.controls.visible) {
        Column() {
          Row({ space: 12 }) {
            SButton({ icon: 'chevron-down', variant: 'secondary', sizing: 'icon' })
              .accessibilityText($r('app.string.stage_close')).onClick(() => this.close())
            Text(this.model.playback.track?.title ?? '').layoutWeight(1).textAlign(TextAlign.Center)
              .fontColor($r('app.color.clock_text')).fontSize(16).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            SButton({ icon: 'sliders-horizontal', variant: 'secondary', sizing: 'icon' })
              .accessibilityText($r('app.string.stage_style')).onClick(() => this.controls.options(true, this.model.style))
          }.width('100%')
          Blank().hitTestBehavior(HitTestMode.None)
          Row({ space: 20 }) {
            SButton({ icon: 'skip-back', variant: 'secondary', sizing: 'icon' })
              .accessibilityText($r('app.string.prev_song')).onClick(() => {
                this.controls.wake(this.model.style); this.model.transport.step(-1)
              })
            SButton({ icon: this.model.playback.phase === 'playing' ? 'pause' : 'play', sizing: 'icon-lg' })
              .accessibilityText(this.model.playback.phase === 'playing' ? $r('app.string.pause_music') : $r('app.string.play_music'))
              .onClick(() => { this.controls.wake(this.model.style); this.model.transport.toggle() })
            SButton({ icon: 'skip-forward', variant: 'secondary', sizing: 'icon' })
              .accessibilityText($r('app.string.next_song')).onClick(() => {
                this.controls.wake(this.model.style); this.model.transport.step(1)
              })
          }
        }.width('100%').height('100%').padding(10).hitTestBehavior(HitTestMode.Transparent)
          .transition(pageMotion('rhythm', 6))
      }
      StageSheet({ controls: this.controls, style: this.model.style })
    }.width('100%').height('100%').clip(true)
      .onSizeChange((_, size) => { this.short = Number(size.height) < 480 })
  }
}
