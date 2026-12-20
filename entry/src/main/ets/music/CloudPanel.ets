import { SDialog, SDialogContent, SDialogTitle, SDialogFooter, SAlert, SButton, SInput, SSpinner } from '@ospark/sparkui'
import { Entry } from './Catalog'
import { Shelf } from './Shelf'
import { NetEaseLibrary } from './Libraries'

@ComponentV2
export struct CloudPanel {
  @Param @Require shelf: Shelf
  @Param @Require service: NetEaseLibrary
  @Param list: Entry | undefined = undefined
  @Param song: Entry | undefined = undefined
  @Event changed: () => void = () => {}
  @Local private busy: boolean = false
  @Local private failed: boolean = false
  @Local private done: boolean = false
  @Local private count: number = -1
  @Local private naming: boolean = false
  @Local private draft: string = ''
  @Local private confirm: boolean = false
  @Local private choices?: Entry[]

  private async run(op: string, target?: Entry): Promise<void> {
    if (this.busy) { return }
    this.busy = true
    this.failed = false
    this.done = false
    this.confirm = false
    this.count = -1
    const scope = this.shelf.netScope()
    try {
      if (!scope) { throw new Error() }
      if (op === 'sync') {
        this.count = await this.shelf.syncHearts(owner => this.service.hearts(owner))
      } else if (op === 'choose') {
        const rows = await this.service.read({ keyword: '', kind: 'playlists' })
        if (!rows || scope !== this.shelf.netScope()) { throw new Error() }
        this.choices = rows.filter(item => !!item.managed && item.owner === scope)
      } else {
        await this.service.change(scope, op, target ?? this.list, this.draft, this.song)
        if (scope !== this.shelf.netScope()) { return }
        this.choices = undefined
        this.draft = ''
        this.naming = false
        this.done = true
        if (!this.song || op === 'del' || this.list?.id === target?.id) { this.changed() }
      }
    } catch { this.failed = true } finally { this.busy = false }
  }

  build() {
    Column({ space: 8 }) {
      if (this.song) {
        Row({ space: 6 }) {
          SButton({ text: $r('app.string.net_add'), sizing: 'sm', variant: 'outline' })
            .onClick(() => this.run('choose'))
          if (this.list?.managed && !this.confirm) {
            SButton({ text: $r('app.string.net_remove'), sizing: 'sm', variant: 'ghost' })
              .onClick(() => { this.confirm = true })
          }
        }
        if (this.choices) {
          if (!this.choices.length) { Text($r('app.string.net_empty')).fontColor($r('app.color.muted')) }
          ForEach(this.choices, (item: Entry) => {
            SButton({ text: item.title, variant: 'outline', block: true }).onClick(() => this.run('add', item))
          }, (item: Entry) => item.id)
        }
      } else if (!this.list || this.list.managed) {
        Row({ space: 10 }) {
          SButton({ text: this.list ? $r('app.string.net_rename') : $r('app.string.net_create'),
            icon: this.list ? 'pencil' : 'plus', variant: 'secondary', sizing: 'sm' })
            .onClick(() => { this.failed = false; this.draft = this.list?.title ?? ''; this.naming = true })
          if (this.list && !this.confirm) {
            SButton({ text: $r('app.string.net_delete'), icon: 'trash', variant: 'ghost', sizing: 'sm' })
              .onClick(() => { this.confirm = true })
          } else if (!this.list) {
            SButton({ text: $r('app.string.net_sync'), variant: 'outline', sizing: 'sm', disabled: this.shelf.busy })
              .onClick(() => this.run('sync'))
          }
          SDialog({ open: this.naming!! }) {
            SDialogContent({ showCloseButton: false }) {
              SDialogTitle({ text: this.list ? $r('app.string.local_rename') : $r('app.string.local_new') })
              SInput({ value: this.draft, placeholder: $r('app.string.net_name'),
                onValueChange: (v: string) => { this.draft = v } })
              if (this.failed) { SAlert({ compact: true, variant: 'warning', description: $r('app.string.net_failed') }) }
              SDialogFooter() {
                SButton({ text: $r('app.string.net_cancel'), variant: 'ghost', disabled: this.busy })
                  .onClick(() => { this.naming = false; this.failed = false })
                SButton({ text: $r('app.string.local_save'), loading: this.busy,
                  disabled: !this.draft.trim() || this.draft.trim().length > 40 })
                  .onClick(() => this.run(this.list ? 'rename' : 'create'))
              }
            }
          }
        }.width('100%')
      } else if (!this.list.protectedList) {
        SButton({ text: this.list.subscribed ? $r('app.string.net_unfollow') : $r('app.string.net_follow'),
          sizing: 'sm', variant: 'outline' }).onClick(() => this.run(this.list?.subscribed ? 'unfollow' : 'follow'))
      }
      if (this.confirm) {
        Text($r('app.string.net_confirm', this.list?.title ?? '')).fontSize(14).fontColor($r('app.color.ink'))
        Row({ space: 8 }) {
          SButton({ text: $r('app.string.net_cancel'), variant: 'ghost', sizing: 'sm' })
            .onClick(() => { this.confirm = false })
          SButton({ text: this.song ? $r('app.string.net_remove') : $r('app.string.net_delete'),
            variant: 'destructive', sizing: 'sm' }).onClick(() => this.run(this.song ? 'del' : 'delete'))
        }
      }
      if (this.busy) {
        SSpinner({ sizing: 22, label: $r('app.string.fetching') })
      } else if (this.failed) {
        SAlert({ compact: true, variant: 'warning', description: $r('app.string.net_failed') })
      } else if (this.done || this.count >= 0) {
        SAlert({ compact: true, variant: 'success', description: this.done ? $r('app.string.net_done') :
          $r('app.string.net_count', this.count) })
      }
    }.width('100%').alignItems(HorizontalAlign.Start).enabled(!this.busy)
  }
}
