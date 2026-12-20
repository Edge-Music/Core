import { pageMotion } from '../theme/PageMotion'
import { HeartButton } from './HeartButton'
import { StageControls } from './StageControls'
import { StageSheet } from './StageOptions'
import { Spectrum } from './Spectrum'
import { window } from '@kit.ArkUI'
import { SButton, SparkAnim, SparkUI } from '@ospark/sparkui'
import { Entry, identity } from './Catalog'
import { MusicModel } from './MusicModel'

// Serialize changes so a late foreground request cannot keep a background window awake.
export class WakeLease {
  private held?: window.Window
  private serial: Promise<void> = Promise.resolve()

  set(target?: window.Window): Promise<void> {
    this.serial = this.serial.then(async () => {
      if (this.held === target) { return }
      if (this.held) {
        await this.held.setWindowKeepScreenOn(false)
        this.held = undefined
      }
      if (target && !target.getWindowProperties().isKeepScreenOn) {
        await target.setWindowKeepScreenOn(true)
        this.held = target
      }
    }).catch(() => {})
    return this.serial
  }
}

const clockLease = new WakeLease()

@ComponentV2
export struct NightClock {
  @Param @Require model: MusicModel
  @Event close: () => void = () => {}
  @Local private heartError: string = ''
  @Local controls: StageControls = new StageControls()
  @Local private fontLimit: number = 72
  @Local private compact: boolean = false
  @Local private drift: number = 0
  private lease: WakeLease = clockLease
  private shift: number = -1
  private mounted: boolean = false

  aboutToAppear(): void {
    this.mounted = true
    this.sync()
  }

  aboutToDisappear(): void {
    this.mounted = false
    this.sync()
  }

  @Monitor('model.foreground')
  sync(): void {
    this.controls.stop()
    clearInterval(this.shift)
    if (!this.mounted || !this.model.foreground) {
      this.lease.set()
      return
    }
    try { this.lease.set(this.model.windows.stage?.getMainWindowSync()) } catch {}
    this.controls.start(this.model.style, true)
    this.shift = setInterval(() => { this.drift = (this.drift + 1) % 4 }, 60000)
  }

  private async favorite(track: Entry): Promise<void> {
    const key = identity(track)
    this.heartError = ''
    const saved = await this.model.shelf.cardFavorite(track, !this.model.shelf.contains('hearts', track), () => {
      const current = this.model.playback.track
      return this.mounted && this.model.foreground && !!current && identity(current) === key
    })
    if (!saved) { this.heartError = key }
  }

  build() {
    Stack() {
      Column({ space: this.compact ? 6 : 14 }) {
        TextClock().format('HH:mm').fontWeight(FontWeight.Lighter).fontColor($r('app.color.clock_text'))
          .fontSize(Math.min(this.model.style.clockSize, this.fontLimit) + 'vp')
        if (!this.model.style.clockOnly) {
          if (this.model.style.clockLyric) {
            Text(this.model.stageLine?.text ?? '').height(this.compact ? 27 : 56)
              .maxLines(this.compact ? 1 : 2).fontSize(this.compact ? 16 : 21)
              .fontColor($r('app.color.clock_text')).textAlign(TextAlign.Center)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          if (this.model.style.clockArtist && this.model.playback.track) {
            Text([this.model.playback.track.title, this.model.playback.track.subtitle].filter((v: string) => !!v).join(' · '))
              .fontSize(14).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              .fontColor($r('app.color.clock_text')).opacity(0.62)
          }
          if (!this.compact && this.model.style.clockMeter && !this.controls.dimmed) {
            Column() { Spectrum({ model: this.model, mini: true }) }.width(84).height(24)
          } else if (!this.compact && this.model.style.clockMeter) {
            Column().height(24)
          }
        }
      }.width('86%').height('100%').justifyContent(FlexAlign.Center)
        .translate({ x: this.drift < 2 ? -5 : 5, y: this.drift % 2 ? 6 : -6 })
        .opacity(this.controls.dimmed ? 0.32 : 1)
        .animation(this.model.style.reduceMotion ? null : SparkAnim.attr(SparkUI.theme, 'clock', 'slow'))
      Column().width('100%').height('100%')
        .gesture(GestureGroup(GestureMode.Exclusive,
          LongPressGesture().onAction(() => this.controls.options(true, this.model.style)),
          PanGesture({ direction: PanDirection.Down, distance: 70 }).onActionEnd(() => this.close()),
          PanGesture({ direction: PanDirection.Horizontal, distance: 64 })
            .onActionEnd((event: GestureEvent) => this.model.transport.step(event.offsetX < 0 ? 1 : -1)),
          TapGesture().onAction(() => this.controls.tap(this.model.style))))
      if (this.controls.visible) {
        Column() {
          Row() {
            SButton({ icon: 'x', sizing: 'icon', variant: 'ghost', tokens: { foreground: SparkUI.theme.isDark ? SparkUI.theme.colors.foreground : SparkUI.theme.colors.background } })
              .accessibilityText($r('app.string.clock_exit')).onClick(() => this.close())
            Blank()
            SButton({ icon: 'sliders-horizontal', sizing: 'icon', variant: 'ghost', tokens: { foreground: SparkUI.theme.isDark ? SparkUI.theme.colors.foreground : SparkUI.theme.colors.background } })
              .accessibilityText($r('app.string.night_settings')).onClick(() => this.controls.options(true, this.model.style))
          }.width('100%')
          Blank().hitTestBehavior(HitTestMode.None)
          if (this.model.playback.track && this.heartError === identity(this.model.playback.track)) {
            Text($r('app.string.heart_error')).fontSize(12).fontColor($r('app.color.clock_text'))
          }
          Row({ space: 16 }) {
            SButton({ icon: 'skip-back', sizing: 'icon', variant: 'ghost', tokens: { foreground: SparkUI.theme.isDark ? SparkUI.theme.colors.foreground : SparkUI.theme.colors.background } })
              .accessibilityText($r('app.string.prev_song')).onClick(() => {
                this.controls.wake(this.model.style); this.model.transport.step(-1)
              })
            SButton({ icon: this.model.playback.phase === 'playing' ? 'pause' : 'play', sizing: 'icon-lg' })
              .accessibilityText(this.model.playback.phase === 'playing' ? $r('app.string.pause_music') : $r('app.string.play_music'))
              .onClick(() => { this.controls.wake(this.model.style); this.model.transport.toggle() })
            SButton({ icon: 'skip-forward', sizing: 'icon', variant: 'ghost', tokens: { foreground: SparkUI.theme.isDark ? SparkUI.theme.colors.foreground : SparkUI.theme.colors.background } })
              .accessibilityText($r('app.string.next_song')).onClick(() => {
                this.controls.wake(this.model.style); this.model.transport.step(1)
              })
            if (this.model.playback.track && this.model.playback.track.provider !== 'local') {
              HeartButton({ model: this.model, night: true, toggle: () => {
                this.controls.wake(this.model.style)
                if (this.model.playback.track) { this.favorite(this.model.playback.track) }
              } })
            }
          }
        }.width('100%').height('100%').padding(14).hitTestBehavior(HitTestMode.Transparent)
          .opacity(this.controls.dimmed ? 0.32 : 1)
          .transition(pageMotion('clock', 6))
      }
      StageSheet({ controls: this.controls, style: this.model.style, clock: true })
    }.width('100%').height('100%').backgroundColor($r('app.color.clock_bg'))
    .onSizeChange((_, size) => {
      this.compact = Number(size.height) < 460
      this.fontLimit = Math.max(32, Math.floor(Math.min(Number(size.width) * 0.30, Number(size.height) * 0.22)))
    })
  }
}
