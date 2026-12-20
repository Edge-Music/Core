import { SButton, SSheet, SSheetContent, SSheetTitle, SToggleGroup, SToggleGroupItem } from '@ospark/sparkui'
import { pageMotion } from '../theme/PageMotion'
import { MusicModel } from './MusicModel'
import { CoverArt } from './CoverArt'
import { LyricsPanel } from './LyricsPanel'
import { PlaybackTimeline } from './PlaybackTimeline'

@ComponentV2
export struct DeskStage {
  @Param @Require model: MusicModel
  @Param rhythm: boolean = false
  @Local private options: boolean = false
  @Local private w: number = 0
  @Local private h: number = 0

  @Computed
  get split(): boolean {
    return this.w >= 530 && this.h >= 230 && this.model.style.desk !== 'plain'
  }

  @Computed
  get side(): number {
    const reserve = this.model.style.desk === 'player' ? (this.h >= 350 ? 184 : 130) : 40
    return Math.max(72, Math.min(460, this.w * 0.42, this.h - reserve))
  }

  @Builder
  transport() {
    Row({ space: 14 }) {
      SButton({ sizing: 'icon-sm', variant: 'ghost', icon: 'skip-back' })
        .accessibilityText($r('app.string.prev_song')).onClick(() => this.model.transport.step(-1))
      SButton({ sizing: 'icon', icon: this.model.playback.phase === 'playing' ? 'pause' : 'play' })
        .accessibilityText(this.model.playback.phase === 'playing' ? $r('app.string.pause_music') : $r('app.string.play_music'))
        .onClick(() => this.model.transport.toggle())
      SButton({ sizing: 'icon-sm', variant: 'ghost', icon: 'skip-forward' })
        .accessibilityText($r('app.string.next_song')).onClick(() => this.model.transport.step(1))
    }
  }

  @Builder
  art() {
    Stack() {
      CoverArt({ url: this.model.offline.coverFor(this.model.playback.track), radius: this.model.style.roundness })
    }.width(this.side).height(this.side).borderRadius(this.model.style.roundness).clip(true)
    .onClick(() => this.model.transport.toggle())
    .accessibilityText(this.model.playback.phase === 'playing' ? $r('app.string.pause_music') : $r('app.string.play_music'))
    .gesture(PanGesture({ direction: PanDirection.Horizontal, distance: 24 }).onActionEnd((event: GestureEvent) => {
      if (Math.abs(event.offsetX) > 48) { this.model.transport.step(event.offsetX < 0 ? 1 : -1) }
    }))
  }

  build() {
    Row({ space: 16 }) {
      if (this.split) {
        Column({ space: 8 }) {
          if (this.model.style.desk === 'clock') {
            TextClock().format('MM/dd EEE').fontSize(17).fontColor($r('app.color.muted'))
            TextClock().format('HH:mm').fontSize(Math.min(this.w * 0.135, this.h * 0.31, 160))
              .fontWeight(FontWeight.Lighter).fontColor($r('app.color.ink'))
            Text(this.model.playback.track?.subtitle ?? '').maxLines(1).fontSize(14)
              .fontColor($r('app.color.muted')).textOverflow({ overflow: TextOverflow.Ellipsis })
            this.transport()
          } else {
            this.art()
            if (this.model.style.desk === 'player') {
              Text(this.model.playback.track?.title ?? '').fontSize(19).fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.ink')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(this.model.playback.track?.subtitle ?? '').maxLines(1).fontSize(13)
                .fontColor($r('app.color.muted')).textOverflow({ overflow: TextOverflow.Ellipsis })
              if (this.h >= 350) { PlaybackTimeline({ model: this.model }) }
              this.transport()
            }
          }
        }.width('46%').height('100%').justifyContent(FlexAlign.Center)
          .transition(pageMotion('lyrics', 8))
      }
      Column() {
        LyricsPanel({ model: this.model, controls: !this.split || this.model.style.desk === 'art',
          rhythm: this.rhythm, chooseDesk: () => { this.options = true } })
      }.layoutWeight(1).height('100%')
      SSheet({ open: this.options, onOpenChange: (open: boolean) => { this.options = open } }) {
        SSheetContent({ side: 'bottom' }) {
          SSheetTitle({ text: $r('app.string.desk_title') })
          SToggleGroup({ value: [this.model.style.desk], wrap: true, spacing: 8, deselectable: false, variant: 'outline',
            onValueChange: (values: string[]) => {
              this.model.style.desk = values[0]
              this.model.style.save()
              this.options = false
            } }) {
            SToggleGroupItem({ value: 'art', text: $r('app.string.desk_art') })
            SToggleGroupItem({ value: 'player', text: $r('app.string.desk_player') })
            SToggleGroupItem({ value: 'clock', text: $r('app.string.desk_clock') })
            SToggleGroupItem({ value: 'plain', text: $r('app.string.desk_plain') })
          }
        }
      }
    }.width('100%').height('100%')
    .onSizeChange((_, size) => { this.w = Number(size.width); this.h = Number(size.height) })
  }
}
