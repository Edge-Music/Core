import { pageMotion, detailMotion } from '../theme/PageMotion'
import { rackSplit, RackSplit } from '../system/Tabletop'
import { RecordRack } from './RecordRack'
import { DiscArt } from './DiscArt'
import { HeartButton } from './HeartButton'
import { PlayerActions } from './PlayerActions'
import { SParticleBurst } from '@ospark/sparkui'
import { vibrator } from '@kit.SensorServiceKit'
import { Statistics } from './Statistics'
import { Offline, Transfer } from './Offline'
import { CollectionPanel } from './CollectionPanel'
import { CloudPanel } from './CloudPanel'
import { Discovery } from './Discovery'
import { CoverArt } from './CoverArt'
import { DeskStage } from './DeskStage'
import { LyricsPanel } from './LyricsPanel'
import { LibraryState } from './LibraryState'
import { SSpinner, SAlert, SButton, SInput, SToggleGroup, SToggleGroupItem, SparkUI, SparkAnim } from '@ospark/sparkui'
import { Entry, identity } from './Catalog'
import { MusicModel } from './MusicModel'
import { LibraryLanding } from './LibraryLanding'
import { SPageTransition, SIcon, SparkColor } from '@ospark/sparkui'
import { PlaylistTools } from './PlaylistTools'
import { coverAction, dragRatio, playerWidth } from './StageLayout'
import { PlaybackTimeline, clock } from './PlaybackTimeline'

interface SongRowArgs {
  entry: Entry
  index: number
}

interface ArtworkArgs {
  entry: Entry
  size: number
}

@ComponentV2
export struct MusicPage {
  @Param @Require model: MusicModel
  @Param wide: boolean = false
  @Param hovering: boolean = false
  @Param creaseStart: number = 0
  @Param creaseEnd: number = 0
  @Event toggleRack: () => void = () => {}
  @Local private contentHeight: number = 560

  @Computed
  get splitScreen(): RackSplit {
    return rackSplit(this.contentHeight, this.creaseStart, this.creaseEnd)
  }
  @Param expanded: boolean = false
  @Param sample: boolean = false
  @Param rhythm: boolean = false
  @Event picked: (url: string, css: string) => void = () => {}
  @Event browse: () => void = () => {}
  @Event expand: () => void = () => {}
  @Event night: () => void = () => {}
  @Event rhythmStage: () => void = () => {}
  @Event settings: () => void = () => {}
  @Event services: () => void = () => {}
  @Local private stats: boolean = false
  @Event openSettings: (section: string) => void = () => {}
  @Local panel: string = ''
  @Local pulse: number = 0
  @Local folded: boolean = false

  @Computed
  get playlistKey(): string {
    const parent = this.model.results.query.parent
    return parent ? identity(parent) : this.model.shelf.selected
  }

  @Monitor('playlistKey', 'model.listOrder', 'model.filter')
  resetHeader(): void {
    this.folded = false
  }

  private collapseList(first: number): void {
    if ((first >= 2 && !this.folded) || (first === 0 && this.folded)) {
      SparkAnim.run(this.getUIContext(), SparkUI.theme, 'tabs', 'fast', () => { this.folded = first >= 2 })
    }
  }

  @Local artWidth: number = 320
  @Local artHeight: number = 212
  @Local shortPlayer: boolean = false
  @Computed
  get artSize(): number {
    const margin = this.model.style.neighbors && this.artWidth >= 270 && this.artHeight >= 100 ? 102 : 16
    return Math.max(1, Math.min(392, this.artWidth - margin, this.artHeight - 16))
  }
  @Local private paneWidth: number = 720
  @Local private dragging: boolean = false
  private initialWidth: number = 0
  private initialRatio: number = 0.42

  private swipe(event: GestureEvent): void {
    const action = coverAction(event.offsetX, event.offsetY, this.wide, this.expanded)
    if (action === 'previous' || action === 'next') {
      this.model.transport.step(action === 'previous' ? -1 : 1)
    } else if (action && !this.model.showingLyrics && !this.model.showingQueue) {
      this.expand()
    }
  }

  @Builder
  divider() {
    Stack() {
      Column().width(this.dragging ? 6 : 4).height(this.dragging ? 90 : 56).borderRadius(4)
        .backgroundColor(this.dragging ? SparkUI.theme.colors.primary : $r('app.color.muted'))
        .opacity(this.dragging ? 1 : 0.38).animation(SparkAnim.attr(SparkUI.theme, 'player', 'fast'))
    }.width(24).height('100%').accessibilityText($r('app.string.split_reset'))
    .onClick(() => { this.model.style.split = 0.42; this.model.style.save() })
    .gesture(PanGesture({ direction: PanDirection.Horizontal, distance: 4 })
      .onActionStart(() => {
        this.dragging = true
        this.initialRatio = this.model.style.split
        this.initialWidth = playerWidth(this.paneWidth, this.initialRatio)
      })
      .onActionUpdate((event: GestureEvent) => {
        this.model.style.split = dragRatio(this.paneWidth, this.initialWidth, this.model.style.playerLeft ? -event.offsetX : event.offsetX)
      })
      .onActionEnd(() => { this.dragging = false; this.model.style.save() })
      .onActionCancel(() => { this.dragging = false; this.model.style.split = this.initialRatio }))
  }
  private queueScroll: Scroller = new Scroller()
  // A search list and its detail can coexist briefly while one exits.
  private activeList?: Scroller

  @Monitor('model.results', 'model.showingQueue')
  top(): void {
    if (!this.activeList || this.model.showingQueue) { return }
    if (this.model.results.loading && !this.model.results.items.length) { this.activeList.scrollEdge(Edge.Top) }
  }

  private sourceLabel(owner: string): ResourceStr {
    const slot = this.model.sourceSlot(owner)
    return this.model.personal.aliases[slot] || $r('app.string.source_number', this.model.personal.slots.indexOf(slot) + 2)
  }

  private sizeLabel(bytes: number): Resource {
    return bytes >= 1048576 ? $r('app.string.offline_mib', (bytes / 1048576).toFixed(1)) :
      $r('app.string.offline_kib', String(Math.ceil(bytes / 1024)))
  }

  private modeLabel(): Resource {
    switch (this.model.playback.mode) {
      case 'single': return $r('app.string.mode_single')
      case 'loop': return $r('app.string.mode_loop')
      case 'shuffle': return $r('app.string.mode_shuffle')
      default: return $r('app.string.mode_sequence')
    }
  }

  @Builder
  artwork($$: ArtworkArgs) {
    Stack() {
      SymbolGlyph($r('sys.symbol.music_note_list')).fontSize($$.size * 0.42).fontColor([SparkUI.theme.colors.primary])
      if (this.model.offline.coverFor($$.entry, $$.size <= 48 ? 160 : 400)) {
        Image(this.model.offline.coverFor($$.entry, $$.size <= 48 ? 160 : 400)).width($$.size).height($$.size).objectFit(ImageFit.Cover)
      }
    }.width($$.size).height($$.size).borderRadius($$.size * 0.18).clip(true)
    .backgroundColor(SparkUI.theme.colors.muted).accessibilityLevel('no')
  }

  @Builder
  item($$: SongRowArgs) {
    Row({ space: 12 }) {
      this.artwork({ entry: $$.entry, size: 48 })
      Column({ space: 5 }) {
        Text($$.entry.title).fontSize(16).fontWeight(FontWeight.Medium)
          .fontColor(this.model.playback.track && identity(this.model.playback.track) === identity($$.entry) ?
            SparkUI.theme.colors.primary : $r('app.color.ink'))
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Row({ space: 6 }) {
          Text($$.entry.provider === 'local' ? $r('app.string.device_label') :
            $$.entry.provider === 'netease' ? $r('app.string.source_ncm') :
              this.sourceLabel($$.entry.owner)).maxLines(1).constraintSize({ maxWidth: '48%' }).textOverflow({ overflow: TextOverflow.Ellipsis })
            .fontSize(11).fontColor(SparkUI.theme.colors.primary)
          Text($$.entry.subtitle).fontSize(12).fontColor($r('app.color.muted')).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        }
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      if ($$.entry.kind !== 'songs') {
        SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([$r('app.color.muted')])
      } else if (!$$.entry.playable) {
        Text($r('app.string.unavailable')).fontSize(12).fontColor($r('app.color.muted'))
      } else if ($$.entry.duration > 0) {
        Column({ space: 4 }) {
          Text(clock($$.entry.duration)).fontSize(12).fontColor($r('app.color.muted'))
          if ($$.entry.offlineId && this.model.offline.sizes.has($$.entry.offlineId)) {
            Text(this.sizeLabel(this.model.offline.sizes.get($$.entry.offlineId) ?? 0)).fontSize(11).fontColor($r('app.color.muted'))
          }
        }.alignItems(HorizontalAlign.End)
      }
      if ($$.entry.kind === 'songs') {
        SButton({ icon: 'ellipsis', variant: 'ghost', sizing: 'icon-sm', disabled: !this.model.shelf.ready })
          .accessibilityText($r('app.string.song_options')).onClick(() => this.model.shelf.inspect($$.entry))
      }
    }.width('100%').padding({ top: 9, bottom: 9, left: 12, right: 12 })
    .opacity($$.entry.playable ? 1 : 0.55).focusable(true)
    .onClick(() => this.model.activate($$.entry, $$.index))
  }

  @Builder
  queueView() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        SButton({ icon: 'chevron-left', variant: 'ghost', sizing: 'icon-sm' })
          .accessibilityText($r('app.string.dismiss_queue')).onClick(() => this.model.toggleQueue())
        Text($r('app.string.queue_title')).layoutWeight(1).fontSize(17).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
        Text((this.model.playback.index + 1) + ' / ' + this.model.playback.total).fontSize(13).fontColor($r('app.color.muted'))
        SButton({ text: $r('app.string.queue_locate'), variant: 'ghost', sizing: 'sm', disabled: this.model.playback.index < 0 })
          .accessibilityText($r('app.string.queue_locate'))
          .onClick(() => this.queueScroll.scrollToIndex(this.model.playback.index, !this.model.style.still, ScrollAlign.CENTER))
      }.width('100%')
      if (this.model.radio.busy) {
        SSpinner({ sizing: 20, label: $r('app.string.radio_loading') })
      } else if (this.model.radio.failed && this.model.playback.phase === 'playing') {
        SAlert({ compact: true, variant: 'info', description: $r('app.string.radio_empty'),
          actionLabel: $r('app.string.account_retry'), onAction: () => this.model.fillRadio(true) })
      }
      List({ scroller: this.queueScroll, initialIndex: Math.max(0, this.model.playback.index) }) {
        Repeat<Entry>(this.model.queue)
          .each((record: RepeatItem<Entry>) => {
            ListItem() { this.item({ entry: record.item, index: record.index }) }
              .backgroundColor(record.index === this.model.playback.index ? SparkUI.theme.colors.muted : $r('app.color.surface'))
          })
          .key((entry: Entry, index: number) => identity(entry) + ':' + index)
          .virtualScroll({ totalCount: this.model.queue.length })
      }.layoutWeight(1).width('100%').borderRadius(18)
    }.width('100%').height('100%')
  }

  @Builder
  carousel(title: Resource, charts: boolean) {
    if ((charts ? this.model.discovery.charts : this.model.discovery.picks).items.length > 0) {
      Column({ space: 10 }) {
        Text(title).fontWeight(FontWeight.Bold).fontSize(19).fontColor($r('app.color.ink'))
        List({ space: 12 }) {
          ForEach((charts ? this.model.discovery.charts : this.model.discovery.picks).items.slice(0, 40), (item: Entry) => {
            ListItem() {
              Column({ space: 6 }) {
                this.artwork({ entry: item, size: 124 })
                Text(item.title).fontSize(14).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
                  .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(item.provider === 'netease' ? $r('app.string.source_ncm') : $r('app.string.source_omsp'))
                  .fontSize(11).fontColor($r('app.color.muted'))
              }.width(124).alignItems(HorizontalAlign.Start).focusable(true).accessibilityGroup(true)
              .onClick(() => this.model.detail(item))
            }
          }, (item: Entry) => JSON.stringify([identity(item), item.title, item.cover]))
        }.listDirection(Axis.Horizontal).scrollBar(BarState.Off).width('100%').height(200)
      }.alignItems(HorizontalAlign.Start).width('100%')
    }
  }

  @Builder
  discovery(home: Discovery) {
    List({ space: 14 }) {
      ListItem() {
        Column({ space: 12 }) {
          Row({ space: 12 }) {
            if (this.model.homeTracks.length) {
              this.artwork({ entry: this.model.homeTracks[0], size: 78 })
            }
            Column({ space: 6 }) {
              Text($r('app.string.rec_tracks')).fontSize(24).fontColor($r('app.color.ink')).fontWeight(FontWeight.Bold)
              Text(home.mode === 'daily' ? $r('app.string.rec_explain_daily') :
                home.mode === 'fresh' ? $r('app.string.rec_explain_fresh') : $r('app.string.rec_explain_familiar'))
                .fontColor($r('app.color.muted')).fontSize(13)
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            if (this.model.homeTracks.length) {
              SButton({ icon: 'play', sizing: 'icon-lg' })
              .accessibilityText($r('app.string.songs_all')).onClick(() => this.model.playAll(this.model.homeTracks, home.mode))
            }
          }.width('100%')
          if (home.daily.items.length || home.mix.items.length) {
          SToggleGroup({ spacing: 8, variant: 'outline', value: [home.mode], deselectable: false, wrap: true, sizing: 'sm',
            onValueChange: (values: string[]) => { home.mode = values[0] } }) {
            SToggleGroupItem({ value: 'daily', text: $r('app.string.rec_daily') })
            SToggleGroupItem({ value: 'fresh', text: $r('app.string.rec_fresh') })
            SToggleGroupItem({ value: 'familiar', text: $r('app.string.rec_familiar') })
          }
          }
          if (home.daily.loading || home.mix.loading) {
            if (!this.model.homeTracks.length) {
              LibraryState({ message: $r('app.string.fetching'), loading: true })
            } else {
              SSpinner({ sizing: 20, label: $r('app.string.fetching') })
            }
          } else if (!home.daily.failed.length && !home.mix.failed.length && !this.model.homeTracks.length) {
            if (!home.daily.connected && !home.mix.connected) {
              LibraryState({ message: $r('app.string.connect_music'), icon: 'settings',
                action: $r('app.string.services'), activate: () => this.services() })
            } else {
              LibraryState({ message: $r('app.string.rec_empty'), icon: 'play' })
            }
          }
          if (home.daily.failed.length || home.picks.failed.length || home.charts.failed.length || home.mix.failed.length) {
            SAlert({ compact: true, variant: 'warning', description: $r('app.string.rec_partial'),
              actionLabel: $r('app.string.account_retry'), onAction: () => home.start() })
          }
        }.width('100%').padding(16).borderRadius(22).clip(true).alignItems(HorizontalAlign.Start)
          .backgroundColor(SparkColor.mix(SparkUI.theme.colors.card, SparkUI.theme.colors.primary,
            SparkUI.theme.isDark ? 0.18 : 0.10))
      }
      ListItem() {
        Row({ space: 8 }) {
          SButton({ icon: 'chart-bar', text: $r('app.string.listening_title'), sizing: 'sm', variant: 'ghost' })
            .onClick(() => { this.stats = false; this.model.navigate('history') })
          Blank()
          if (this.model.listening.tracks.length) {
            Text($r('app.string.listening_unique')).fontSize(12).fontColor($r('app.color.muted'))
            Text(String(this.model.listening.tracks.length)).fontSize(14).fontColor(SparkUI.theme.colors.primary)
          }
        }.width('100%').padding({ right: 12 })
      }
      ForEach(this.model.homeTracks.slice(0, 3), (song: Entry, index: number) => {
        ListItem() { this.item({ entry: song, index: index }) }
      }, (song: Entry, index: number) => JSON.stringify([song, index]))
      if (home.picks.items.length) {
        ListItem() { this.carousel($r('app.string.rec_lists'), false) }
      }
      if (home.charts.items.length) {
        ListItem() { this.carousel($r('app.string.rec_charts'), true) }
      }
      if (this.model.homeTracks.length > 3) {
        ListItem() {
          Text($r('app.string.rec_more')).fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
        }
      }
      Repeat<Entry>(this.model.homeTracks.slice(3))
        .each((record: RepeatItem<Entry>) => {
          ListItem() { this.item({ entry: record.item, index: record.index + 3 }) }
        })
        .key((song: Entry) => identity(song))
        .virtualScroll({ totalCount: Math.max(0, this.model.homeTracks.length - 3) })
    }.height('100%').width('100%').scrollBar(BarState.Off)
  }

  @Builder
  playlistHeader() {
    Row({ space: 12 }) {
      SButton({ icon: 'chevron-left', variant: 'ghost', sizing: 'icon-sm' })
        .accessibilityText($r('app.string.return_results')).onClick(() => this.model.back())
      Stack() {
        SIcon({ name: this.model.shelf.selected === 'hearts' ? 'heart' : 'music', sizing: 30, color: SparkUI.theme.colors.primary })
        if (this.listArtwork) {
          Image(this.listArtwork).width('100%').height('100%').objectFit(ImageFit.Cover)
        }
      }.width(this.folded ? 36 : 66).height(this.folded ? 36 : 66).borderRadius(this.folded ? 10 : 16).backgroundColor(SparkColor.alpha(SparkUI.theme.colors.primary, 0.12)).clip(true)
      Column({ space: 7 }) {
        Text(this.model.results.query.parent?.title ?? (this.model.shelf.selected === 'hearts' ?
          $r('app.string.local_hearts') : this.model.localName)).fontColor($r('app.color.ink'))
          .fontWeight(FontWeight.Bold).fontSize(this.folded ? 16 : 19).maxLines(this.folded ? 1 : 2).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (!this.folded) {
          Text($r('app.string.list_total', this.model.results.query.parent ?
            this.model.visibleResults.length : this.model.localTracks.length)).fontSize(13).fontColor($r('app.color.muted'))
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      SButton({ icon: 'play', sizing: 'icon', disabled: !(this.model.results.query.parent ?
        this.model.visibleResults.length : this.model.localTracks.length) })
        .accessibilityText($r('app.string.songs_all')).onClick(() => this.model.playAll(this.model.results.query.parent ?
          this.model.visibleResults : this.model.localTracks))
    }.width('100%').padding({ left: 4, right: 14, top: this.folded ? 6 : 14, bottom: this.folded ? 6 : 14 }).borderRadius(22)
      .backgroundColor(SparkColor.mix(SparkUI.theme.colors.card, SparkUI.theme.colors.primary,
        SparkUI.theme.isDark ? 0.18 : 0.10))
  }

  @Computed
  get listArtwork(): string {
    const parent = this.model.results.query.parent
    if (parent) {
      const match = /^cover:\/\/(\d+)$/.exec(parent.cover)
      return this.model.offline.coverFor(parent, 256) ||
        this.model.offline.coverFor(this.model.results.items[match ? Number(match[1]) : 0] ?? this.model.results.items[0], 256)
    }
    return this.model.offline.coverFor(this.model.shelf.lists.find(list => list.id === this.model.shelf.selected)?.tracks[0], 256)
  }

  @Builder
  localList() {
    Column({ space: 10 }) {
      this.playlistHeader()
      PlaylistTools({ model: this.model, items: this.model.localTracks })
      if (this.model.shelf.selected === 'hearts') {
        Text($r('app.string.heart_detail')).fontSize(14).fontColor($r('app.color.muted'))
      }
      if (!this.model.localTracks.length) {
        LibraryState({ message: this.model.filter ? $r('app.string.no_match') : $r('app.string.local_empty'),
          icon: this.model.filter ? 'search' : 'folder' })
      }
      List() {
        Repeat<Entry>(this.model.localTracks)
          .each((record: RepeatItem<Entry>) => {
            ListItem() { this.item({ entry: record.item, index: record.index }) }
          })
          .key((song: Entry) => identity(song))
          .virtualScroll({ totalCount: this.model.localTracks.length })
      }.layoutWeight(1).width('100%').onScrollIndex((first: number) => this.collapseList(first))
    }.width('100%').height('100%')
  }

  private taskLabel(phase: string): Resource {
    switch (phase) {
      case 'running': return $r('app.string.offline_loading')
      case 'paused': return $r('app.string.offline_paused')
      case 'failed': return $r('app.string.offline_failed')
      case 'queued': return $r('app.string.offline_pending')
      default: return $r('app.string.offline_save')
    }
  }

  @Builder
  task(job: Transfer) {
    Row({ space: 8 }) {
      Column({ space: 5 }) {
        Text(job.record.song.title).fontColor($r('app.color.ink')).fontWeight(FontWeight.Medium)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.taskLabel(job.phase)).fontColor($r('app.color.muted')).fontSize(12)
        if (job.phase === 'running') {
          Progress({ value: job.progress, total: 100, type: ProgressType.Linear })
            .color(SparkUI.theme.colors.primary).width('100%')
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (job.phase === 'running' || job.phase === 'queued') {
        SButton({ icon: 'pause', variant: 'ghost', sizing: 'icon-sm' })
          .accessibilityText($r('app.string.offline_pause')).onClick(() => this.model.offline.pause(job))
      } else if (job.phase === 'paused' || job.phase === 'failed') {
        SButton({ icon: 'refresh-cw', variant: 'ghost', sizing: 'icon-sm' })
          .accessibilityText($r('app.string.offline_resume')).onClick(() => this.model.offline.resume(job))
      }
      SButton({ icon: 'x', variant: 'ghost', sizing: 'icon-sm', disabled: ['saving', 'preparing'].includes(job.phase) })
        .accessibilityText($r('app.string.offline_cancel')).onClick(() => this.model.offline.cancel(job))
    }.width('100%').padding(12).borderRadius(16).backgroundColor($r('app.color.surface'))
  }

  @Builder
  offlinePanel(library: Offline) {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        SButton({ icon: 'chevron-left', variant: 'ghost', sizing: 'icon-sm' })
          .accessibilityText($r('app.string.return_results')).onClick(() => this.model.back())
        Text($r('app.string.device_music')).layoutWeight(1).fontSize(19)
          .fontColor($r('app.color.ink')).fontWeight(FontWeight.Bold)
        if (library.missingArt || library.repairing) {
          SButton({ text: $r('app.string.art_repair'), sizing: 'sm', variant: 'ghost', loading: library.repairing })
            .onClick(async () => {
              const count = await library.repairArt()
              try {
                this.getUIContext().getPromptAction().showToast({ message: $r('app.string.art_repaired', count, library.missingArt) })
              } catch {}
            })
        }
        SButton({ icon: 'plus', text: $r('app.string.offline_import'), sizing: 'sm',
          loading: library.importing, disabled: !library.ready || library.importing }).onClick(() => {
            const context = this.getUIContext().getHostContext()
            if (context) { library.choose(context) }
          })
      }.width('100%')
      if (library.removing) {
        Text(library.removing.title).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
        Text($r('app.string.offline_confirm')).fontSize(14).fontColor($r('app.color.muted'))
        Row({ space: 10 }) {
          SButton({ text: $r('app.string.account_cancel'), variant: 'secondary', sizing: 'sm' })
            .onClick(() => { library.removing = undefined })
          if (this.model.playback.track && identity(this.model.playback.track) === identity(library.removing)) {
            Text($r('app.string.offline_in_use')).fontSize(13).fontColor($r('app.color.muted'))
          } else {
            SButton({ text: $r('app.string.offline_remove'), variant: 'destructive', sizing: 'sm' })
              .onClick(() => library.remove())
          }
        }
      } else {
        Row({ space: 8 }) {
          SInput({ value: library.query, clearable: true, placeholder: $r('app.string.offline_search'),
            onValueChange: (v: string) => { library.query = v } }).layoutWeight(1)
          SButton({ icon: 'play', sizing: 'icon-sm', disabled: !library.tracks.length })
            .accessibilityText($r('app.string.songs_all')).onClick(() => this.model.playAll(library.tracks))
        }.width('100%').padding(6)
        List({ space: 6 }) {
          if (library.issue) {
            ListItem() { SAlert({ compact: true, variant: 'warning', description: $r('app.string.offline_error') }) }
          }
          if (library.tasks.length) {
            ListItem() {
              Row({ space: 8 }) {
                SButton({ text: $r('app.string.batch_pause'), sizing: 'sm', variant: 'secondary' })
                  .onClick(() => library.pauseAll())
                SButton({ text: $r('app.string.batch_resume'), sizing: 'sm', variant: 'secondary' })
                  .onClick(() => library.resumeAll())
              }
            }
            ListItem() { Text($r('app.string.offline_note')).fontSize(13).fontColor($r('app.color.muted')) }
          }
          ForEach(library.tasks, (job: Transfer) => {
            ListItem() { this.task(job) }
          }, (job: Transfer) => job.record.id)
          if (!library.tracks.length) {
            ListItem() {
              LibraryState({ message: library.query ? $r('app.string.offline_empty') : $r('app.string.offline_hint'),
                icon: 'download', loading: !library.ready && !library.issue })
            }
          }
          Repeat<Entry>(library.tracks)
            .each((record: RepeatItem<Entry>) => {
              ListItem() {
                Row() {
                  Column() { this.item({ entry: record.item, index: record.index }) }.layoutWeight(1)
                  SButton({ icon: 'mic', sizing: 'icon-sm', variant: 'ghost', disabled: library.importing })
                    .accessibilityText($r('app.string.lrc_import'))
                    .onClick(async () => {
                      const context = this.getUIContext().getHostContext()
                      const song = record.item
                      if (context && await library.attachLrc(context, song) &&
                        song.offlineId === this.model.playback.track?.offlineId) { this.model.fetchLyrics() }
                    })
                  SButton({ icon: 'trash', sizing: 'icon-sm', variant: 'ghost' })
                    .accessibilityText($r('app.string.offline_remove'))
                    .onClick(() => { library.removing = record.item })
                }.width('100%')
              }
            }).key((song: Entry) => song.offlineId ?? identity(song)).virtualScroll({ totalCount: library.tracks.length })
        }.width('100%').layoutWeight(1)
      }
    }.width('100%').height('100%')
  }

  @Builder
  journal() {
    Column({ space: 12 }) {
      Row({ space: 10 }) {
        SButton({ icon: 'chevron-left', variant: 'ghost', sizing: 'icon-sm' })
          .accessibilityText($r('app.string.return_results')).onClick(() => this.model.back())
        Text($r('app.string.listening_title')).fontWeight(FontWeight.Bold).fontSize(21)
          .fontColor($r('app.color.ink')).layoutWeight(1)
        SButton({ icon: 'trash', sizing: 'icon-sm', variant: 'ghost', disabled: !this.model.listening.tracks.length })
          .accessibilityText($r('app.string.history_clear')).onClick(() => {
            this.model.listening.removing = undefined
            this.model.listening.clearing = true
          })
        SButton({ icon: 'play', sizing: 'icon-sm', disabled: !this.model.listening.tracks.length })
          .accessibilityText($r('app.string.songs_all')).onClick(() => this.model.playAll(this.model.listening.tracks))
      }.width('100%')
      SToggleGroup({ spacing: 8, variant: 'outline', value: [this.stats ? 'stats' : 'recent'], deselectable: false, wrap: true,
        onValueChange: (values: string[]) => { this.stats = values[0] === 'stats' } }) {
        SToggleGroupItem({ value: 'recent', text: $r('app.string.listening_history') })
        SToggleGroupItem({ value: 'stats', text: $r('app.string.listening_summary') })
      }
      if (this.model.listening.issue || this.model.shelf.status === 'read') {
        SAlert({ compact: true, variant: 'warning', description: this.model.listening.issue === 'write' ?
          $r('app.string.listening_write') : $r('app.string.listening_read') })
      }
      if (this.model.listening.clearing || this.model.listening.removing) {
        Column({ space: 12 }) {
          if (this.model.listening.removing) {
            Text(this.model.listening.removing.title).fontColor($r('app.color.ink')).fontWeight(FontWeight.Bold)
          }
          Text(this.model.listening.clearing ? $r('app.string.history_confirm_all') : $r('app.string.history_confirm_song'))
            .fontSize(15).fontColor($r('app.color.muted'))
          Row({ space: 8 }) {
            SButton({ text: $r('app.string.account_cancel'), variant: 'secondary', sizing: 'sm' })
              .onClick(() => this.model.listening.cancelRemoval())
            SButton({ text: $r('app.string.history_confirm'), variant: 'destructive', sizing: 'sm' })
              .onClick(() => this.model.listening.erase())
          }
        }.padding(16).width('100%').backgroundColor($r('app.color.surface')).borderRadius(20)
      } else if (!this.model.listening.tracks.length) {
        if (this.model.listening.ready && this.model.shelf.ready) {
          LibraryState({ message: $r('app.string.listening_empty'), icon: 'chart-bar' })
        } else if (!this.model.listening.issue) {
          LibraryState({ message: $r('app.string.fetching'), loading: true })
        }
      } else if (this.stats) {
        Column() { Statistics({ totals: this.model.listening.totals }) }.width('100%').layoutWeight(1)
          .transition(pageMotion('tabs', 8))
      } else {
        Row() {
          Text($r('app.string.listening_unique')).fontColor($r('app.color.muted')).layoutWeight(1)
          Text(String(this.model.listening.tracks.length)).fontColor(SparkUI.theme.colors.primary)
        }.width('100%').padding({ left: 12, right: 12 })
        List() {
          Repeat<Entry>(this.model.listening.tracks)
            .each((record: RepeatItem<Entry>) => {
              ListItem() {
                Row() {
                  Column() { this.item({ entry: record.item, index: record.index }) }.layoutWeight(1)
                  SButton({ icon: 'trash', sizing: 'icon-sm', variant: 'ghost' })
                    .accessibilityText($r('app.string.history_delete'))
                    .onClick(() => { this.model.listening.removing = record.item })
                }.width('100%').padding({ right: 8 })
              }
            })
            .key((song: Entry) => identity(song))
            .virtualScroll({ totalCount: this.model.listening.tracks.length })
        }.layoutWeight(1).width('100%').borderRadius(18).backgroundColor($r('app.color.surface'))
          .transition(pageMotion('tabs', 6))
      }
    }.width('100%').height('100%')
  }

  @Builder
  hub(key: string) {
    Column() {
      if (key === 'cloud-detail') {
        this.browser(key, new Scroller())
      } else if (key === 'mine' || (key === 'home' &&
        !this.model.discovery.daily.loading && !this.model.discovery.mix.loading &&
        !this.model.discovery.daily.connected && !this.model.discovery.mix.connected &&
        !this.model.discovery.daily.failed.length && !this.model.discovery.mix.failed.length)) {
        LibraryLanding({ model: this.model, mine: key === 'mine', services: () => this.services(),
          open: (key: string) => this.openPage(key) })
      } else if (key === 'home') {
        this.discovery(this.model.discovery)
      } else if (key === 'local-detail') {
        this.localList()
      } else if (key === 'local') {
        CollectionPanel({ particles: this.model.style.particles, particleCount: this.model.style.particleCount, offline: this.model.offline, shelf: this.model.shelf })
      } else {
        this.browser(key, new Scroller())
      }
    }.width('100%').height('100%')
  }

  private heading(key: string): Resource {
    switch (key) {
      case 'mine': return $r('app.string.shelf_title')
      case 'local': return $r('app.string.my_collection')
      case 'library': return $r('app.string.nav_cloud')
      case 'search': return $r('app.string.search_action')
      default: return $r('app.string.product_name')
    }
  }

  private openPage(key: string): void {
    if (key === this.model.tab) { return }
    this.model.navigate(key)
  }

  @Builder
  tabButton(key: string, icon: string, title: Resource) {
    Column({ space: 4 }) {
      SIcon({ name: icon, sizing: 21, color: this.model.tab === key ? SparkUI.theme.colors.primary : SparkUI.theme.colors.mutedForeground })
      Text(title).fontSize(12).fontWeight(FontWeight.Medium)
        .fontColor(this.model.tab === key ? SparkUI.theme.colors.primary : $r('app.color.muted'))
    }.layoutWeight(1).padding({ top: 7, bottom: 7 }).borderRadius(21)
      .backgroundColor(this.model.tab === key ? SparkColor.alpha(SparkUI.theme.colors.primary, 0.1) : Color.Transparent)
      .animation(SparkAnim.attr(SparkUI.theme, 'tabs', 'fast'))
      .focusable(true).accessibilityGroup(true).accessibilitySelected(this.model.tab === key)
      .onClick(() => this.openPage(key))
  }

  @Builder
  miniPlayer() {
    Row({ space: 8 }) {
      Row({ space: 12 }) {
        ForEach([this.model.offline.coverFor(this.model.playback.track, 192)], (url: string) => {
          Stack() {
            CoverArt({ url, large: false, sample: this.sample, picked: (key: string, css: string) => this.picked(key, css) })
          }.width(42).height(42).transition(pageMotion('player', 0, 0.97))
        }, (url: string) => url)
        Column({ space: 4 }) {
          Text(this.model.playback.track?.title ?? '').fontSize(16).fontColor($r('app.color.ink')).fontWeight(FontWeight.Medium)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.model.playback.track?.subtitle ?? '').fontSize(13).fontColor($r('app.color.muted')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      }.layoutWeight(1).accessibilityGroup(true).accessibilityDescription($r('app.string.open_player'))
        .gesture(PanGesture({ direction: PanDirection.All, distance: 32 }).onActionEnd((event: GestureEvent) => this.swipe(event)))
        .onClick(() => {
          this.model.closePanels()
          if (!this.expanded) { this.expand() }
        })
      SButton({ icon: this.model.playback.phase === 'playing' ? 'pause' : 'play', sizing: 'icon',
        loading: this.model.playback.phase === 'loading' })
        .accessibilityText(this.model.playback.phase === 'playing' ? $r('app.string.pause_music') : $r('app.string.play_music'))
        .onClick(() => this.model.transport.toggle())
      if (!this.model.showingQueue) {
        SButton({ icon: 'list', sizing: 'icon', variant: 'ghost' })
          .accessibilityText($r('app.string.queue_title')).onClick(() => this.model.toggleQueue())
      }
    }.padding(10).width('100%').borderRadius(20).backgroundColor($r('app.color.surface'))
    .transition(pageMotion('player', 10))
  }


  @Builder
  sourceFilters() {
    SToggleGroupItem({ value: 'all', text: $r('app.string.cloud_all') })
    SToggleGroupItem({ value: 'netease', text: $r('app.string.source_ncm') })
    SToggleGroupItem({ value: 'omsp', text: $r('app.string.source_omsp') })
    if (this.model.personal.slots.length) {
      SToggleGroupItem({ value: 'omsp:omsp', text: this.model.personal.aliases['omsp'] || $r('app.string.source_number', 1) })
      ForEach(this.model.personal.slots, (slot: string, i: number) => {
        SToggleGroupItem({ value: 'omsp:' + slot, text: this.model.personal.aliases[slot] || $r('app.string.source_number', i + 2) })
      }, (slot: string, i: number) => slot + i + (this.model.personal.aliases[slot] ?? ''))
    }
  }

  @Builder
  browser(route: string, list: Scroller) {
    Column({ space: 12 }) {
      if (this.model.results.query.parent) {
        this.playlistHeader()
        PlaylistTools({ model: this.model, items: this.model.visibleResults })
      } else if (this.model.tab === 'search') {
        Row({ space: 8 }) {
          SInput({ value: this.model.keyword, placeholder: $r('app.string.search_music'), clearable: true,
            onValueChange: (v: string) => { this.model.keyword = v; if (!v.trim()) { this.model.search(false) } },
            onSubmit: (v: string) => { this.model.keyword = v; this.model.search() } }).layoutWeight(1)
          SButton({ text: $r('app.string.search_action'), disabled: !this.model.keyword.trim() }).onClick(() => this.model.search())
        }.width('100%').padding(6)
        if (!this.model.results.query.keyword && !this.model.keyword.trim() && !this.model.personal.terms.length &&
          !this.model.discovery.daily.loading && !this.model.discovery.daily.failed.length &&
          !this.model.discovery.daily.connected && !this.model.discovery.mix.connected) {
          LibraryState({ message: $r('app.string.connect_music'), icon: 'search',
            action: $r('app.string.start_connect'), activate: () => this.services() })
        }
        if (this.model.results.query.keyword) {
          SToggleGroup({ spacing: 8, variant: 'outline', type: 'multiple', value: this.model.searchSource.split(','), wrap: true, sizing: 'sm',
            onValueChange: (values: string[]) => { this.model.setSearchSources(values); list.scrollEdge(Edge.Top) } }) {
            this.sourceFilters()
          }
          SToggleGroup({ spacing: 8, variant: 'outline', value: [this.model.mode], wrap: true, deselectable: false, sizing: 'sm',
            onValueChange: (values: string[]) => this.model.selectKind(values[0]) }) {
            SToggleGroupItem({ value: 'songs', text: $r('app.string.songs') })
            SToggleGroupItem({ value: 'playlists', text: $r('app.string.playlists') })
            SToggleGroupItem({ value: 'albums', text: $r('app.string.albums') })
            SToggleGroupItem({ value: 'artists', text: $r('app.string.artists') })
          }
        }

      } else {
        SToggleGroup({ spacing: 8, variant: 'outline', value: [this.model.cloudSource], deselectable: false, wrap: true, sizing: 'sm',
          onValueChange: (values: string[]) => {
            this.model.cloudSource = values[0]
            if (this.activeList === list) { list.scrollEdge(Edge.Top) }
          } }) {
          this.sourceFilters()
        }
      }
      if (this.model.shelf.netScope() && !this.model.results.query.parent &&
        this.model.tab === 'library' && !this.model.cloudSource.startsWith('omsp')) {
        CloudPanel({ shelf: this.model.shelf, service: this.model.net,
          changed: () => this.model.navigate('library') })
      }
      if (this.model.results.loading) {
        if (this.model.results.items.length) {
          SSpinner({ sizing: 20, label: $r('app.string.fetching') })
        } else {
          LibraryState({ message: $r('app.string.fetching'), loading: true })
        }
      } else if (this.model.results.failed.length) {
        SAlert({ compact: true, variant: 'warning',
          description: this.model.results.failed.length > 1 ? $r('app.string.music_error') :
            this.model.results.failed[0] === 'netease' ? $r('app.string.ncm_error') : $r('app.string.omsp_error'),
          actionLabel: $r('app.string.account_retry'), onAction: () => this.model.retry() })
      }
      if ((this.model.tab !== 'search' || !!this.model.results.query.keyword || !!this.model.results.query.parent) &&
        !this.model.results.loading && !this.model.results.failed.length && !this.model.visibleResults.length) {
        LibraryState({ message: !this.model.results.connected ? $r('app.string.connect_music') :
          this.model.results.query.keyword || this.model.filter ? $r('app.string.no_match') :
          this.model.tab === 'library' && !this.model.results.query.parent ? $r('app.string.cloud_empty') : $r('app.string.no_tracks'),
          icon: this.model.results.connected ? 'search' : 'settings',
          action: !this.model.results.connected ? $r('app.string.services') : undefined, activate: () => this.services() })
      }
      List({ scroller: list }) {
        if (this.model.tab === 'search' && !this.model.results.query.keyword &&
          !this.model.results.query.parent && this.model.personal.terms.length) {
          ListItem() {
            Row() {
              Text($r('app.string.search_history')).layoutWeight(1).fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.ink'))
              SButton({ text: $r('app.string.history_clear_terms'), variant: 'ghost', sizing: 'sm' })
                .onClick(() => this.model.personal.clear())
            }.padding(12)
          }
          ForEach(this.model.personal.terms, (term: string) => {
            ListItem() {
              Row() {
                Text(term).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  .fontColor($r('app.color.ink')).padding(12)
                  .onClick(() => { this.model.keyword = term; this.model.search() })
                SButton({ icon: 'trash', sizing: 'icon-sm', variant: 'ghost' })
                  .accessibilityText($r('app.string.delete_term')).onClick(() => this.model.personal.clear(term))
              }.padding({ right: 8 })
            }
          }, (term: string) => term)
        }
        Repeat<Entry>(this.model.visibleResults)
          .each((record: RepeatItem<Entry>) => {
            ListItem() { this.item({ entry: record.item, index: record.index }) }
          })
          .key((entry: Entry, index: number) => identity(entry) + ':' + index)
          .virtualScroll({ totalCount: this.model.visibleResults.length })
        if (this.model.results.pages?.size && !this.model.results.loading) {
          ListItem() {
            SButton({ text: $r('app.string.more_results'), block: true, variant: 'ghost' })
              .onClick(() => this.model.more())
          }
        }
      }.layoutWeight(1).width('100%').borderRadius(18).backgroundColor($r('app.color.surface'))
      .onScrollIndex((first: number) => {
        if (route === this.paneKey && route === 'cloud-detail') { this.collapseList(first) }
      })
      .onAppear(() => { this.activeList = list })
      .onDisAppear(() => { if (this.activeList === list) { this.activeList = undefined } })
    }.width('100%').height('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  sleeve() {
    Stack() {
      if (this.model.style.record) {
        Column().width('100%').height('100%').borderRadius('50%').backgroundColor($r('app.color.vinyl'))
        ForEach([95, 91, 87, 83, 79, 75, 71], (d: number) => {
          Column().width(d + '%').height(d + '%').borderRadius('50%')
            .border({ width: 1, color: SparkUI.theme.colors.primary }).opacity(0.26)
        })
      }
      ForEach([this.model.offline.coverFor(this.model.playback.track)], (url: string) => {
        if (this.model.style.record) {
          DiscArt({ url, sample: this.sample, picked: (key: string, css: string) => this.picked(key, css),
            spinning: this.model.playback.phase === 'playing' && this.model.foreground && !this.model.style.reduceMotion })
        } else {
          Stack() {
            CoverArt({ url, large: true, radius: this.model.style.roundness, sample: this.sample,
              picked: (key: string, css: string) => this.picked(key, css) })
          }.width('100%').aspectRatio(1).borderRadius(this.model.style.roundness).clip(true)
          .transition(SparkAnim.enter(SparkUI.theme, 'player', 'slow', 0.94, 8))
        }
      }, (url: string) => url)
      if (this.model.style.record) {
        Column().width(16).height(16).borderRadius(8).backgroundColor($r('app.color.surface'))
          .border({ width: 4, color: $r('app.color.vinyl') })
      }
    }.width(this.artSize).height(this.artSize).borderRadius(this.model.style.record ? '50%' : this.model.style.roundness)
    .shadow({ radius: 16, color: $r('app.color.sleeve_shadow'), offsetY: 7 })
    .scale({ x: this.model.playback.phase === 'paused' ? 0.92 : 1,
      y: this.model.playback.phase === 'paused' ? 0.92 : 1 })
    .animation(SparkAnim.attr(SparkUI.theme, 'player', 'slow'))
    .onClick(() => this.model.toggleLyrics())
    .parallelGesture(LongPressGesture().onAction(() => this.choose('inspect')))
    .gesture(PanGesture({ direction: PanDirection.All, distance: 32 }).onActionEnd((event: GestureEvent) => this.swipe(event)))
  }

  @Builder
  neighbor(step: number) {
    Stack() {
      if (this.model.neighbor(step)) {
        Image(this.model.offline.coverFor(this.model.neighbor(step), 160))
          .width(38).height(38).objectFit(ImageFit.Cover).borderRadius(11).opacity(0.75)
      }
    }.width(44).height(48).enabled(!!this.model.neighbor(step))
      .accessibilityText(this.model.neighbor(step)?.title ?? '')
      .onClick(() => this.model.transport.step(step))
  }

  @Computed
  get previewLyric(): string {
    return this.model.showingLyrics ? '' : (this.model.stageLine?.text ?? '').trim()
  }

  private feedback(): void {
    if (!this.model.style.haptic) { return }
    try {
      vibrator.startVibration({ type: 'time', duration: 12 }, { usage: 'touch' }).catch(() => {})
    } catch {}
  }

  private async favorite(): Promise<void> {
    const track = this.model.playback.track
    if (!track || this.model.shelf.busy) { return }
    const key = identity(track)
    const wanted = !this.model.shelf.contains('hearts', track)
    const current = (): boolean => !!this.model.playback.track && identity(this.model.playback.track) === key
    this.feedback()
    const done = await this.model.shelf.cardFavorite(track, wanted, current)
    if (!current()) { return }
    if (!done) {
      try { this.getUIContext().getPromptAction().showToast({ message: $r('app.string.heart_error') }) } catch {}
      return
    }
    try {
      this.getUIContext().getPromptAction().showToast({ message: wanted ? $r('app.string.heart_added') :
        $r('app.string.heart_removed'), duration: 1500 })
    } catch {}
    if (wanted && this.model.style.particles && !this.model.style.reduceMotion) { this.pulse++ }
  }

  private choose(key: string): void {
    this.panel = ['more', 'windows', 'sound', 'sleep'].includes(key) ? key : ''
    if (key === 'rack') { this.toggleRack(); return }
    if (key === 'clock') { this.night() }
    if (key === 'settings') { this.settings() }
    if (key === 'theme') { this.openSettings(key) }
    const track = this.model.playback.track
    if (!track) { return }
    if (key === 'inspect') { this.model.shelf.inspect(track) }
    if (key === 'download') {
      if (this.expanded) { this.expand() }
      if (this.model.offline.has(track)) {
        this.model.navigate('offline')
      } else { this.model.download(track) }
    }
  }

  @Builder
  moreButton() {
    SButton({ icon: 'ellipsis', variant: 'ghost', sizing: 'icon' })
      .accessibilityText($r('app.string.player_more')).onClick(() => this.choose('more'))
    PlayerActions({ model: this.model, tabletop: this.tabletop, panel: this.panel, choose: (key: string) => this.choose(key) })
  }

  @Builder
  player() {
    Column({ space: this.shortPlayer ? 4 : 12 }) {
      if (this.wide) {
        Row() {
          Text($r('app.string.now_playing')).fontSize(15).fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.muted')).layoutWeight(1)
          this.moreButton()
        }.width('100%')
      }
      Stack() {
        if (this.model.style.neighbors && this.artWidth >= 270 && this.artHeight >= 100) {
          Row() {
            this.neighbor(-1)
            Blank()
            this.neighbor(1)
          }.width('100%').constraintSize({ maxWidth: 504 })
        }
        this.sleeve()
      }.width('100%').layoutWeight(1)
        .onSizeChange((_, size) => {
          this.artWidth = Number(size.width)
          this.artHeight = Number(size.height)
        })
      Row({ space: 10 }) {
        Column({ space: 5 }) {
          Text(this.model.playback.track?.title ?? '').fontSize(23).fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ink')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.model.playback.track?.subtitle ?? '').fontSize(14).fontColor($r('app.color.muted'))
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          .gesture(PanGesture({ direction: PanDirection.All, distance: 32 }).onActionEnd((event: GestureEvent) => this.swipe(event)))
        if (this.model.bitrate > 0) {
          Text(Math.round(this.model.bitrate / 1000) + ' kbps').fontSize(11).fontColor(SparkUI.theme.colors.primary)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 }).borderRadius(8)
            .backgroundColor(SparkColor.alpha(SparkUI.theme.colors.primary, 0.09))
        }
        if (this.model.playback.track?.provider === 'local') {
          SButton({ icon: 'folder', variant: 'ghost', sizing: 'icon' })
            .accessibilityText($r('app.string.song_manage')).onClick(() => this.choose('inspect'))
        } else {
          Stack() {
            if (this.model.style.particles && !this.model.style.reduceMotion) {
              SParticleBurst({ trigger: this.pulse, count: this.model.style.particleCount, duration: 760,
                spin: 0, color: SparkUI.theme.colors.primary }).width(104).height(104)
                .position({ x: -30, y: -30 }).hitTestBehavior(HitTestMode.None)
            }
            HeartButton({ model: this.model, toggle: () => this.favorite() })
          }.width(44).height(44)
        }
      }.width('100%')
      // Keep the same measured row through intros, instrumental gaps and track changes.
      Text(this.previewLyric).fontSize(15).fontColor(SparkUI.theme.colors.primary)
        .width('100%').height('24fp').maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        .visibility(this.previewLyric ? Visibility.Visible : Visibility.Hidden)
        .onClick(() => this.model.toggleLyrics())
      PlaybackTimeline({ model: this.model })
      Row() {
        SButton({ text: this.modeLabel(), sizing: 'sm', variant: 'ghost' }).onClick(() => {
          this.feedback()
          this.model.changeMode()
        })
        SButton({ icon: 'skip-back', sizing: 'icon-sm', variant: 'ghost', disabled: this.model.playback.mode === 'sequence' && this.model.playback.index <= 0 })
          .accessibilityText($r('app.string.prev_song')).onClick(() => this.model.transport.step(-1))
        SButton({ icon: this.model.playback.phase === 'playing' ? 'pause' : 'play', sizing: 'icon-lg',
          loading: this.model.playback.phase === 'loading' })
          .accessibilityText(this.model.playback.phase === 'playing' ? $r('app.string.pause_music') : $r('app.string.play_music'))
          .onClick(() => this.model.transport.toggle())
        SButton({ icon: 'skip-forward', sizing: 'icon-sm', variant: 'ghost',
          disabled: this.model.playback.mode === 'sequence' && this.model.playback.index + 1 >= this.model.playback.total })
          .accessibilityText($r('app.string.next_song')).onClick(() => this.model.transport.step(1))
        SButton({ icon: 'list', sizing: 'icon-sm', variant: 'ghost' })
          .accessibilityText($r('app.string.queue_title')).onClick(() => this.model.toggleQueue())
      }.width('100%').constraintSize({ maxWidth: 398 }).justifyContent(FlexAlign.SpaceBetween)
      Row() {
        SButton({ icon: 'mic', sizing: 'icon', variant: this.model.showingLyrics ? 'secondary' : 'ghost' })
          .accessibilityText($r('app.string.lyrics')).onClick(() => this.model.toggleLyrics())
        SButton({ icon: 'activity', text: $r('app.string.stage_title'), sizing: 'sm', variant: 'ghost' })
          .onClick(() => this.rhythmStage())
        SButton({ icon: 'sliders-horizontal', sizing: 'icon', variant: 'ghost' })
          .accessibilityText($r('app.string.sound_title')).onClick(() => this.choose('sound'))
      }.width('100%').constraintSize({ maxWidth: 344 }).justifyContent(FlexAlign.SpaceEvenly)
    }.padding(this.wide ? 14 : 4).width('100%').height('100%').borderRadius(24)
      .onSizeChange((_, size) => { this.shortPlayer = Number(size.height) < 440 })
      .backgroundColor(this.expanded ? Color.Transparent :
        SparkColor.mix(SparkUI.theme.colors.card, SparkUI.theme.colors.primary, 0.10))
  }

  @Computed
  get paneKey(): string {
    if (this.model.showingLyrics) { return 'lyrics' }
    if (this.model.showingQueue) { return 'queue' }
    if (this.expanded && !this.wide && this.model.playback.track) { return 'player' }
    if (this.model.results.query.parent) { return 'cloud-detail' }
    if (this.model.tab === 'local' && this.model.shelf.selected) { return 'local-detail' }
    return this.model.tab
  }

  // SparkUI invokes this callback from its transition container. Keep MusicPage as the receiver.
  @LocalBuilder
  pane(key: string) {
    Column() {
      if (key === 'player') {
        this.player()
      } else if (key === 'lyrics') {
        LyricsPanel({ model: this.model, rhythm: this.rhythm, controls: !this.wide,
          openStage: () => this.rhythmStage() })
      } else if (key === 'queue') {
        this.queueView()
      } else if (key === 'offline') {
        this.offlinePanel(this.model.offline)
      } else if (key === 'history') {
        this.journal()
      } else {
        this.hub(key)
      }
    }.width('100%').height('100%')
  }

  @Computed
  get tabletop(): boolean {
    return this.hovering && this.expanded && !!this.model.playback.track && !this.model.showingQueue &&
      !this.model.shelf.action && !this.model.windows.lyrics.active
  }

  @Builder
  upperScreen() {
    if (this.model.showingLyrics) {
      LyricsPanel({ model: this.model, controls: false, rhythm: this.rhythm })
    } else {
      Row({ space: 10 }) {
        SButton({ icon: 'chevron-down', sizing: 'icon', variant: 'ghost' })
          .accessibilityText($r('app.string.collapse_player')).onClick(() => this.expand())
        Text(this.model.playback.track?.title ?? '').fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink')).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        SButton({ icon: 'mic', sizing: 'icon', variant: 'ghost' })
          .accessibilityText($r('app.string.lyrics')).onClick(() => this.model.toggleLyrics())
        this.moreButton()
      }.width('100%')
      Stack() { this.sleeve() }.width('100%').layoutWeight(1)
        .onSizeChange((_, size) => { this.artWidth = Number(size.width); this.artHeight = Number(size.height) })
      Text(this.previewLyric || this.model.playback.track?.subtitle || '').fontSize(15).maxLines(1)
        .fontColor($r('app.color.ink')).textOverflow({ overflow: TextOverflow.Ellipsis })
        .onClick(() => this.model.toggleLyrics())
    }
  }

  build() {
    Stack() {
      if (this.tabletop) {
        Column() {
          Column({ space: 6 }) { this.upperScreen() }
            .width('100%').height(this.splitScreen.upper).clip(true)
            .padding({ left: 18, right: 18, bottom: 8 })
          Column().height(this.splitScreen.gap).width('100%').hitTestBehavior(HitTestMode.None)
          Column() { RecordRack({ model: this.model, favorite: () => this.favorite() }) }
            .width('100%').layoutWeight(1).clip(true)
        }.width('100%').height('100%').transition(pageMotion('player', 0, 0.985))
      } else {
        this.standard()
      }
    }.width('100%').height('100%')
    .onSizeChange((_, size) => { this.contentHeight = Number(size.height) })
  }

  @Builder
  standard() {
    if (this.model.windows.lyrics.active) {
      Column() {
        DeskStage({ model: this.model, rhythm: this.rhythm })
      }.padding(12).width('100%').height('100%')
        .transition(SparkAnim.enter(SparkUI.theme, 'lyrics', 'normal', 0.99, 6))
    } else {
      this.regular()
    }
  }

  @Builder
  regular() {
    Column({ space: 12 }) {
      if (!this.model.shelf.action && !this.model.showingLyrics && !this.model.showingQueue && (this.expanded || (
        !this.model.results.query.parent && !this.model.shelf.selected && !['offline', 'history'].includes(this.model.tab)))) {
      Row({ space: 8 }) {
        if (!this.expanded && ['local', 'library'].includes(this.model.tab)) {
          SButton({ icon: 'chevron-left', sizing: 'icon', variant: 'secondary' })
            .accessibilityText($r('app.string.return_results')).onClick(() => this.model.back())
        }
        if (this.expanded && !this.model.shelf.action) {
          SButton({ icon: 'chevron-down', variant: 'ghost', sizing: 'icon-sm' })
            .accessibilityText($r('app.string.collapse_player')).onClick(() => {
              this.model.closePanels()
              this.expand()
            })
        }
        Text(this.expanded ? $r('app.string.now_playing') : this.heading(this.model.tab))
          .layoutWeight(1).fontSize(this.expanded ? 17 : 26).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.expanded && !this.model.shelf.action) {
          this.moreButton()
        }
        if (this.model.tab === 'home' && !this.expanded && (this.model.discovery.daily.connected ||
          this.model.discovery.mix.connected || this.model.discovery.daily.failed.length)) {
          SButton({ icon: 'refresh-cw', variant: 'ghost', sizing: 'icon' })
            .accessibilityText($r('app.string.rec_refresh')).onClick(() => this.model.discovery.start())
        }
        if (!this.expanded) {
          SButton({ icon: 'settings', variant: 'secondary', sizing: 'icon' })
            .accessibilityText($r('app.string.settings')).onClick(() => this.settings())
        }
      }.width('100%')
      }
      if (this.model.handoffFailed) {
        SAlert({ variant: 'warning', compact: true, description: $r('app.string.handoff_error') })
          .onClick(() => { this.model.handoffFailed = false })
      }
      if (this.model.systemLimited) {
        SAlert({ variant: 'warning', compact: true, description: $r('app.string.media_limited') })
      }
      if (this.model.storageFailed) {
        SAlert({ variant: 'warning', compact: true, description: $r('app.string.queue_storage_error') })
      }
      if (this.model.shelf.action) {
        Column() {
          CollectionPanel({ particles: this.model.style.particles, particleCount: this.model.style.particleCount, offline: this.model.offline, shelf: this.model.shelf, available: this.model.offline.ready,
            service: this.model.net, parentList: this.model.showingQueue ? undefined : this.model.results.query.parent,
            changed: () => {
              if (this.expanded) { this.expand() }
              this.model.shelf.action = undefined
              this.model.navigate('library')
            },
            current: this.model.playback.track,
            next: (song: Entry) => {
              if (this.model.transport.playNext(song)) {
                this.model.shelf.action = undefined
                this.getUIContext().getPromptAction().showToast({ message: $r('app.string.next_ready') })
              }
            },
            related: (song: Entry, album: boolean) => { this.browse(); this.model.related(song, album) },
            downloaded: this.model.offline.has(this.model.shelf.action),
            download: (track: Entry) => {
              if (this.expanded) { this.expand() }
              this.model.download(track)
            } })
        }.layoutWeight(1).width('100%').constraintSize({ maxWidth: 640 })
        .transition(detailMotion(this.wide))
      } else {
        Flex({ direction: this.wide && this.model.style.playerLeft ? FlexDirection.RowReverse : FlexDirection.Row }) {
          SPageTransition({ current: this.paneKey, pageBuilder: this.pane,
            order: ['home', 'search', 'mine', 'local', 'library', 'history', 'offline', 'local-detail',
              'cloud-detail', 'player', 'lyrics', 'queue'],
            name: this.model.style.reduceMotion ? 'none' : 'shared-axis-x' }).flexGrow(1).flexBasis(0).height('100%')
          if (this.wide && this.model.playback.track) {
            this.divider()
            Column() { this.player() }.width(playerWidth(this.paneWidth, this.model.style.split)).flexShrink(0).height('100%')
          }
        }.layoutWeight(1).width('100%').onSizeChange((_, size) => { this.paneWidth = Number(size.width) })
          .transition(pageMotion('tabs', 4))
        if (!this.wide && this.paneKey !== 'player' && !this.model.showingLyrics && this.model.playback.track) {
          this.miniPlayer()
        }
        if (['home', 'search', 'mine'].includes(this.paneKey)) {
          Row({ space: 6 }) {
            this.tabButton('home', 'compass', $r('app.string.nav_home'))
            this.tabButton('search', 'search', $r('app.string.search_action'))
            this.tabButton('mine', 'user', $r('app.string.tab_mine'))
          }.width('100%').constraintSize({ maxWidth: 550 }).padding(6).borderRadius(26)
            .backgroundColor($r('app.color.surface')).transition(pageMotion('tabs', 8))
        }
      }
    }.width('100%').height('100%').padding({ left: this.wide ? 28 : 20, right: this.wide ? 28 : 20,
      top: 12, bottom: 8 }).constraintSize({ maxWidth: 1160 })
  }
}
