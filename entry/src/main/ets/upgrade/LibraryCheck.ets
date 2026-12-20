import { SAlert, SButton } from '@ospark/sparkui'
import { inspectDeviceLibrary } from './InspectDevice'
import { LibrarySummary } from './LegacyLibrary'
import { MusicModel } from '../music/MusicModel'
import { ImportPlan, planImport } from './Migration'

interface MetricArgs {
  label: Resource
  count: number
}

@ComponentV2
export struct LibraryCheck {
  @Param @Require music: MusicModel
  @Event restoreMode: (mode: string) => Promise<void> = async () => {}
  @Local private plan?: ImportPlan
  @Local private copied: number = -1
  @Local private imported: boolean = false
  @Local private importError: boolean = false
  @Local private skipped: number = 0
  @Local private busy: boolean = false
  @Local private failed: boolean = false
  @Local private summary?: LibrarySummary

  private async inspect(): Promise<void> {
    if (this.busy) { return }
    this.busy = true
    this.failed = false
    this.plan = undefined
    this.copied = -1
    this.imported = false
    this.importError = false
    this.skipped = 0
    this.summary = undefined
    try {
      const context = this.getUIContext().getHostContext()
      if (context) {
        await this.music.ready
        const old = await inspectDeviceLibrary(context)
        this.summary = old.summary
        this.plan = planImport(old, this.music.shelf, !this.music.playback.track && !this.music.storageFailed)
        this.skipped = this.plan.skipped
      } else {
        this.failed = true
      }
    } catch {
      this.failed = true
    } finally {
      this.busy = false
    }
  }

  private async copyAudio(): Promise<void> {
    const context = this.getUIContext().getHostContext()
    if (!context || this.busy || !this.plan) { return }
    this.busy = true
    this.importError = false
    try {
      this.copied = await this.music.offline.copyOld(context, this.plan.audio)
    } catch { this.importError = true } finally { this.busy = false }
  }

  private async applyPlan(): Promise<void> {
    const plan = this.plan
    if (this.busy || !plan || this.imported) { return }
    this.busy = true
    this.importError = false
    try {
      this.skipped = plan.skipped + await this.music.importLegacy(plan)
      if (plan.theme) { await this.restoreMode(plan.theme) }
      this.imported = true
    } catch {
      this.importError = true
    } finally { this.busy = false }
  }

  @Builder
  metric($$: MetricArgs) {
    Row({ space: 16 }) {
      Text($$.label).fontSize(15).fontColor($r('app.color.muted')).layoutWeight(1)
      Text(String($$.count)).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
    }.width('100%').accessibilityGroup(true)
  }

  build() {
    Column({ space: 12 }) {
      Text($r('app.string.legacy_title')).fontWeight(FontWeight.Medium).fontSize(18).fontColor($r('app.color.ink'))
      Text($r('app.string.legacy_hint')).fontSize(14).fontColor($r('app.color.muted'))
      if (this.failed) {
        SAlert({ variant: 'destructive', description: $r('app.string.legacy_error'), soft: true })
      } else if (this.summary) {
        if (this.summary.downloadError) {
          SAlert({ variant: 'warning', description: $r('app.string.old_unreadable'), soft: true })
        }
        if (!this.summary.detected) {
          SAlert({ description: $r('app.string.legacy_empty'), soft: true })
        } else {
          this.metric({ label: $r('app.string.legacy_sources'), count: this.summary.sources })
          this.metric({ label: $r('app.string.legacy_queue'), count: this.summary.queued })
          this.metric({ label: $r('app.string.legacy_lists'), count: this.summary.collections })
          this.metric({ label: $r('app.string.legacy_tracks'), count: this.summary.collected })
          this.metric({ label: $r('app.string.legacy_history'), count: this.summary.history })
          if (!this.summary.downloadError) { this.metric({ label: $r('app.string.old_download'), count: this.summary.downloads }) }
          if (this.summary.invalid + this.summary.conflicts + this.summary.unresolved + this.summary.orphans > 0) {
            SAlert({ variant: 'warning', description: $r('app.string.legacy_warning'), soft: true })
            if (this.summary.invalid > 0) { this.metric({ label: $r('app.string.legacy_invalid'), count: this.summary.invalid }) }
            if (this.summary.conflicts > 0) { this.metric({ label: $r('app.string.legacy_conflicts'), count: this.summary.conflicts }) }
            if (this.summary.unresolved > 0) { this.metric({ label: $r('app.string.legacy_unresolved'), count: this.summary.unresolved }) }
            if (this.summary.orphans > 0) { this.metric({ label: $r('app.string.legacy_orphans'), count: this.summary.orphans }) }
          }
        }
      }
      if (this.skipped > 0) {
        this.metric({ label: $r('app.string.import_skipped'), count: this.skipped })
        Text($r('app.string.import_accounts')).fontSize(13).fontColor($r('app.color.muted'))
      }
      if (this.plan && this.plan.audio.length > 0) {
        Text($r('app.string.old_detail')).fontSize(13).fontColor($r('app.color.muted'))
        if (this.copied >= 0) {
          Text($r('app.string.old_added', this.copied, this.plan.audio.length - this.copied))
            .fontSize(14).fontColor($r('app.color.ink'))
        }
        SButton({ text: $r('app.string.old_copy'), loading: this.busy, variant: 'outline', block: true })
          .onClick(() => this.copyAudio())
      }
      if (this.plan && !this.imported && this.plan.hasChanges()) {
        Text($r('app.string.import_preview')).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
        this.metric({ label: $r('app.string.legacy_lists'), count: this.plan.lists.length })
        this.metric({ label: $r('app.string.legacy_history'), count: this.plan.history.length })
        this.metric({ label: $r('app.string.legacy_queue'), count: this.plan.queue.length })
        Text($r('app.string.import_detail')).fontSize(13).fontColor($r('app.color.muted'))
        SButton({ text: $r('app.string.import_apply'), loading: this.busy, block: true })
          .onClick(() => this.applyPlan())
      }
      if (this.imported) {
        SAlert({ description: $r('app.string.import_done'), soft: true })
      }
      if (this.importError) {
        SAlert({ variant: 'warning', description: $r('app.string.import_failed'), soft: true })
      }
      SButton({ text: $r('app.string.legacy_action'), variant: 'outline', loading: this.busy, block: true })
        .onClick(() => { this.inspect() })
    }.alignItems(HorizontalAlign.Start).width('100%').padding(20).borderRadius(24)
    .backgroundColor($r('app.color.surface'))
  }
}
