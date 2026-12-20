import { common, bundleManager } from '@kit.AbilityKit'
import { legacyCache } from '../upgrade/LegacyCache'
import { MusicModel } from '../music/MusicModel'
import { SAlert, SButton, SSwitch, SparkUI } from '@ospark/sparkui'

@ComponentV2
export struct InfoPanel {
  @Param @Require music: MusicModel
  @Param tab: string = 'privacy'
  @Local private version: string = ''
  @Local private oldSongs: number = 0
  @Local private oldRequests: number = 0
  @Local private clearing: boolean = false
  @Local private confirmOld: string = ''
  @Local private count: number = 0
  @Local private bytes: number = 0
  @Local private confirm: boolean = false
  @Local private failed: boolean = false

  aboutToAppear(): void {
    if (this.tab === 'storage') { this.inspect() }
    try {
      this.version = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).versionName
    } catch {}
  }

  private async inspect(clear: boolean = false): Promise<void> {
    if (this.clearing) { return }
    this.clearing = true
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext
    const target = this.confirmOld
    this.confirmOld = ''
    this.confirm = false
    this.failed = false
    this.count = this.music.cacheCount()
    try { this.bytes = await this.music.offline.partialBytes(clear) } catch { this.failed = true }
    try {
      if (target) { await legacyCache(context, target === 'audio', true) }
      this.oldSongs = await legacyCache(context, true, false)
      this.oldRequests = await legacyCache(context, false, false)
    } catch { this.failed = true } finally { this.clearing = false }
  }

  @Builder
  oldRow(audio: boolean) {
    Row({ space: 8 }) {
      Text(audio ? $r('app.string.old_songs', this.oldSongs) : $r('app.string.old_requests', this.oldRequests))
        .fontColor($r('app.color.ink')).layoutWeight(1)
      if (this.confirmOld === (audio ? 'audio' : 'requests')) {
        SButton({ sizing: 'sm', variant: 'ghost', text: $r('app.string.account_cancel') })
          .onClick(() => { this.confirmOld = '' })
        SButton({ sizing: 'sm', variant: 'destructive', text: $r('app.string.partial_confirm') })
          .onClick(() => this.inspect())
      } else {
        SButton({ sizing: 'sm', variant: 'outline', text: $r('app.string.cache_clear'), disabled: this.clearing })
          .onClick(() => { this.confirm = false; this.confirmOld = audio ? 'audio' : 'requests' })
      }
    }.width('100%')
  }

  private async open(url: string): Promise<void> {
    this.failed = false
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext
      await context.startAbility({ action: 'ohos.want.action.viewData', uri: url })
    } catch { this.failed = true }
  }

  build() {
    Column({ space: 14 }) {
      if (this.tab === 'privacy') {
        Text($r('app.string.data_use')).fontSize(14).fontColor($r('app.color.muted'))
        SSwitch({ card: true, checked: this.music.personal.remember, label: $r('app.string.keep_search'),
          onCheckedChange: (on: boolean) => {
            this.music.rememberSearch(on)
          } })
        SSwitch({ card: true, checked: this.music.personal.listening, label: $r('app.string.keep_listening'),
          description: $r('app.string.keep_listening_note'), onCheckedChange: (on: boolean) => {
            this.music.personal.listening = on
            this.music.personal.save()
          } })
      } else if (this.tab === 'storage') {
        Text($r('app.string.search_cache_count', this.count)).fontColor($r('app.color.ink'))
        SButton({ text: $r('app.string.cache_clear'), variant: 'outline', disabled: !this.count })
          .onClick(() => { this.music.clearCache(); this.count = 0 })
        if (this.oldSongs) { this.oldRow(true) }
        if (this.oldRequests) { this.oldRow(false) }
        Text($r('app.string.partial_size', (this.bytes / 1048576).toFixed(2))).fontColor($r('app.color.ink'))
        Text($r('app.string.partial_note')).fontSize(14).fontColor($r('app.color.muted'))
        Row({ space: 8 }) {
          SButton({ text: this.confirm ? $r('app.string.account_cancel') : $r('app.string.account_retry'),
            variant: 'ghost', sizing: 'sm' }).onClick(() => { this.confirmOld = ''; this.inspect() })
          SButton({ text: this.confirm ? $r('app.string.partial_confirm') : $r('app.string.partial_clear'),
            variant: this.confirm ? 'destructive' : 'outline', sizing: 'sm', disabled: !this.bytes,
            loading: this.music.offline.cleaning }).onClick(() => {
              this.confirmOld = ''
              if (this.confirm) { this.inspect(true) } else { this.confirm = true }
            })
        }
      } else {
        Text($r('app.string.product_name')).fontSize(24).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
        Text(this.version).fontSize(14).fontColor(SparkUI.theme.colors.primary)
        Text($r('app.string.about_story')).fontSize(15).fontColor($r('app.color.muted'))
        Text($r('app.string.about_libraries')).fontSize(13).fontColor($r('app.color.muted'))
        SButton({ text: $r('app.string.omsp_docs'), variant: 'ghost' })
          .onClick(() => this.open('https://github.com/Edge-Music/Docs'))
      }
      if (this.failed || this.music.personal.failed) {
        SAlert({ compact: true, variant: 'warning', description: $r('app.string.pref_failed') })
      }
    }.width('100%').alignItems(HorizontalAlign.Start).backgroundColor($r('app.color.surface')).padding(20).borderRadius(24)
  }
}
