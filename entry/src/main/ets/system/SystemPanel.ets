import { common } from '@kit.AbilityKit'
import { deviceInfo } from '@kit.BasicServicesKit'
import { SSwitch, SAlert, SButton, SSlider, SToggleGroup, SToggleGroupItem, SparkUI, SSpinner } from '@ospark/sparkui'
import { MusicModel } from '../music/MusicModel'

@ComponentV2
export struct SystemPanel {
  @Param @Require music: MusicModel
  @Param section: string = 'sleep'
  @Local minutes: number = 30

  private syncMessage(): Resource {
    switch (this.music.sync.status) {
      case 'empty': return $r('app.string.sync_empty')
      case 'sent': return $r('app.string.sync_sent')
      case 'merged': return $r('app.string.sync_merged')
      case 'waiting': return $r('app.string.sync_waiting')
      case 'removed': return $r('app.string.sync_removed')
      case 'denied': return $r('app.string.sync_denied')
      default: return $r('app.string.sync_failed')
    }
  }

  private sync(action: string): void {
    this.music.sync.run(this.getUIContext().getHostContext() as common.UIAbilityContext, this.music.shelf, action)
  }

  build() {
    Column({ space: 14 }) {
      if (this.section === 'sleep') {
      Text($r('app.string.sleep_hint')).fontColor($r('app.color.muted')).fontSize(14)
      if (this.music.sleep.seconds > 0) {
        Row({ space: 12 }) {
          Text(Math.floor(this.music.sleep.seconds / 60) + ':' + String(this.music.sleep.seconds % 60).padStart(2, '0'))
            .fontSize(24).fontColor(SparkUI.theme.colors.primary).layoutWeight(1)
          SButton({ text: $r('app.string.sleep_cancel'), variant: 'secondary' }).onClick(() => this.music.sleep.cancel())
        }.width('100%')
      } else {
        SToggleGroup({ spacing: 8, value: [String(this.minutes)], sizing: 'sm', wrap: true, deselectable: false,
          onValueChange: (values: string[]) => { this.minutes = Number(values[0]) } }) {
          ForEach([10, 15, 20, 30, 45, 60, 90, 120], (minutes: number) => {
            SToggleGroupItem({ value: String(minutes), text: String(minutes) })
          })
        }
        Row({ space: 8 }) {
          Text(String(this.minutes)).fontColor(SparkUI.theme.colors.primary)
          Text($r('app.string.sleep_minutes')).fontColor($r('app.color.muted')).fontSize(14)
          SSlider({ value: this.minutes, min: 1, max: 180, step: 1,
            onValueChange: (v: number) => { this.minutes = v } }).layoutWeight(1)
        }.width('100%')
        SButton({ icon: 'clock', text: $r('app.string.sleep_start') }).onClick(() => this.music.sleep.start(this.minutes))
      }
      } else if (this.section === 'windows') {
      if (deviceInfo.sdkApiVersion >= 23) {
        SSwitch({ checked: this.music.style.systemLyrics, label: $r('app.string.system_lyrics'),
          description: $r('app.string.system_lyrics_hint'),
          onCheckedChange: (enabled: boolean) => this.music.setSystemLyrics(enabled) })
      }
      SSwitch({ checked: this.music.style.autoPip, label: $r('app.string.auto_pip'),
        onCheckedChange: (enabled: boolean) => { this.music.style.autoPip = enabled; this.music.style.save() } })
      if (!this.music.playback.track && !this.music.windows.floating && !this.music.windows.pip) {
        Text($r('app.string.window_requires_song')).fontSize(14).lineHeight(21).fontColor($r('app.color.muted'))
      }
      if (this.music.windows.inApp) {
        Text($r('app.string.float_local')).fontSize(14).fontColor($r('app.color.muted'))
      }
      SButton({ block: true, variant: 'secondary', disabled: this.music.windows.busy ||
        (!this.music.playback.track && !this.music.windows.floating),
        text: this.music.windows.floating ? $r('app.string.float_close') : $r('app.string.float_open') })
        .onClick(() => this.music.windows.toggleFloat(this.getUIContext().getHostContext() as common.UIAbilityContext))
      SButton({ block: true, variant: 'secondary', disabled: this.music.windows.busy ||
        (!this.music.playback.track && !this.music.windows.pip),
        text: this.music.windows.pip ? $r('app.string.pip_close') : $r('app.string.pip_open') })
        .onClick(() => this.music.windows.togglePip(this.getUIContext(), this.music.transport))
      SSwitch({ checked: this.music.style.floatSimple, label: $r('app.string.float_simple'),
        onCheckedChange: (on: boolean) => { this.music.style.floatSimple = on; this.music.style.save() } })
      SSwitch({ checked: this.music.style.floatDetail, label: $r('app.string.float_detail'),
        onCheckedChange: (on: boolean) => { this.music.style.floatDetail = on; this.music.style.save() } })
      Text($r('app.string.float_size')).fontColor($r('app.color.ink'))
      SSlider({ value: this.music.style.floatSize, min: 14, max: 28, step: 1,
        onValueChange: (size: number) => { this.music.style.floatSize = size }, onValueCommit: () => this.music.style.save() })
      Text($r('app.string.float_opacity')).fontColor($r('app.color.ink'))
      SSlider({ value: this.music.style.floatOpacity, min: 35, max: 100, step: 5,
        onValueChange: (alpha: number) => { this.music.style.floatOpacity = alpha }, onValueCommit: () => this.music.style.save() })
      Text($r('app.string.float_guide')).fontSize(13).fontColor($r('app.color.muted'))
      if (this.music.windows.error) {
        SAlert({ compact: true, variant: 'warning',
          description: this.music.windows.error === 'pip' ? $r('app.string.pip_error') : $r('app.string.float_error') })
      }
      } else {
      Text($r('app.string.handoff_help')).fontSize(14).fontColor($r('app.color.muted'))
      Text($r('app.string.sync_help')).fontSize(14).fontColor($r('app.color.muted'))
      SButton({ block: true, text: $r('app.string.sync_publish'), disabled: this.music.sync.busy || !this.music.shelf.ready })
        .onClick(() => this.sync('publish'))
      SButton({ block: true, text: $r('app.string.sync_merge'), variant: 'secondary', disabled: this.music.sync.busy })
        .onClick(() => this.sync('merge'))
      SButton({ block: true, text: $r('app.string.sync_withdraw'), variant: 'ghost', disabled: this.music.sync.busy })
        .onClick(() => this.sync('withdraw'))
      if (this.music.sync.busy) {
        SSpinner({ sizing: 24, label: $r('app.string.fetching') })
      } else if (this.music.sync.status) {
        SAlert({ compact: true, description: this.syncMessage(),
          variant: ['empty', 'waiting'].includes(this.music.sync.status) ? 'info' :
            ['sent', 'merged', 'removed'].includes(this.music.sync.status) ? 'success' : 'warning' })
      }
      }
    }.alignItems(HorizontalAlign.Start).width('100%').padding(20).backgroundColor($r('app.color.surface')).borderRadius(24)
  }
}
