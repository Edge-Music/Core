import { SAlert, SSlider, SSwitch, SButton, SToggleGroup, SToggleGroupItem, SparkUI } from '@ospark/sparkui'
import { bands, Sound } from './Sound'

@ComponentV2
export struct SoundPanel {
  @Param @Require sound: Sound
  private readonly eq: Resource[] = [$r('app.string.eq_flat'),
    $r('app.string.eq_pop'),
    $r('app.string.eq_rock'),
    $r('app.string.eq_jazz'),
    $r('app.string.eq_classical'),
    $r('app.string.eq_dance'),
    $r('app.string.eq_folk'),
    $r('app.string.eq_rnb'),
    $r('app.string.eq_voice'),
    $r('app.string.eq_electro')]
  private readonly drc: Resource[] = [$r('app.string.drc_normal'),
    $r('app.string.drc_speech'),
    $r('app.string.drc_vocal'),
    $r('app.string.drc_night'),
    $r('app.string.drc_soft'),
    $r('app.string.drc_punch'),
    $r('app.string.drc_radio'),
    $r('app.string.drc_limit')]

  @Builder
  quality(download: boolean) {
    Text(download ? $r('app.string.offline_level') : $r('app.string.stream_level'))
      .fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
    SToggleGroup({ spacing: 8, value: [download ? this.sound.value.download : this.sound.value.stream],
      variant: 'outline', sizing: 'sm', wrap: true, deselectable: false, onValueChange: (values: string[]) => {
        this.sound.change(profile => {
          if (download) { profile.download = values[0] } else { profile.stream = values[0] }
        })
      } }) {
      SToggleGroupItem({ value: 'standard', text: $r('app.string.q_standard') })
      SToggleGroupItem({ value: 'higher', text: $r('app.string.q_high') })
      SToggleGroupItem({ value: 'exhigh', text: $r('app.string.q_exhigh') })
      SToggleGroupItem({ value: 'lossless', text: $r('app.string.q_lossless') })
      SToggleGroupItem({ value: 'hires', text: $r('app.string.q_hires') })
    }
  }

  @Builder
  channel(left: boolean) {
    Row({ space: 12 }) {
      Text(left ? $r('app.string.sound_left') : $r('app.string.sound_right')).fontSize(14).fontColor($r('app.color.ink'))
      SSlider({ min: 0, max: 100, step: 1, value: left ? this.sound.value.left : this.sound.value.right,
        onValueChange: (level: number) => this.sound.change(profile => {
          if (left) { profile.left = level } else { profile.right = level }
        }, false), onValueCommit: () => { this.sound.save() } }).layoutWeight(1)
      Text((left ? this.sound.value.left : this.sound.value.right) + '%').fontSize(13).fontColor($r('app.color.muted'))
    }.width('100%')
  }

  build() {
    Column({ space: 14 }) {
    Column({ space: 14 }) {
      this.quality(false)
      this.quality(true)
      Text($r('app.string.quality_note')).fontSize(13).fontColor($r('app.color.muted'))
    }.alignItems(HorizontalAlign.Start).padding(18).width('100%').borderRadius(22).backgroundColor($r('app.color.surface'))
    Column({ space: 14 }) {
      SSwitch({ label: $r('app.string.sound_eq'), checked: this.sound.value.equalizer,
        onCheckedChange: (on: boolean) => this.sound.change(profile => { profile.equalizer = on }) })
      if (this.sound.value.equalizer) {
        SToggleGroup({ spacing: 8, value: [this.sound.curve], wrap: true, sizing: 'sm', deselectable: false,
          onValueChange: (values: string[]) => this.sound.selectCurve(Number(values[0])) }) {
          ForEach(this.eq, (name: Resource, index: number) => {
            SToggleGroupItem({ value: String(index), text: name })
          }, (name: Resource) => String(name.id))
        }
        Scroll() {
          Row({ space: 6 }) {
            ForEach(bands, (hz: number, index: number) => {
              Column({ space: 6 }) {
                Text(String(this.sound.value.gains[index]) + ' dB').fontSize(11).fontColor($r('app.color.muted'))
                SSlider({ orientation: 'vertical', length: 134, min: -12, max: 12, step: 1, label: hz + ' Hz',
                  value: this.sound.value.gains[index],
                  onValueChange: (v: number) => this.sound.change(profile => { profile.gains[index] = v }, false),
                  onValueCommit: () => { this.sound.save() } })
                Text((hz < 1000 ? String(hz) : hz / 1000 + 'k') + ' Hz').fontSize(11).fontColor($r('app.color.ink'))
              }.width(48)
            }, (hz: number) => String(hz))
          }
        }.scrollable(ScrollDirection.Horizontal).width('100%').align(Alignment.Start)
      }
      SSwitch({ label: $r('app.string.sound_drc'), checked: this.sound.value.compress,
        onCheckedChange: (on: boolean) => this.sound.change(profile => { profile.compress = on }) })
      if (this.sound.value.compress) {
        SToggleGroup({ spacing: 8, value: [String(this.sound.value.preset)], wrap: true, sizing: 'sm', deselectable: false,
          onValueChange: (values: string[]) => this.sound.change(profile => { profile.preset = Number(values[0]) }) }) {
          ForEach(this.drc, (name: Resource, index: number) => {
            SToggleGroupItem({ value: String(index), text: name })
          }, (name: Resource) => String(name.id))
        }
      }
    }.alignItems(HorizontalAlign.Start).padding(18).width('100%').borderRadius(22).backgroundColor($r('app.color.surface'))
    Column({ space: 14 }) {
      Text($r('app.string.sound_channels')).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
      this.channel(true)
      this.channel(false)
      if (this.sound.failed || this.sound.limited) {
        SAlert({ compact: true, variant: 'warning',
          description: this.sound.failed ? $r('app.string.save_failed') : $r('app.string.sound_error') })
      }
      SButton({ text: $r('app.string.sound_reset'), variant: 'secondary' }).onClick(() => this.sound.reset())
    }.alignItems(HorizontalAlign.Start).padding(18).width('100%').borderRadius(22).backgroundColor($r('app.color.surface'))
    }.width('100%')
  }
}
