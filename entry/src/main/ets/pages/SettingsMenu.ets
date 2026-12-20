import { SparkColor, SparkUI, SItem, SItemGroup, SItemContent, SItemMedia, SItemActions, SItemTitle, SItemDescription, SIcon } from '@ospark/sparkui'

export function sectionName(key: string): Resource {
  switch (key) {
    case 'services': return $r('app.string.services')
    case 'play': return $r('app.string.settings_playback')
    case 'sound': return $r('app.string.settings_audio')
    case 'sleep': return $r('app.string.sleep_title')
    case 'theme': return $r('app.string.settings_theme')
    case 'visual': return $r('app.string.stage_title')
    case 'night': return $r('app.string.clock_open')
    case 'lyrics': return $r('app.string.settings_lyrics')
    case 'windows': return $r('app.string.window_label')
    case 'sync': return $r('app.string.sync_title')
    case 'storage': return $r('app.string.settings_storage')
    case 'backup': return $r('app.string.settings_backup')
    case 'privacy': return $r('app.string.pref_privacy')
    case 'about': return $r('app.string.pref_about')
    default: return $r('app.string.settings')
  }
}

@ComponentV2
export struct SettingsMenu {
  @Event select: (key: string) => void = () => {}
  @Local pressed: string = ''
  @Param active: string = ''

  private tint(tone: string): string {
    const colors = SparkUI.theme.colors
    switch (tone) {
      case 'chart1': return colors.chart1
      case 'chart2': return colors.chart2
      case 'chart3': return colors.chart3
      case 'chart4': return colors.chart4
      default: return colors.primary
    }
  }

  @Builder
  option(key: string, icon: string, tone: string) {
    Stack() {
      SItem() {
        SItemMedia({ icon, variant: 'icon', tint: this.tint(tone) })
        SItemContent() {
          SItemTitle({ text: sectionName(key) })
          if (key === 'services') {
            SItemDescription({ text: $r('app.string.settings_source_detail') })
          }
        }
        SItemActions() {
          SIcon({ name: 'chevron-right', sizing: 17,
            color: this.active === key ? SparkUI.theme.colors.primary : SparkUI.theme.colors.mutedForeground })
        }
      }
    }.width('100%').focusable(true).accessibilityGroup(true)
    .backgroundColor(this.pressed === key ? SparkColor.alpha(SparkUI.theme.colors.primary, 0.16) :
      (!this.pressed && this.active === key ? SparkColor.alpha(SparkUI.theme.colors.primary, 0.09) : Color.Transparent))
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) { this.pressed = key }
      else if (this.pressed === key) { this.pressed = '' }
    })
    .onClick(() => { this.pressed = ''; this.select(key) })
  }

  @Builder
  heading(text: Resource) {
    Text(text).fontSize(14).fontColor($r('app.color.muted')).fontWeight(FontWeight.Medium)
      .width('100%').padding({ left: 6, bottom: 10 })
  }

  build() {
    Column({ space: 24 }) {
      Column() {
        this.heading($r('app.string.group_music'))
        Column() {
          SItemGroup({ separators: true }) {
          this.option('services', 'users', 'primary')
          this.option('play', 'play', 'chart2')
          this.option('sound', 'sliders-horizontal', 'chart4')
          this.option('sleep', 'timer', 'chart1')
          }
        }.width('100%').borderRadius(20).backgroundColor($r('app.color.surface')).clip(true)
      }.width('100%').alignItems(HorizontalAlign.Start)
      Column() {
        this.heading($r('app.string.group_preferences'))
        Column() {
          SItemGroup({ separators: true }) {
          this.option('theme', 'palette', 'chart2')
          this.option('lyrics', 'mic', 'chart4')
          this.option('visual', 'activity', 'chart1')
          this.option('night', 'moon', 'primary')
          }
        }.width('100%').borderRadius(20).backgroundColor($r('app.color.surface')).clip(true)
      }.width('100%').alignItems(HorizontalAlign.Start)
      Column() {
        this.heading($r('app.string.group_device'))
        Column() {
          SItemGroup({ separators: true }) {
          this.option('windows', 'monitor', 'chart4')
          this.option('sync', 'cloud', 'chart1')
          }
        }.width('100%').borderRadius(20).backgroundColor($r('app.color.surface')).clip(true)
      }.width('100%').alignItems(HorizontalAlign.Start)
      Column() {
        this.heading($r('app.string.group_data'))
        Column() {
          SItemGroup({ separators: true }) {
          this.option('storage', 'hard-drive', 'chart1')
          this.option('backup', 'archive', 'chart3')
          this.option('privacy', 'shield', 'primary')
          }
        }.width('100%').borderRadius(20).backgroundColor($r('app.color.surface')).clip(true)
      }.width('100%').alignItems(HorizontalAlign.Start)
      Column() {
        this.heading($r('app.string.group_more'))
        Column() {
          SItemGroup({ separators: true }) {
          this.option('about', 'info', 'chart3')
          }
        }.width('100%').borderRadius(20).backgroundColor($r('app.color.surface')).clip(true)
      }.width('100%').alignItems(HorizontalAlign.Start)
    }.width('100%')
  }
}
