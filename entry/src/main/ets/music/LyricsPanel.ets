import { WordSweep } from './WordSweep'
import { PlaybackTimeline } from './PlaybackTimeline'
import { LibraryState } from './LibraryState'
import { curves } from '@kit.ArkUI'
import { LyricOptions } from './LyricOptions'
import { SSheet, SSheetContent, SSheetTitle, SAlert, SButton, SparkAnim, SparkUI } from '@ospark/sparkui'
import { LineCue, WordCue } from './Lyrics'
import { MusicModel } from './MusicModel'

@ComponentV2
export struct LyricsPanel {
  @Param @Require model: MusicModel
  @Param controls: boolean = true
  @Event chooseDesk: () => void = () => {}
  @Event openStage: () => void = () => {}
  @Param rhythm: boolean = false
  @Local private bass: number = 0
  @Local private mids: number = 0
  @Local private treble: number = 0
  @Local private pulse: number = 0
  private timer: number = -1

  @Monitor('rhythm', 'model.foreground', 'model.playback', 'model.lines', 'browsing')
  syncMeter(): void {
    if (!this.attached || !this.rhythm || this.browsing || !this.model.foreground ||
      !this.model.lines.length || this.model.playback.phase !== 'playing') {
      this.stopMeter()
      return
    }
    if (this.timer !== -1) { return }
    this.model.dynamics.subscribe(this.getUniqueId(), true)
    this.timer = setInterval(() => {
      const meter = this.model.dynamics
      this.pulse = meter.tick()
      this.bass = meter.bands[0]
      this.mids = meter.bands[1]
      this.treble = meter.bands[2]
    }, 50)
  }

  private stopMeter(): void {
    if (this.timer === -1) { return }
    clearInterval(this.timer)
    this.timer = -1
    this.model.dynamics.subscribe(this.getUniqueId(), false)
    this.bass = 0
    this.mids = 0
    this.treble = 0
    this.pulse = 0
  }

  aboutToDisappear(): void {
    this.attached = false
    this.stopMeter()
  }
  @Local private browsing: boolean = false
  private viewport: number = 0
  private scroll: Scroller = new Scroller()
  private attached: boolean = false

  @Monitor('model.activeLine')
  follow(): void {
    if (this.attached && !this.browsing && this.model.activeLine >= 0) {
      const style = this.model.style
      const index = this.model.activeLine
      if (!style.still && this.viewport > 0 && SparkAnim.duration(SparkUI.theme, 'lyrics', 'normal') > 0) {
        try {
          const row = this.scroll.getItemRect(index)
          if (row.height > 0) {
            const target = this.scroll.currentOffset().yOffset + row.y + (row.height - this.viewport) / 2
            this.scroll.scrollTo({ xOffset: 0, yOffset: Math.max(0, target),
              animation: { curve: curves.interpolatingSpring(0, style.mass, style.stiffness, style.damping) } })
            return
          }
        } catch {
          if (!this.attached) { return }
        }
      }
      // A jump can target an unmeasured row outside the virtual list.
      this.scroll.scrollToIndex(index, false, ScrollAlign.CENTER)
    }
  }

  @Local options: boolean = false

  private message(): Resource {
    if (this.model.lyricState === 'error') { return $r('app.string.lyric_problem') }
    if (this.model.lyricState === 'empty') { return $r('app.string.lyric_none') }
    if (this.model.playback.phase === 'paused') { return $r('app.string.lyric_start') }
    if (this.model.playback.phase === 'failed') { return $r('app.string.play_failed') }
    return $r('app.string.fetching')
  }

  @Builder
  line(record: RepeatItem<LineCue>) {
    Column({ space: 6 }) {
      if (record.index === this.model.activeLine && record.item.words.length > 0 &&
        this.model.style.sweep && !this.model.style.still && !this.model.style.reduceMotion) {
        WordSweep({ model: this.model, cue: record.item })
      } else if (record.index === this.model.activeLine && record.item.words.length > 0) {
        Text() {
          ForEach(record.item.words, (word: WordCue) => {
            Span(word.text).fontColor(word.start <= this.model.playback.position ?
              SparkUI.theme.colors.primary : $r('app.color.muted'))
          }, (word: WordCue, i: number) => word.start + ':' + i + ':' + word.text)
        }.textAlign(this.model.style.centered ? TextAlign.Center : TextAlign.Start)
        .fontSize(this.model.style.size).fontWeight(FontWeight.Bold).width('100%')
      } else {
        Text(record.item.text).width('100%').textAlign(this.model.style.centered ? TextAlign.Center : TextAlign.Start)
          .fontSize(this.model.style.size - (record.index === this.model.activeLine ? 0 : 3))
          .fontWeight(record.index === this.model.activeLine ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(record.index === this.model.activeLine ? SparkUI.theme.colors.primary : $r('app.color.muted'))
      }
      if ((this.model.style.secondary === 1 && record.item.translation) || (this.model.style.secondary === 2 && record.item.phonetic)) {
        Text(this.model.style.secondary === 1 ? record.item.translation : record.item.phonetic)
          .textAlign(this.model.style.centered ? TextAlign.Center : TextAlign.Start)
          .fontSize(this.model.style.size * 0.68).fontColor($r('app.color.muted')).width('100%')
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: this.model.style.size * this.model.style.gap / 100,
      bottom: this.model.style.size * this.model.style.gap / 100, left: 12, right: 12 })
    .opacity(record.index === this.model.activeLine ? 1 : 0.72).animation(this.model.style.still ? null : SparkAnim.attr(SparkUI.theme, 'lyrics', 'normal'))
    .scale({ x: record.index === this.model.activeLine ? 1 + this.pulse * 0.02 + this.bass * 0.015 : 1,
      y: record.index === this.model.activeLine ? 1 + this.pulse * 0.02 + this.bass * 0.015 : 1 })
    .translate({ y: record.index === this.model.activeLine ? -this.mids * 3 : 0 })
    .animation(this.model.style.still ? null : SparkAnim.attr(SparkUI.theme, 'lyrics', 'fast'))
    .accessibilityGroup(true).focusable(true).onClick(() => {
      this.browsing = false
      this.model.transport.seek(record.item.start)
    })
  }

  private level(band: string): number {
    return band === 'bass' ? this.bass : band === 'mids' ? this.mids : this.treble
  }

  @Builder
  bar(band: string) {
    Column().width(5).height(3 + this.level(band) * 17).borderRadius(3)
      .backgroundColor(SparkUI.theme.colors.primary).opacity(0.46 + this.level(band) * 0.54)
      .animation(this.model.style.still ? null : SparkAnim.attr(SparkUI.theme, 'lyrics', 'fast'))
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 6 }) {
        SButton({ icon: 'chevron-left', variant: 'ghost', sizing: 'icon-sm' })
          .accessibilityText($r('app.string.return_results'))
          .onClick(() => this.model.toggleLyrics())
        Text(this.model.playback.track?.title ?? $r('app.string.lyrics'))
          .layoutWeight(1).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.model.windows.lyrics.active) {
          SButton({ icon: 'layout-grid', sizing: 'icon-sm', variant: 'ghost' })
            .accessibilityText($r('app.string.desk_switch')).onClick(() => this.chooseDesk())
        }
        if (this.browsing) {
          SButton({ icon: 'music', variant: 'secondary', sizing: 'icon-sm' })
            .accessibilityText($r('app.string.lyric_follow'))
            .onClick(() => { this.browsing = false; this.follow() })
        }
        SButton({ icon: 'ellipsis', sizing: 'icon', variant: 'ghost' })
          .accessibilityText($r('app.string.player_more')).onClick(() => { this.options = true })
        SSheet({ open: this.options!! }) {
          SSheetContent({ side: 'bottom', tokens: { radius: 24 } }) {
            SSheetTitle({ text: $r('app.string.settings_lyrics') })
            Scroll() {
              Column({ space: 18 }) {
                SButton({ icon: this.model.windows.lyrics.active ? 'minimize' : 'maximize', variant: 'outline',
                  text: this.model.windows.lyrics.active ? $r('app.string.lyric_shrink') : $r('app.string.lyric_land') })
                  .onClick(() => {
                    this.options = false
                    if (this.model.windows.lyrics.active) { this.model.windows.lyrics.leave() }
                    else { this.model.windows.lyrics.enter(this.model.windows.stage) }
                  })
                LyricOptions({ music: this.model })
              }.width('100%').alignItems(HorizontalAlign.Start).padding(6)
            }.width('100%').constraintSize({ maxHeight: '52%' })
          }
        }
      }.width('100%')
      if (this.model.windows.lyrics.limited) {
        SAlert({ compact: true, variant: 'warning', description: $r('app.string.lyric_orientation_error'),
          actionLabel: $r('app.string.account_retry'), onAction: () => this.model.windows.lyrics.leave() })
      }
      if (this.rhythm && this.model.lines.length) {
        Row({ space: 4 }) {
          this.bar('treble')
          this.bar('mids')
          this.bar('bass')
          this.bar('mids')
          this.bar('treble')
        }.height(20).opacity(this.browsing ? 0 : 1).accessibilityLevel('no')
      }
      if (this.model.lines.length) {
        List({ scroller: this.scroll, initialIndex: Math.max(0, this.model.activeLine) }) {
          Repeat<LineCue>(this.model.lines)
            .each((record: RepeatItem<LineCue>) => {
              ListItem() { this.line(record) }
            })
            .key((cue: LineCue, index: number) => cue.start + ':' + index + ':' + cue.text)
            .virtualScroll({ totalCount: this.model.lines.length })
        }.layoutWeight(1).width('100%').scrollBar(BarState.Off)
        .onSizeChange((_, size) => { this.viewport = Number(size.height); this.follow() })
        .onAppear(() => { this.attached = true; this.follow(); this.syncMeter() })
        .onDisAppear(() => { this.attached = false; this.browsing = false; this.stopMeter() })
        .onTouch((event: TouchEvent) => { if (event.type === TouchType.Move) { this.browsing = true } })
      } else {
        Blank()
        LibraryState({ message: this.message(), icon: 'music', loading: this.model.lyricState === 'loading',
          action: this.model.lyricState === 'error' ? $r('app.string.account_retry') : undefined,
          activate: () => this.model.fetchLyrics() })
        Blank()
      }
      if (this.controls) {
        PlaybackTimeline({ model: this.model })
        Row() {
          if (!this.model.windows.lyrics.active) {
            SButton({ icon: 'activity', variant: 'ghost', sizing: 'icon-sm' })
              .accessibilityText($r('app.string.stage_title')).onClick(() => this.openStage())
          }
          SButton({ icon: 'skip-back', variant: 'ghost', sizing: 'icon-sm',
            disabled: !this.model.neighbor(-1) }).accessibilityText($r('app.string.prev_song'))
            .onClick(() => this.model.transport.step(-1))
          SButton({ icon: this.model.playback.phase === 'playing' ? 'pause' : 'play', sizing: 'icon-lg',
            loading: this.model.playback.phase === 'loading' })
            .accessibilityText(this.model.playback.phase === 'playing' ? $r('app.string.pause_music') : $r('app.string.play_music'))
            .onClick(() => this.model.transport.toggle())
          SButton({ icon: 'skip-forward', variant: 'ghost', sizing: 'icon-sm',
            disabled: !this.model.neighbor(1) }).accessibilityText($r('app.string.next_song'))
            .onClick(() => this.model.transport.step(1))
          if (!this.model.windows.lyrics.active) {
            SButton({ icon: 'list', variant: 'ghost', sizing: 'icon-sm' })
              .accessibilityText($r('app.string.queue_title')).onClick(() => this.model.toggleQueue())
          }
        }.width('100%').constraintSize({ maxWidth: 380 }).justifyContent(FlexAlign.SpaceEvenly)
      }
    }.width('100%').height('100%')
  }
}
