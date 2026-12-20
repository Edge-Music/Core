import { SAlert, SSlider } from '@ospark/sparkui'
import { MusicModel } from './MusicModel'

export function clock(milliseconds: number): string {
  const seconds = Math.max(0, Math.floor(milliseconds / 1000))
  return Math.floor(seconds / 60) + ':' + String(seconds % 60).padStart(2, '0')
}

@ComponentV2
export struct PlaybackTimeline {
  @Require @Param model: MusicModel
  @Local private scrub: number = -1

  @Monitor('model.playback')
  resetPosition(): void {
    if (this.model.playback.phase === 'loading') { this.scrub = -1 }
  }

  build() {
    if (this.model.playback.phase === 'failed') {
      SAlert({ compact: true, variant: 'warning', description: $r('app.string.play_failed'),
        actionLabel: $r('app.string.account_retry'), onAction: () => this.model.transport.play() })
    } else {
      Row({ space: 8 }) {
        Text(clock(this.scrub >= 0 ? this.scrub : this.model.playback.position)).fontSize(11).fontColor($r('app.color.muted'))
        SSlider({ value: this.scrub >= 0 ? this.scrub : this.model.playback.position,
          max: Math.max(1, this.model.playback.duration), step: 1,
          disabled: !['paused', 'playing'].includes(this.model.playback.phase) || this.model.playback.duration <= 0,
          onValueChange: (v: number) => { this.scrub = v },
          onValueCommit: (v: number) => { this.scrub = -1; this.model.transport.seek(v) } }).layoutWeight(1)
        Text(clock(this.model.playback.duration)).fontSize(11).fontColor($r('app.color.muted'))
      }.width('100%')
    }
  }
}
