import { SBarChart, SDashboardGrid, SDashboardTile, SparkChartConfig, SparkChartRow,
  SparkChartSeries } from '@ospark/sparkui'
import { Totals } from './Listening'

@ComponentV2
export struct Statistics {
  @Param @Require totals: Totals
  private labels: Resource[] = [$r('app.string.slot_late'), $r('app.string.slot_morning'),
    $r('app.string.slot_day'), $r('app.string.slot_night')]

  private text(resource: Resource): string {
    try {
      return this.getUIContext().getHostContext()?.resourceManager.getStringSync(resource.id) ?? ''
    } catch { return '' }
  }

  private series(): SparkChartConfig {
    return new SparkChartConfig([new SparkChartSeries('count', this.text($r('app.string.listening_total')), 'primary')])
  }

  private slotData(): SparkChartRow[] {
    return this.totals.slots.map((count: number, index: number) =>
      new SparkChartRow(this.text(this.labels[index]), { 'count': count }))
  }

  private artistData(): SparkChartRow[] {
    return this.totals.artists.slice(0, 6).map(artist => new SparkChartRow(artist.name, { 'count': artist.plays }))
  }

  @Builder
  graph(title: Resource, horizontal: boolean) {
    Column({ space: 12 }) {
      Text(title).fontSize(18).fontColor($r('app.color.ink')).fontWeight(FontWeight.Medium)
      SBarChart({ config: this.series(), data: horizontal ? this.artistData() : this.slotData(), horizontal, valueAxis: true,
        chartHeight: horizontal ? Math.max(140, Math.min(6, this.totals.artists.length) * 44) : 186 })
    }.alignItems(HorizontalAlign.Start).width('100%').backgroundColor($r('app.color.surface'))
    .padding(16).borderRadius(20)
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        SDashboardGrid({ minTileWidth: 132, gap: 10 }) {
          SDashboardTile({ title: $r('app.string.listening_total'), icon: 'play', value: String(this.totals.plays) })
          SDashboardTile({ title: $r('app.string.listening_minutes'), icon: 'clock',
            value: (this.totals.millis / 60000).toFixed(1) })
        }
        this.graph($r('app.string.listening_slots'), false)
        if (this.totals.artists.length) {
          this.graph($r('app.string.listening_artists'), true)
        }
        if (this.totals.imported > 0) {
          Text($r('app.string.listening_imported', this.totals.imported)).fontSize(13).fontColor($r('app.color.muted'))
        }
        Text($r('app.string.listening_help')).fontSize(13).fontColor($r('app.color.muted'))
      }.width('100%').padding({ bottom: 14 })
    }.width('100%').height('100%').align(Alignment.Top)
  }
}
