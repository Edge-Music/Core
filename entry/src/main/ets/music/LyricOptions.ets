import { SButton, SSlider, SToggleGroup, SToggleGroupItem, SSwitch, SparkAnim, SparkUI } from '@ospark/sparkui'
import { MusicModel } from './MusicModel'

@ComponentV2
export struct LyricOptions {
  @Param @Require music: MusicModel
  @Local springDetails: boolean = false

  build() {
    Column({ space: 14 }) {
      Text($r('app.string.lyric_extra')).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
      SToggleGroup({ spacing: 8, value: [String(this.music.style.secondary)], deselectable: false, wrap: true,
        onValueChange: (v: string[]) => { this.music.style.secondary = Number(v[0]); this.music.style.save() } }) {
        SToggleGroupItem({ value: '0', text: $r('app.string.lyric_original') })
        SToggleGroupItem({ value: '1', text: $r('app.string.lyric_translation') })
        SToggleGroupItem({ value: '2', text: $r('app.string.lyric_phonetic') })
      }
      SSwitch({ checked: this.music.style.centered, label: $r('app.string.lyric_center'),
        onCheckedChange: (on: boolean) => { this.music.style.centered = on; this.music.style.save() } })
      Text($r('app.string.lyric_size')).fontColor($r('app.color.ink'))
      SToggleGroup({ spacing: 8, value: [String(this.music.style.size)], deselectable: false, wrap: true,
        onValueChange: (v: string[]) => { this.music.style.size = Number(v[0]); this.music.style.save() } }) {
        SToggleGroupItem({ value: '19', text: $r('app.string.text_small') })
        SToggleGroupItem({ value: '23', text: $r('app.string.text_normal') })
        SToggleGroupItem({ value: '28', text: $r('app.string.text_large') })
      }
      Text($r('app.string.lyric_gap')).fontColor($r('app.color.ink'))
      SToggleGroup({ spacing: 8, value: [String(this.music.style.gap)], deselectable: false, wrap: true,
        onValueChange: (v: string[]) => { this.music.style.gap = Number(v[0]); this.music.style.save() } }) {
        SToggleGroupItem({ value: '35', text: $r('app.string.gap_tight') })
        SToggleGroupItem({ value: '60', text: $r('app.string.text_normal') })
        SToggleGroupItem({ value: '85', text: $r('app.string.gap_wide') })
      }
      Divider().color(SparkUI.theme.colors.border).margin({ top: 4 })
      Text($r('app.string.settings_motion')).fontSize(18).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
      SSwitch({ card: true, checked: this.music.style.still, label: $r('app.string.lyric_still'),
        description: $r('app.string.lyric_still_hint'),
        onCheckedChange: (on: boolean) => { this.music.style.still = on; this.music.style.save() } })
      if (!this.music.style.still && !this.music.style.reduceMotion) {
        SSwitch({ checked: this.music.style.sweep, label: $r('app.string.lyric_sweep'),
          onCheckedChange: (on: boolean) => { this.music.style.sweep = on; this.music.style.save() } })
      }
      if (!this.music.style.still) {
        Text($r('app.string.spring_title')).fontColor($r('app.color.ink'))
        SToggleGroup({ spacing: 8, value: [this.music.style.springPreset()], deselectable: false, wrap: true,
          onValueChange: (v: string[]) => { this.music.style.spring(v[0]); this.music.style.save() } }) {
          SToggleGroupItem({ value: 'smooth', text: $r('app.string.spring_smooth') })
          SToggleGroupItem({ value: 'default', text: $r('app.string.text_normal') })
          SToggleGroupItem({ value: 'snappy', text: $r('app.string.spring_snappy') })
        }
        SButton({ text: $r('app.string.spring_tune'), variant: 'ghost', sizing: 'sm',
          icon: this.springDetails ? 'chevron-up' : 'chevron-down' })
          .onClick(() => { this.springDetails = !this.springDetails })
        if (this.springDetails) {
          Column({ space: 10 }) {
            Text($r('app.string.spring_mass', this.music.style.mass.toFixed(2))).fontColor($r('app.color.ink'))
            SSlider({ min: 20, max: 50, step: 1, value: Math.round(this.music.style.mass * 100),
              onValueChange: (v: number) => { this.music.style.mass = v / 100 },
              onValueCommit: () => { this.music.style.saveSpring() } })
            Text($r('app.string.spring_strength', this.music.style.stiffness)).fontColor($r('app.color.ink'))
            SSlider({ min: 100, max: 320, step: 5, value: this.music.style.stiffness,
              onValueChange: (v: number) => { this.music.style.stiffness = v },
              onValueCommit: () => { this.music.style.saveSpring() } })
            Text($r('app.string.spring_damping', this.music.style.damping)).fontColor($r('app.color.ink'))
            SSlider({ min: 8, max: 30, step: 1, value: this.music.style.damping,
              onValueChange: (v: number) => { this.music.style.damping = v },
              onValueCommit: () => { this.music.style.saveSpring() } })
          }.width('100%').alignItems(HorizontalAlign.Start)
            .transition(SparkAnim.enter(SparkUI.theme, 'tabs', 'fast', 0.99, 4))
        }
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
