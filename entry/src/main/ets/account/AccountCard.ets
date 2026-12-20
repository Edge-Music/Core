import { SSheet, SSheetContent, SSheetTitle, SDialog, SDialogContent, SDialogTitle, SAvatar, SparkUI, SButton, SInput, SAlert, SSwitch } from '@ospark/sparkui'
import { DeviceSession } from './DeviceSession'
import { SignIn, SignInProvider, SignInView } from './SignIn'
import { NetEase } from './NetEase'
import { Omsp, endpointValid } from './Omsp'

@ComponentV2
export struct AccountCard {
  @Event onAccountChange: () => void = () => {}
  @Param slot: string = 'omsp'
  @Param alias: string = ''
  @Param last: boolean = false
  @Param saving: boolean = false
  @Event rename: (name: string) => Promise<boolean> = async () => false
  @Event move: (delta: number) => void = () => {}
  @Local private editing: boolean = false
  @Local private draft: string = ''
  @Param number: number = 1
  @Event removeSlot: () => void = () => {}
  @Param local: boolean = false
  @Param included: boolean = true
  @Event include: (enabled: boolean) => void = () => {}
  @Local private view: SignInView = { phase: 'restoring' }
  @Local private endpoint: string = ''
  @Local private token: string = ''
  @Local private expanded: boolean = false
  @Local private confirmRemoval: boolean = false
  @Local private replacing: boolean = false
  private attempt?: SignIn
  private store?: DeviceSession

  aboutToAppear(): void {
    this.store = new DeviceSession(this.local ? 'netease' : this.slot)
    this.restore()
  }

  aboutToDisappear(): void {
    this.attempt?.cancel()
    this.token = ''
  }

  private async restore(): Promise<void> {
    this.view = { phase: 'restoring' }
    try {
      const session = await this.store?.read()
      this.view = session ? { phase: 'saved', user: session.user } : { phase: 'idle' }
    } catch {
      this.view = { phase: 'unavailable' }
    }
  }

  private async reconnect(): Promise<void> {
    const previous = this.view.user
    if (!previous || this.view.phase === 'checking') { return }
    this.view = { phase: 'checking', user: previous }
    try {
      const session = await this.store?.read()
      if (!session) { this.cancel(); return }
      const provider: SignInProvider = this.local ? new NetEase() : new Omsp(session.endpoint)
      const current = await provider.identify(session.credential)
      if (current.id !== previous.id) { throw new Error() }
      this.view = { phase: 'connected', user: current }
    } catch {
      // A failed request is not proof that the local credential expired.
      this.view = { phase: 'offline', user: previous }
    }
  }

  private accountStatus(): Resource {
    switch (this.view.phase) {
      case 'checking': return $r('app.string.account_verifying')
      case 'offline': return $r('app.string.account_offline')
      case 'saved': return $r('app.string.account_saved')
      default: return $r('app.string.account_connected')
    }
  }

  private cancel(): void {
    this.attempt?.cancel()
    this.token = ''
    this.endpoint = ''
    this.expanded = false
    if (this.replacing) {
      this.replacing = false
      this.restore()
      return
    }
    this.view = { phase: 'idle' }
  }

  private begin(manual: boolean): void {
    if (!this.store) { return }
    const address = this.endpoint.trim()
    if (!this.local && !endpointValid(address)) {
      this.view = { phase: 'address' }
      return
    }
    this.attempt?.cancel()
    const provider: SignInProvider = this.local ? new NetEase() : new Omsp(address)
    this.attempt = new SignIn(provider, this.store, address, (view: SignInView) => {
      this.view = view
      if (view.user) {
        this.replacing = false
        this.onAccountChange()
        this.expanded = false
        this.endpoint = ''
      }
    })
    const input = manual ? this.token : undefined
    this.token = ''
    this.attempt.start(input)
  }

  private async removeSession(): Promise<void> {
    this.confirmRemoval = false
    this.view = { phase: 'restoring' }
    try {
      await this.store?.clear()
      this.onAccountChange()
      this.cancel()
    } catch {
      this.view = { phase: 'unavailable' }
    }
  }

  private status(): Resource {
    switch (this.view.phase) {
      case 'waiting': return this.local ? $r('app.string.scan_netease') : $r('app.string.scan_omsp')
      case 'confirm': return $r('app.string.scan_confirm')
      case 'retry': return $r('app.string.scan_retry')
      case 'loading': return $r('app.string.scan_loading')
      case 'expired': return $r('app.string.scan_expired')
      case 'verifying': return $r('app.string.account_verifying')
      case 'saving': return $r('app.string.account_saving')
      case 'storage': return $r('app.string.account_storage_error')
      case 'address': return $r('app.string.omsp_address_error')
      default: return $r('app.string.account_failed')
    }
  }

  @Builder
  form() {
    if (this.replacing) {
      Text($r('app.string.source_replace_note')).fontSize(14).fontColor($r('app.color.muted'))
    }
    if (this.view.qr) {
      Column() {
        if (this.view.qr.startsWith('data:image/')) {
          Image(this.view.qr).width(180).height(180).objectFit(ImageFit.Contain)
            .onError(() => {
              if (this.view.qr?.startsWith('data:image/')) {
                this.attempt?.cancel()
                this.view = { phase: 'failed' }
              }
            })
        } else {
          QRCode(this.view.qr).width(180).height(180).color($r('app.color.qr_ink'))
            .backgroundColor($r('app.color.qr_paper'))
        }
      }.padding(18).backgroundColor($r('app.color.qr_paper')).borderRadius(16).alignSelf(ItemAlign.Center)
    }
    if (this.view.phase !== 'idle') {
      Text(this.status()).fontSize(14).fontColor($r('app.color.muted'))
      if (this.view.storageCode !== undefined) {
        Text($r('app.string.store_code', String(this.view.storageCode))).fontSize(13).fontColor($r('app.color.muted'))
      }
    }
    if (!this.view.qr && !['loading', 'verifying', 'saving'].includes(this.view.phase)) {
      if (!this.local) {
        SInput({ value: this.endpoint, placeholder: $r('app.string.omsp_address'),
          onValueChange: (value: string) => { this.endpoint = value } })
        SInput({ value: this.token, inputType: 'password', placeholder: $r('app.string.omsp_token'),
          onValueChange: (value: string) => { this.token = value } })
      }
      SButton({ block: true, text: this.token.trim() ? $r('app.string.account_connect') : $r('app.string.scan_generate') })
        .onClick(() => this.begin(!!this.token.trim()))
    }
    if (this.view.phase !== 'saving') {
      SButton({ block: true, variant: 'ghost', text: $r('app.string.account_cancel') }).onClick(() => this.cancel())
    }
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 4 }) {
        Text(this.local ? $r('app.string.provider_netease') : this.alias || $r('app.string.source_number', this.number))
          .layoutWeight(1).fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (!this.local) {
          SButton({ icon: 'pencil', sizing: 'icon-sm', variant: 'ghost', disabled: this.saving })
            .accessibilityText($r('app.string.source_alias')).onClick(() => {
              this.draft = this.alias
              this.editing = !this.editing
            })
          if (this.number > 1 && !(this.number === 2 && this.last)) {
            SButton({ icon: 'chevron-up', sizing: 'icon-sm', variant: 'ghost', disabled: this.saving || this.number === 2 })
              .accessibilityText($r('app.string.source_up')).onClick(() => this.move(-1))
            SButton({ icon: 'chevron-down', sizing: 'icon-sm', variant: 'ghost', disabled: this.saving || this.last })
              .accessibilityText($r('app.string.source_down')).onClick(() => this.move(1))
          }
        }
      }.width('100%')
      SDialog({ open: this.editing!! }) {
        SDialogContent({ showCloseButton: false }) {
          SDialogTitle({ text: $r('app.string.source_alias') })
          SInput({ value: this.draft, clearable: true, placeholder: $r('app.string.source_hint'),
            onValueChange: (value: string) => { this.draft = Array.from(value).slice(0, 18).join('') } })
          Row({ space: 8 }) {
            SButton({ text: $r('app.string.account_cancel'), sizing: 'sm', variant: 'ghost', disabled: this.saving })
              .onClick(() => { this.editing = false })
            SButton({ text: $r('app.string.local_save'), sizing: 'sm', disabled: this.saving })
              .onClick(async () => { if (await this.rename(this.draft)) { this.editing = false } })
          }
        }
      }
      SSheet({ open: this.expanded, onOpenChange: (open: boolean) => {
        if (!open && this.view.phase !== 'saving' && !this.view.user) { this.cancel() }
      } }) {
        SSheetContent({ side: 'bottom', showCloseButton: false, dismissOnOutside: this.view.phase !== 'saving' }) {
          SSheetTitle({ text: this.local ? $r('app.string.provider_netease') : this.alias || $r('app.string.source_number', this.number) })
          Scroll() {
            Column({ space: 14 }) {
              this.form()
            }.width('100%').padding(6).alignItems(HorizontalAlign.Start)
          }.width('100%').constraintSize({ maxHeight: '70%' }).align(Alignment.Top)
        }
      }
      if (this.view.user) {
        Row({ space: 10 }) {
          SAvatar({ src: this.view.user.avatar, fallback: Array.from(this.view.user.name)[0] ?? '',
            sizing: 36, label: this.view.user.name })
          Text(this.view.user.name).fontSize(16).fontColor($r('app.color.ink')).maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        }.width('100%')
        SSwitch({ checked: this.included, label: $r('app.string.source_participate'),
          onCheckedChange: (on: boolean) => this.include(on) })
        Text(this.accountStatus())
          .fontSize(14).fontColor($r('app.color.muted'))
        if (this.confirmRemoval) {
          SButton({ variant: 'destructive', block: true, text: $r('app.string.account_forget') })
            .onClick(() => { this.removeSession() })
          SButton({ variant: 'ghost', block: true, text: $r('app.string.account_cancel') })
            .onClick(() => { this.confirmRemoval = false })
        } else {
          if (this.view.phase !== 'connected') {
            SButton({ variant: 'secondary', block: true, text: $r('app.string.account_check'),
              loading: this.view.phase === 'checking' }).onClick(() => { this.reconnect() })
          }
          if (!this.local) {
            SButton({ variant: 'outline', block: true, text: $r('app.string.source_replace'),
              disabled: this.view.phase === 'checking' }).onClick(() => {
              this.replacing = true
              this.endpoint = ''
              this.token = ''
              this.view = { phase: 'idle' }
              this.expanded = true
            })
          }
          SButton({ variant: 'outline', block: true, disabled: this.view.phase === 'checking',
            text: $r('app.string.account_signout') })
            .onClick(() => { this.confirmRemoval = true })
        }
      } else if (this.view.phase === 'unavailable') {
        SAlert({ variant: 'warning', description: $r('app.string.account_unavailable'),
          actionLabel: $r('app.string.account_retry'), onAction: () => { this.restore() } })
      } else {
        if (!this.local && !this.replacing && this.slot !== 'omsp' && this.view.phase === 'idle') {
          SButton({ text: $r('app.string.remove_source'), variant: 'ghost', sizing: 'sm' })
            .onClick(() => this.removeSlot())
        }
        Text(this.local ? $r('app.string.netease_note') : $r('app.string.omsp_note'))
          .fontSize(14).fontColor($r('app.color.muted'))
        SButton({ text: $r('app.string.account_signin'), block: true, loading: this.view.phase === 'restoring' })
          .onClick(() => {
            if (this.view.phase !== 'idle') { return }
            this.expanded = true
            if (this.local) { this.begin(false) }
          })
      }
    }.padding(20).width('100%').alignItems(HorizontalAlign.Start)
    .borderRadius(24).backgroundColor($r('app.color.surface'))
  }
}
