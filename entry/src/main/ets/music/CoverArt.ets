import { SparkUI } from '@ospark/sparkui'
import { effectKit } from '@kit.ArkGraphics2D'
import { palette } from '../theme/Palette'

@ComponentV2
export struct CoverArt {
  @Param url: string = ''
  @Param sample: boolean = false
  @Param radius: number = 24
  @Param large: boolean = false
  @Event picked: (url: string, css: string) => void = () => {}
  private ready: boolean = false
  private pending: number = -1
  private generation: number = 0
  private readonly snapshotId: string = 'cover-' + this.getUniqueId()

  aboutToDisappear(): void {
    clearTimeout(this.pending)
    this.ready = false
    this.generation++
  }

  @Monitor('sample')
  schedule(): void {
    clearTimeout(this.pending)
    const ticket = ++this.generation
    if (!this.ready || !this.sample) { return }
    this.pending = setTimeout(() => { this.extract(ticket) }, 32)
  }

  private async extract(ticket: number): Promise<void> {
    const url = this.url
    try {
      const bitmap = await this.getUIContext().getComponentSnapshot().get(this.snapshotId, { scale: this.large ? 0.2 : 1 })
      try {
        if (ticket !== this.generation) { return }
        const picker = await effectKit.createColorPicker(bitmap)
        if (ticket === this.generation && this.sample && this.url === url) {
          const main = picker.getMainColorSync()
          const detail = picker.getHighestSaturationColor()
          this.picked(url, palette({ red: main.red, green: main.green, blue: main.blue },
            { red: detail.red, green: detail.green, blue: detail.blue }))
        }
      } finally {
        await bitmap.release()
      }
    } catch {
      // A hidden or not yet drawn node may be unavailable. Keep the user's accent.
    }
  }

  build() {
    Stack() {
      SymbolGlyph($r('sys.symbol.music_note_list')).fontSize(this.large ? 64 : 20)
        .fontColor([SparkUI.theme.colors.primary])
      if (this.url) {
        Image(this.url).id(this.snapshotId).width('100%').height('100%').objectFit(ImageFit.Cover)
          .onComplete(event => {
            if (event?.loadingStatus === 1) {
              this.ready = true
              this.schedule()
            }
          })
      }
    }.width('100%').aspectRatio(1).borderRadius(this.large ? this.radius : 10).clip(true)
    .backgroundColor(SparkUI.theme.colors.muted).accessibilityLevel('no')
  }
}
