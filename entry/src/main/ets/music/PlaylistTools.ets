import { SAlert, SButton, SCheckbox, SInput, SSheet, SSheetContent, SSheetTitle, SToggleGroup, SToggleGroupItem } from '@ospark/sparkui'
import { MusicModel } from './MusicModel'
import { Entry } from './Catalog'
import { CloudPanel } from './CloudPanel'

@ComponentV2
export struct PlaylistTools {
  @Param @Require model: MusicModel
  @Param @Require items: Entry[]
  @Local menu: boolean = false
  @Local pending: Entry[] = []
  @Local selected: boolean[] = []
  @Local picking: boolean = false

  @Computed
  get count(): number { return this.selected.filter((v: boolean) => v).length }

  private pick(): void {
    this.pending = this.model.offline.pendingDownloads(this.items)
    this.selected = this.pending.map(() => true)
    this.picking = true
    this.menu = true
  }

  @Builder
  batchTools() {
    Column({ space: 12 }) {
      if (this.pending.length < this.items.length) {
        SAlert({ compact: true, variant: 'info',
          description: $r('app.string.download_excluded', this.items.length - this.pending.length) })
      }
      if (this.pending.length) {
        Row() {
          Text($r('app.string.pick_total', this.count)).fontColor($r('app.color.ink')).layoutWeight(1)
          SButton({ text: this.count === this.pending.length ? $r('app.string.list_none') : $r('app.string.list_all'),
            variant: 'ghost', sizing: 'sm' }).onClick(() => {
              const value = this.count !== this.pending.length
              this.selected = this.pending.map(() => value)
            })
        }.width('100%')
        List({ space: 12 }) {
          Repeat<Entry>(this.pending).each((row: RepeatItem<Entry>) => {
            ListItem() {
              SCheckbox({ checked: this.selected[row.index], label: row.item.title,
                description: row.item.subtitle, onCheckedChange: (on: boolean) => { this.selected[row.index] = on } })
            }
          }).key((item: Entry, i: number) => String(i)).virtualScroll({ totalCount: this.pending.length })
        }.width('100%').height('32%')
      }
      Row({ space: 10 }) {
        SButton({ text: $r('app.string.net_cancel'), variant: 'outline' }).onClick(() => { this.menu = false })
        SButton({ text: $r('app.string.download_batch'), disabled: !this.count || this.model.offline.batching })
          .onClick(() => {
            const tracks = this.pending.filter((song: Entry, i: number) => this.selected[i])
            this.menu = false
            this.model.offline.batch(tracks, this.model.sound.value.download)
            this.model.navigate('offline')
          })
      }.width('100%').justifyContent(FlexAlign.End)
    }.width('100%')
  }

  build() {
    Row({ space: 6 }) {
      if (this.model.filtering || this.model.filter) {
        SInput({ value: this.model.filter, clearable: true, placeholder: $r('app.string.list_filter'),
          onValueChange: (text: string) => { this.model.filter = text } }).layoutWeight(1)
        SButton({ icon: 'x', sizing: 'icon', variant: 'ghost' }).accessibilityText($r('app.string.stage_close'))
          .onClick(() => { this.model.filtering = false; this.model.filter = '' })
      } else {
        SButton({ text: $r('app.string.mode_shuffle'), sizing: 'sm', variant: 'secondary', disabled: !this.items.length })
          .onClick(() => this.model.shuffleList(this.items))
        Blank()
        SButton({ icon: 'search', sizing: 'icon', variant: 'ghost' })
          .accessibilityText($r('app.string.list_filter')).onClick(() => { this.model.filtering = true })
        SButton({ icon: 'download', sizing: 'icon', variant: 'ghost',
          disabled: !this.model.offline.ready || this.model.offline.batching || !this.items.length })
          .accessibilityText($r('app.string.download_batch')).onClick(() => this.pick())
        SButton({ icon: 'ellipsis', sizing: 'icon', variant: 'ghost' })
          .accessibilityText($r('app.string.player_more')).onClick(() => { this.picking = false; this.menu = true })
      }
      SSheet({ open: this.menu!! }) {
        SSheetContent({ side: 'bottom', tokens: { radius: 24 } }) {
          SSheetTitle({ text: this.picking ? $r('app.string.list_pick') : $r('app.string.player_more') })
          if (this.picking) {
            this.batchTools()
          } else {
            Scroll() {
              Column({ space: 16 }) {
                Text($r('app.string.list_sort')).fontSize(15).fontColor($r('app.color.muted'))
                SToggleGroup({ value: [this.model.listOrder], spacing: 8, wrap: true, deselectable: false,
                  variant: 'outline', onValueChange: (v: string[]) => { this.model.listOrder = v[0]; this.menu = false } }) {
                  SToggleGroupItem({ value: 'default', text: $r('app.string.sort_default') })
                  SToggleGroupItem({ value: 'title', text: $r('app.string.sort_alpha') })
                  SToggleGroupItem({ value: 'artist', text: $r('app.string.sort_artist') })
                }
                SButton({ icon: 'download', text: $r('app.string.download_batch'), variant: 'secondary',
                  disabled: !this.model.offline.ready || this.model.offline.batching || !this.items.length })
                  .onClick(() => this.pick())
                if (this.model.shelf.netScope() && this.model.results.query.parent?.kind === 'playlists' &&
                  this.model.results.query.parent.provider === 'netease') {
                  CloudPanel({ shelf: this.model.shelf, service: this.model.net, list: this.model.results.query.parent,
                    changed: () => { this.menu = false; this.model.navigate('library') } })
                }
              }.width('100%').alignItems(HorizontalAlign.Start).padding(4)
            }.width('100%').constraintSize({ maxHeight: '60%' })
          }
        }
      }
    }.width('100%').padding(this.model.filtering || this.model.filter ? 6 : 0)
  }
}
