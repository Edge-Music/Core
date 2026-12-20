import { SButton, SparkAnim, SparkUI } from '@ospark/sparkui'
import { CoverArt } from '../music/CoverArt'
import { MusicModel, MusicRuntime } from '../music/MusicModel'
import { pageMotion } from '../theme/PageMotion'

@Entry
@ComponentV2
struct Floating {
  @Local music: MusicModel = MusicRuntime.current()
  @Local private controls: boolean = false
  private hideTimer: number = -1

  aboutToDisappear(): void { clearTimeout(this.hideTimer) }

  private reveal(show: boolean): void {
    clearTimeout(this.hideTimer)
    this.controls = show
    if (show) { this.hideTimer = setTimeout(() => { this.controls = false }, 4200) }
  }

  @Builder
  transport() {
    Row({ space: 6 }) {
      SButton({ icon: 'skip-back', sizing: 'icon-sm', variant: 'ghost', tokens: { foreground: SparkUI.theme.isDark ? SparkUI.theme.colors.foreground : SparkUI.theme.colors.background } })
        .accessibilityText($r('app.string.prev_song')).onClick(() => { this.reveal(true); this.music.transport.step(-1) })
      SButton({ icon: this.music.playback.phase === 'playing' ? 'pause' : 'play', sizing: 'icon' })
        .accessibilityText(this.music.playback.phase === 'playing' ? $r('app.string.pause_music') : $r('app.string.play_music'))
        .onClick(() => { this.reveal(true); this.music.transport.toggle() })
      SButton({ icon: 'skip-forward', sizing: 'icon-sm', variant: 'ghost', tokens: { foreground: SparkUI.theme.isDark ? SparkUI.theme.colors.foreground : SparkUI.theme.colors.background } })
        .accessibilityText($r('app.string.next_song')).onClick(() => { this.reveal(true); this.music.transport.step(1) })
    }.justifyContent(FlexAlign.Center).width('100%').transition(pageMotion('lyrics', 4))
  }

  build() {
    Stack() {
      Column().width('100%').height('100%').backgroundColor($r('app.color.float_bg'))
        .opacity(this.music.style.floatOpacity / 100)
      Row({ space: 10 }) {
        if (!this.music.style.floatSimple) {
          Stack() {
            CoverArt({ url: this.music.offline.coverFor(this.music.playback.track, 160), radius: 12 })
          }.width(48).height(48).borderRadius(12).clip(true)
            .onClick(() => this.music.transport.toggle())
            .accessibilityText(this.music.playback.phase === 'playing' ? $r('app.string.pause_music') : $r('app.string.play_music'))
        }
        Column({ space: 5 }) {
          ForEach([this.music.windows.line || this.music.playback.track?.title || ''], (line: string) => {
            Text(line || $r('app.string.product_name')).fontSize(this.music.style.floatSize).fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.float_light')).maxLines(this.controls || this.music.style.floatSize > 23 ? 1 : 2)
              .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
              .transition(pageMotion('lyrics', 5))
          }, (line: string) => line)
          if (this.controls) {
            this.transport()
          } else if (this.music.style.floatDetail) {
            Text(this.music.windows.detail).fontSize(14).fontColor($r('app.color.float_hint')).maxLines(1)
              .width('100%').textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }.layoutWeight(1).height('100%').justifyContent(FlexAlign.Center)
          .gesture(GestureGroup(GestureMode.Exclusive,
            PanGesture().onActionStart(() => this.music.windows.move()),
            TapGesture().onAction(() => this.reveal(!this.controls))))
          .animation(this.music.style.reduceMotion ? null : SparkAnim.attr(SparkUI.theme, 'lyrics', 'fast'))
        SButton({ icon: 'x', variant: 'ghost', sizing: 'icon-sm', tokens: { foreground: SparkUI.theme.isDark ? SparkUI.theme.colors.foreground : SparkUI.theme.colors.background } })
          .accessibilityText($r('app.string.float_close')).onClick(() => this.music.windows.hide())
      }.padding({ left: 15, right: 6, top: 6, bottom: 6 }).width('100%').height('100%')
    }.width('100%').height('100%').clip(true).borderRadius(22)
  }
}
