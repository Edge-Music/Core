import { common } from '@kit.AbilityKit'
import { fileIo as fs, picker } from '@kit.CoreFileKit'
import { util } from '@kit.ArkTS'
import { SAlert, SButton, SSpinner } from '@ospark/sparkui'
import { MusicModel } from '../music/MusicModel'
import { exportLibrary, previewLibrary, LibraryArchive, restoreLibrary } from './LibraryArchive'

const LIMIT = 16777216

async function save(context: common.Context, text: string): Promise<boolean> {
  const bytes = new util.TextEncoder().encodeInto(text)
  if (bytes.byteLength > LIMIT) { throw new Error() }
  const options = new picker.DocumentSaveOptions()
  options.newFileNames = ['MusicTogether-' + Date.now() + '.json']
  const files = await new picker.DocumentViewPicker(context).save(options)
  if (!files.length) { return false }
  try {
    const file = await fs.open(files[0], fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC)
    try {
      if (await fs.write(file.fd, bytes.buffer) !== bytes.byteLength) { throw new Error() }
      await fs.fsync(file.fd)
      return true
    } finally { await fs.close(file) }
  } catch {
    throw new Error('backup_write')
  }
}

async function load(context: common.Context): Promise<string | undefined> {
  const options = new picker.DocumentSelectOptions()
  options.maxSelectNumber = 1
  options.fileSuffixFilters = ['.json']
  const files = await new picker.DocumentViewPicker(context).select(options)
  if (!files.length) { return undefined }
  try {
    const file = await fs.open(files[0], fs.OpenMode.READ_ONLY)
    try {
      const size = (await fs.stat(file.fd)).size
      if (size <= 0 || size > LIMIT) { throw new Error() }
      const buffer = new ArrayBuffer(size)
      if (await fs.read(file.fd, buffer) !== size) { throw new Error() }
      return util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(buffer))
    } finally { await fs.close(file) }
  } catch {
    throw new Error('backup_read')
  }
}

@ComponentV2
export struct BackupPanel {
  @Param @Require music: MusicModel
  @Local private busy: boolean = false
  @Local private failed: boolean = false
  @Local private status?: Resource
  @Local private plan?: LibraryArchive

  private async run(action: string): Promise<void> {
    if (this.busy) { return }
    this.busy = true
    this.failed = false
    this.status = undefined
    try {
      const context = this.getUIContext().getHostContext()
      if (!context) { throw new Error() }
      await this.music.ready
      if (action === 'merge' && this.plan) {
        const skipped = this.plan.skipped + await restoreLibrary(this.plan, this.music.shelf, this.music.listening)
        this.status = $r('app.string.backup_merged', skipped)
        this.plan = undefined
      } else if (action === 'export') {
        this.plan = undefined
        await this.music.checkpoint()
        const text = exportLibrary(this.music.shelf, this.music.listening)
        if (!text) { this.status = $r('app.string.backup_empty') }
        else if (await save(context, text)) { this.status = $r('app.string.backup_saved') }
      } else {
        this.plan = undefined
        const text = await load(context)
        if (text !== undefined) { this.plan = previewLibrary(text, this.music.shelf) }
      }
    } catch { this.failed = true; this.status = $r('app.string.backup_error') } finally { this.busy = false }
  }

  build() {
    Column({ space: 12 }) {
      Text($r('app.string.backup_title')).fontWeight(FontWeight.Bold).fontSize(21).fontColor($r('app.color.ink'))
      Text($r('app.string.backup_note')).fontSize(14).fontColor($r('app.color.muted'))
      Row({ space: 10 }) {
        SButton({ text: $r('app.string.backup_export'), sizing: 'sm' }).onClick(() => this.run('export'))
        SButton({ text: $r('app.string.backup_read'), sizing: 'sm', variant: 'outline' }).onClick(() => this.run('read'))
      }
      if (this.plan) {
        Text($r('app.string.backup_preview', this.plan.tracks, this.plan.history.length, this.plan.skipped))
          .fontSize(14).fontColor($r('app.color.ink'))
        Row({ space: 8 }) {
          SButton({ text: $r('app.string.net_cancel'), variant: 'ghost', sizing: 'sm' }).onClick(() => { this.plan = undefined })
          if (this.plan.tracks || this.plan.history.length) {
            SButton({ text: $r('app.string.import_apply'), sizing: 'sm' }).onClick(() => this.run('merge'))
          }
        }
      }
      if (this.busy) { SSpinner({ sizing: 24, label: $r('app.string.fetching') }) }
      if (this.status) {
        SAlert({ compact: true, variant: this.failed ? 'warning' : 'info', description: this.status })
      }
    }.width('100%').padding(20).borderRadius(24).alignItems(HorizontalAlign.Start)
    .backgroundColor($r('app.color.surface')).enabled(!this.busy)
  }
}
