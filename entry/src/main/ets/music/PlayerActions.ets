import { pageMotion } from '../theme/PageMotion'
import { SSheet, SSheetContent, SSheetTitle, SButton, SIcon, SparkUI } from '@ospark/sparkui'
import { MusicModel } from './MusicModel'
import { SystemPanel } from '../system/SystemPanel'
import { SoundPanel } from '../playback/SoundPanel'

@ComponentV2
export struct PlayerActions {
  @Param @Require model: MusicModel
  @Param tabletop: boolean = false
  @Param @Require panel: string
  @Event choose: (key: string) => void = () => {}

  @Builder
  option(key: string, title: Resource, icon: string) {
    Row({ space: 14 }) {
      SIcon({ name: icon, sizing: 20, color: SparkUI.theme.colors.primary })
      Text(key === 'download' && this.model.playback.track && this.model.offline.has(this.model.playback.track) ?
        $r('app.string.offline_existing') : title).fontSize(16).fontColor($r('app.color.ink')).layoutWeight(1)
      SIcon({ name: 'chevron-right', sizing: 16, color: SparkUI.theme.colors.mutedForeground })
    }.padding(14).width('100%').accessibilityGroup(true).focusable(true).onClick(() => this.choose(key))
  }

  build() {
    SSheet({ open: !!this.panel, onOpenChange: (on: boolean) => { if (!on) { this.choose('') } } }) {
      SSheetContent({ side: 'bottom', tokens: { radius: 24 } }) {
        Row({ space: 8 }) {
          if (this.panel !== 'more') {
            SButton({ icon: 'chevron-left', sizing: 'icon-sm', variant: 'ghost' })
              .accessibilityText($r('app.string.player_more')).onClick(() => this.choose('more'))
          }
          SSheetTitle({ text: this.panel === 'sound' ? $r('app.string.sound_title') :
            this.panel === 'windows' ? $r('app.string.window_label') : this.panel === 'sleep' ?
            $r('app.string.sleep_title') : $r('app.string.player_action') })
        }
        Stack({ alignContent: Alignment.Top }) {
          ForEach(this.panel ? [this.panel] : [], (section: string) => {
            Scroll() {
              Column() {
                if (section === 'sound') {
                  SoundPanel({ sound: this.model.sound })
                } else if (section === 'sleep' || section === 'windows') {
                  SystemPanel({ music: this.model, section: section })
                } else {
                  this.option('inspect', $r('app.string.song_manage'), 'list')
                  if (this.model.playback.track && this.model.playback.track.provider !== 'local' &&
                    this.model.playback.track.playable && this.model.offline.ready) {
                    this.option('download', $r('app.string.offline_download'), 'download')
                  }
                  if (this.tabletop) {
                    this.option('rack', $r('app.string.rack_exit'), 'minimize')
                  } else {
                    this.option('rack', $r('app.string.rack_enter'), 'maximize')
                  }
                  this.option('clock', $r('app.string.clock_open'), 'moon')
                  this.option('sleep', $r('app.string.sleep_title'), 'timer')
                  this.option('windows', $r('app.string.window_label'), 'monitor')
                  this.option('theme', $r('app.string.settings_theme'), 'palette')
                  this.option('settings', $r('app.string.settings'), 'settings')
                }
              }.constraintSize({ maxWidth: 600 }).width('100%')
            }.width('100%').constraintSize({ maxHeight: '66%' }).align(Alignment.Top)
              .transition(pageMotion('player', 6))
          }, (section: string) => section)
        }.width('100%')
      }
    }
  }
}
