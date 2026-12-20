import { SparkColor, SparkUI, SButton, SIcon } from '@ospark/sparkui'
import { MusicModel } from './MusicModel'
import { Entry } from './Catalog'

@ComponentV2
export struct LibraryLanding {
  @Require @Param model: MusicModel
  @Param mine: boolean = false
  @Event services: () => void = () => {}
  @Event open: (key: string) => void = () => {}

  @Builder
  record() {
    Stack() {
      Column().width(166).height(166).borderRadius(83)
        .sweepGradient({ center: ['50%', '50%'], colors: [
          [$r('app.color.vinyl'), 0], [$r('app.color.groove'), 0.17], [$r('app.color.vinyl'), 0.29],
          [$r('app.color.vinyl'), 0.5], [$r('app.color.groove'), 0.67], [$r('app.color.vinyl'), 0.81],
          [$r('app.color.vinyl'), 1]] })
        .shadow({ radius: 22, offsetY: 10, color: $r('app.color.sleeve_shadow') })
      ForEach([158, 150, 146, 142, 138, 132, 128, 124, 120, 116, 110, 106, 102, 98, 94, 90, 82], (d: number) => {
        Column().width(d).height(d).borderRadius(d / 2)
          .border({ width: 0.6, color: $r('app.color.qr_paper') }).opacity(0.14)
      })
      Column().width(72).height(72).borderRadius(36).backgroundColor(SparkUI.theme.colors.primary)
      Column().width(61).height(61).borderRadius(31).border({ width: 1, color: $r('app.color.qr_paper') }).opacity(0.45)
      Column().width(14).height(14).borderRadius(7).backgroundColor($r('app.color.vinyl'))
      Column().width(7).height(7).borderRadius(4).backgroundColor($r('app.color.surface'))
    }.translate({ x: 54, y: 4 }).accessibilityLevel('no')
  }

  @Builder
  welcome() {
    Stack({ alignContent: Alignment.End }) {
      this.record()
      Column({ space: 10 }) {
        Text($r('app.string.start_title')).fontSize(24).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
        Text($r('app.string.start_caption')).fontSize(14).lineHeight(21).fontColor($r('app.color.muted'))
        SButton({ text: $r('app.string.start_connect'), icon: 'arrow-right', sizing: 'sm' })
          .margin({ top: 10 }).onClick(() => this.services())
      }.width('100%').alignItems(HorizontalAlign.Start).padding({ left: 20, right: 122, top: 18, bottom: 18 })
    }.width('100%').constraintSize({ minHeight: 164 }).borderRadius(26).clip(true)
      .backgroundColor($r('app.color.surface'))
      .linearGradient({ angle: 112, colors: [[SparkColor.alpha(SparkUI.theme.colors.primary, 0.045), 0],
        [SparkColor.alpha(SparkUI.theme.colors.primary, 0.26), 1]] })
  }

  private tint(tone: string): string {
    const colors = SparkUI.theme.colors
    switch (tone) {
      case 'chart1': return colors.chart1
      case 'chart2': return colors.chart2
      case 'chart4': return colors.chart4
      default: return colors.primary
    }
  }

  @Builder
  tile(key: string, title: Resource, note: Resource, icon: string, tone: string) {
    Column({ space: 5 }) {
      Row() {
        Stack() { SIcon({ name: icon, sizing: 21, color: this.tint(tone) }) }
          .width(34).height(34).borderRadius(13).backgroundColor(SparkColor.alpha(this.tint(tone), 0.12))
        Blank()
        SIcon({ name: 'chevron-right', sizing: 16, color: SparkUI.theme.colors.mutedForeground })
      }.width('100%').margin({ bottom: 4 })
      Text(title).fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
      Text(note).fontSize(13).fontColor($r('app.color.muted'))
    }.alignItems(HorizontalAlign.Start).layoutWeight(1).padding({ left: 16, right: 12, top: 12, bottom: 12 })
      .backgroundColor($r('app.color.surface')).borderRadius(20).focusable(true)
      .accessibilityGroup(true).onClick(() => this.open(key))
  }

  @Builder
  shortcut(key: string, title: Resource, icon: string) {
    Row({ space: 14 }) {
      SIcon({ name: icon, sizing: 22, color: SparkUI.theme.colors.primary })
      Text(title).fontColor($r('app.color.ink')).fontSize(16).layoutWeight(1)
      SIcon({ name: 'chevron-right', sizing: 16, color: SparkUI.theme.colors.mutedForeground })
    }.padding({ left: 18, right: 18, top: 17, bottom: 17 }).width('100%')
      .accessibilityGroup(true).focusable(true).onClick(() => {
        if (key === 'services') { this.services() } else { this.open(key) }
      })
  }

  @Builder
  library() {
    Column() {
      this.shortcut('local', $r('app.string.my_collection'), 'heart')
      this.shortcut('library', $r('app.string.nav_cloud'), 'cloud')
      this.shortcut('offline', $r('app.string.offline_title'), 'download')
      this.shortcut('history', $r('app.string.listening_title'), 'clock')
    }.width('100%').backgroundColor($r('app.color.surface')).borderRadius(20)
    Column() {
      this.shortcut('services', $r('app.string.services'), 'users')
    }.width('100%').backgroundColor($r('app.color.surface')).borderRadius(20)
    if (this.model.listening.tracks.length) {
      Row() {
        Text($r('app.string.my_plays')).fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink')).layoutWeight(1)
        SButton({ text: $r('app.string.all_history'), variant: 'ghost', sizing: 'sm' }).onClick(() => this.open('history'))
      }.width('100%')
      Column({ space: 18 }) {
        ForEach(this.model.listening.tracks.slice(0, 5), (item: Entry, index: number) => {
          Row({ space: 12 }) {
            Stack() {
              SIcon({ name: 'music', color: SparkUI.theme.colors.primary })
              if (this.model.offline.coverFor(item, 160)) {
                Image(this.model.offline.coverFor(item, 160)).width(44).height(44).objectFit(ImageFit.Cover)
              }
            }.width(44).height(44).borderRadius(12).backgroundColor(SparkUI.theme.colors.muted).clip(true)
            Column({ space: 4 }) {
              Text(item.title).fontSize(16).fontColor($r('app.color.ink')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(item.subtitle).fontSize(13).fontColor($r('app.color.muted')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            SIcon({ name: 'play', sizing: 18, color: SparkUI.theme.colors.primary })
          }.width('100%').accessibilityGroup(true).onClick(() => this.model.playFrom(this.model.listening.tracks, index))
        })
      }.width('100%').padding(16).backgroundColor($r('app.color.surface')).borderRadius(20)
    }
  }

  build() {
    Scroll() {
      Column({ space: 16 }) {
        if (this.mine) {
          this.library()
        } else {
          this.welcome()
          Column({ space: 12 }) {
            Text($r('app.string.home_quick')).fontWeight(FontWeight.Bold).fontSize(19).fontColor($r('app.color.ink'))
              .margin({ left: 4, bottom: 2 })
            Row({ space: 12 }) {
              this.tile('offline', $r('app.string.device_music'), $r('app.string.quick_import'), 'folder', 'primary')
              this.tile('history', $r('app.string.listening_title'), $r('app.string.quick_stats'), 'clock', 'chart2')
            }.width('100%')
            Row({ space: 12 }) {
              this.tile('local', $r('app.string.my_collection'), $r('app.string.quick_lists'), 'heart', 'chart1')
              this.tile('library', $r('app.string.nav_cloud'), $r('app.string.quick_cloud'), 'cloud', 'chart4')
            }.width('100%')
          }.width('100%').alignItems(HorizontalAlign.Start)
        }
      }.width('100%').padding({ bottom: 12 })
    }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
  }
}
