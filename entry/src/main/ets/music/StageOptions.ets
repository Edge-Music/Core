import { SButton, SSlider, SSwitch, SToggleGroup, SToggleGroupItem, SSheet, SSheetContent, SSheetTitle } from '@ospark/sparkui'
import { PlayerStyle } from '../theme/PlayerStyle'
import { StageControls } from './StageControls'

@ComponentV2
export struct StageOptions {
  @Param @Require style: PlayerStyle
  @Param clock: boolean = false

  build() {
    Column({ space: 16 }) {
      if (this.clock) {
        Text($r('app.string.clock_size')).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
        SToggleGroup({ value: [String(this.style.clockSize)], deselectable: false, spacing: 8, wrap: true, variant: 'outline',
          onValueChange: (v: string[]) => { this.style.clockSize = Number(v[0]); this.style.save() } }) {
          SToggleGroupItem({ value: '72', text: $r('app.string.text_small') })
          SToggleGroupItem({ value: '96', text: $r('app.string.text_normal') })
          SToggleGroupItem({ value: '128', text: $r('app.string.text_large') })
        }
        SSwitch({ checked: this.style.clockOnly, label: $r('app.string.clock_minimal'),
          onCheckedChange: (v: boolean) => { this.style.clockOnly = v; this.style.save() } })
        if (!this.style.clockOnly) {
          SSwitch({ checked: this.style.clockLyric, label: $r('app.string.clock_lyrics'),
            onCheckedChange: (v: boolean) => { this.style.clockLyric = v; this.style.save() } })
          SSwitch({ checked: this.style.clockArtist, label: $r('app.string.clock_artist'),
            onCheckedChange: (v: boolean) => { this.style.clockArtist = v; this.style.save() } })
          SSwitch({ checked: this.style.clockMeter, label: $r('app.string.clock_meter'),
            onCheckedChange: (v: boolean) => { this.style.clockMeter = v; this.style.save() } })
        }
        SSwitch({ checked: this.style.autoHide, label: $r('app.string.clock_hide'),
          onCheckedChange: (v: boolean) => { this.style.autoHide = v; this.style.save() } })
        if (this.style.autoHide) {
          Text($r('app.string.clock_delay', this.style.hideSeconds)).fontColor($r('app.color.muted')).fontSize(14)
          SSlider({ value: this.style.hideSeconds, min: 2, max: 12, step: 1,
            onValueChange: (v: number) => { this.style.hideSeconds = v }, onValueCommit: () => this.style.save() })
        }
        SSwitch({ checked: this.style.dim, label: $r('app.string.clock_dim'),
          onCheckedChange: (v: boolean) => { this.style.dim = v; this.style.save() } })
        if (this.style.dim) {
          Text($r('app.string.clock_time', this.style.dimSeconds)).fontColor($r('app.color.muted')).fontSize(14)
          SSlider({ value: this.style.dimSeconds, min: 5, max: 60, step: 1,
            onValueChange: (v: number) => { this.style.dimSeconds = v }, onValueCommit: () => this.style.save() })
        }
        Text($r('app.string.clock_notice')).fontColor($r('app.color.muted')).fontSize(13)
      } else {
        SToggleGroup({ value: [this.style.visual], spacing: 8, wrap: true, variant: 'outline', deselectable: false,
          onValueChange: (v: string[]) => { this.style.visual = v[0]; this.style.save() } }) {
          SToggleGroupItem({ value: 'bars', text: $r('app.string.stage_bars') })
          SToggleGroupItem({ value: 'wave', text: $r('app.string.stage_wave') })
          SToggleGroupItem({ value: 'ring', text: $r('app.string.stage_ring') })
          SToggleGroupItem({ value: 'stars', text: $r('app.string.stage_stars') })
          SToggleGroupItem({ value: 'plain', text: $r('app.string.stage_plain') })
        }
        SSwitch({ checked: this.style.moveLines, label: $r('app.string.stage_move'),
          onCheckedChange: (v: boolean) => { this.style.moveLines = v; this.style.save() } })
        if (this.style.moveLines) {
          SSwitch({ checked: this.style.softDense, label: $r('app.string.stage_dense'),
            onCheckedChange: (v: boolean) => { this.style.softDense = v; this.style.save() } })
        }
        if (this.style.visual !== 'plain') {
          Text($r('app.string.stage_strength')).fontColor($r('app.color.ink'))
          SSlider({ value: this.style.intensity, min: 10, max: 100, step: 5,
            onValueChange: (v: number) => { this.style.intensity = v }, onValueCommit: () => this.style.save() })
        }
      }
      Text($r('app.string.stage_hide_note')).fontSize(13).fontColor($r('app.color.muted'))
      SButton({ text: $r('app.string.reset'), variant: 'secondary', block: true })
        .onClick(() => { if (this.clock) { this.style.resetClock() } else { this.style.resetVisual() } })
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}

@ComponentV2
export struct StageSheet {
  @Require @Param controls: StageControls
  @Require @Param style: PlayerStyle
  @Param clock: boolean = false
  build() {
    SSheet({ open: this.controls.customizing, onOpenChange: (v: boolean) => this.controls.options(v, this.style) }) {
      SSheetContent({ side: 'bottom', tokens: { radius: 24 } }) {
        SSheetTitle({ text: this.clock ? $r('app.string.night_settings') : $r('app.string.stage_style') })
        Scroll() {
          Column() {
            StageOptions({ style: this.style, clock: this.clock })
          }.width('100%').constraintSize({ maxWidth: 560 }).padding(6)
        }.constraintSize({ maxHeight: '62%' }).width('100%').align(Alignment.Top)
      }
    }
  }
}
