import { SButton, SparkAnim, SparkUI } from '@ospark/sparkui'
import { Entry, identity } from './Catalog'
import { MusicModel } from './MusicModel'
import { CoverArt } from './CoverArt'
import { PlaybackTimeline } from './PlaybackTimeline'
import { HeartButton } from './HeartButton'

@ComponentV2
export struct RecordRack {
  @Param @Require model: MusicModel
  @Event favorite: () => void = () => {}
  @Local tracks: Entry[] = []
  @Local side: number = 104
  private rail: Scroller = new Scroller()
  private wall: Scroller = new Scroller()
  private revision: number = -1
  private center: number = -1
  private dragging: boolean = false
  private last: number = -1

  @Computed
  get vinyl(): boolean {
    return this.model.style.rack === 'disc' || this.model.style.rack === 'off'
  }

  aboutToAppear(): void { this.refresh() }

  @Monitor('model.playback')
  refresh(): void {
    const index = this.model.playback.index
    if (this.revision !== this.model.transport.queueRevision) {
      this.revision = this.model.transport.queueRevision
      this.tracks = this.model.transport.entries()
      this.dragging = false
    }
    if (index !== this.last) {
      const follow = this.last >= 0 && !this.dragging
      this.last = index
      if (follow) { this.locate() }
    }
  }

  private locate(): void {
    if (this.last < 0 || this.last >= this.tracks.length) { return }
    const grid = this.model.style.rack === 'grid'
    const view = grid ? this.wall : this.rail
    view.scrollToIndex(this.last, false, ScrollAlign.CENTER)
  }

  private select(index: number): void {
    this.dragging = false
    if (this.revision !== this.model.transport.queueRevision || !this.tracks[index]?.playable ||
      index === this.model.playback.index) { return }
    this.model.transport.jump(index)
  }

  private cycle(): void {
    this.dragging = false
    const style = this.model.style
    style.rack = this.vinyl ? 'cover' : style.rack === 'cover' ? 'grid' : 'disc'
    style.save()
  }

  @Builder
  tile(row: RepeatItem<Entry>) {
    Column({ space: 5 }) {
      Stack() {
        if (this.vinyl) {
          Column().width('100%').aspectRatio(1).borderRadius('50%').backgroundColor($r('app.color.vinyl'))
          ForEach([92, 84, 76, 68], (d: number) => {
            Column().width(d + '%').aspectRatio(1).borderRadius('50%')
              .border({ width: 1, color: $r('app.color.groove') })
          })
        }
        Stack() {
          CoverArt({ url: this.model.offline.coverFor(row.item, 240), radius: 0 })
        }.width(this.vinyl ? '60%' : '100%').aspectRatio(1)
        .borderRadius(this.vinyl ? '50%' : 12).clip(true)
      }.width('100%').aspectRatio(1)
      .border({ width: 2, color: row.index === this.model.playback.index ? SparkUI.theme.colors.primary : Color.Transparent,
        radius: this.vinyl ? '50%' : 12 })
      Text(row.item.title).fontSize(12).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        .fontColor(row.index === this.model.playback.index ? SparkUI.theme.colors.primary : $r('app.color.ink'))
    }.width('100%').opacity(row.index === this.model.playback.index ? 1 : 0.78)
    .animation(this.model.style.reduceMotion ? null : SparkAnim.attr(SparkUI.theme, 'player', 'fast'))
    .accessibilityGroup(true).accessibilitySelected(row.index === this.model.playback.index)
    .onClick(() => this.select(row.index))
  }

  build() {
    Column({ space: 6 }) {
      if (this.model.style.rack === 'grid') {
        Grid(this.wall) {
          Repeat<Entry>(this.tracks).each((row: RepeatItem<Entry>) => {
            GridItem() { this.tile(row) }
          }).key((song: Entry, index: number) => identity(song) + ':' + index)
            .virtualScroll({ totalCount: this.tracks.length })
        }.columnsTemplate('1fr 1fr 1fr 1fr 1fr').columnsGap(12).rowsGap(12)
        .width('100%').layoutWeight(1).onAppear(() => this.locate())
      } else {
        List({ scroller: this.rail, space: 14, initialIndex: Math.max(0, this.model.playback.index) }) {
          Repeat<Entry>(this.tracks).each((row: RepeatItem<Entry>) => {
            ListItem() { this.tile(row) }.width(this.side)
          }).key((song: Entry, index: number) => identity(song) + ':' + index)
            .virtualScroll({ totalCount: this.tracks.length })
        }.listDirection(Axis.Horizontal).scrollSnapAlign(ScrollSnapAlign.CENTER).scrollBar(BarState.Off)
        .width('100%').layoutWeight(1).onSizeChange((_, size) => {
          this.side = Math.max(40, Math.min(158, Number(size.height) - 25))
          if (!this.dragging) { this.locate() }
        })
        .onTouch((e: TouchEvent) => {
          if (e.type === TouchType.Move) { this.dragging = true }
          if (e.type === TouchType.Cancel) { this.dragging = false }
        })
        .onScrollIndex((first: number, last: number, center: number) => { this.center = center })
        .onScrollStop(() => { if (this.dragging) { this.select(this.center) } })
      }
      PlaybackTimeline({ model: this.model })
      Row() {
        SButton({ icon: 'sliders-horizontal', sizing: 'icon', variant: 'ghost' })
          .accessibilityText($r('app.string.rack_next')).onClick(() => this.cycle())
        SButton({ icon: 'skip-back', sizing: 'icon', variant: 'ghost', disabled: !this.model.neighbor(-1) })
          .accessibilityText($r('app.string.prev_song')).onClick(() => this.model.transport.step(-1))
        SButton({ icon: this.model.playback.phase === 'playing' ? 'pause' : 'play', sizing: 'icon-lg',
          loading: this.model.playback.phase === 'loading' })
          .accessibilityText(this.model.playback.phase === 'playing' ? $r('app.string.pause_music') : $r('app.string.play_music'))
          .onClick(() => this.model.transport.toggle())
        SButton({ icon: 'skip-forward', sizing: 'icon', variant: 'ghost', disabled: !this.model.neighbor(1) })
          .accessibilityText($r('app.string.next_song')).onClick(() => this.model.transport.step(1))
        if (this.model.playback.track?.provider !== 'local') {
          HeartButton({ model: this.model, toggle: () => this.favorite() })
        }
        SButton({ icon: 'list', sizing: 'icon', variant: 'ghost' })
          .accessibilityText($r('app.string.queue_title')).onClick(() => this.model.toggleQueue())
      }.width('100%').constraintSize({ maxWidth: 540 }).justifyContent(FlexAlign.SpaceEvenly)
    }.width('100%').height('100%').padding({ left: 18, right: 18, top: 10, bottom: 6 })
  }
}
