import { LengthMetrics } from '@kit.ArkUI'
import { pageMotion } from '../theme/PageMotion'
import { CoverArt } from './CoverArt'
import { SToggleGroup, SToggleGroupItem } from '@ospark/sparkui'
import { CloudPanel } from './CloudPanel'
import { NetEaseLibrary } from './Libraries'
import { SParticleBurst, SDialog, SDialogContent, SDialogTitle, SDialogFooter, SAlert, SButton, SInput, SparkUI, SSpinner } from '@ospark/sparkui'
import { Offline } from './Offline'
import { Entry, identity } from './Catalog'
import { Collection, Shelf } from './Shelf'

@ComponentV2
export struct CollectionPanel {
  @Param @Require offline: Offline
  @Local private destination: string = 'local'
  @Local private columns: number = 1
  @Param @Require shelf: Shelf
  @Param service: NetEaseLibrary | undefined = undefined
  @Param parentList: Entry | undefined = undefined
  @Event changed: () => void = () => {}
  @Param current: Entry | undefined = undefined
  @Event next: (track: Entry) => void = () => {}
  @Event related: (track: Entry, album: boolean) => void = () => {}
  @Param downloaded: boolean = false
  @Param available: boolean = false
  @Event download: (track: Entry) => void = () => {}
  @Param particles: boolean = true
  @Param particleCount: number = 48
  @Local pulse: number = 0
  @Local naming: boolean = false
  @Local draft: string = ''
  @Local editing: string = ''
  @Local deleting: string = ''

  private message(): Resource {
    switch (this.shelf.status) {
      case 'name': return $r('app.string.local_invalid')
      case 'read': return $r('app.string.local_read')
      case 'unknown': return $r('app.string.heart_unknown')
      case 'cloud': return $r('app.string.heart_error')
      case 'cache': return $r('app.string.heart_cache')
      default: return $r('app.string.local_write')
    }
  }

  private async save(): Promise<void> {
    if (await this.shelf.nameList(this.editing, this.draft)) {
      this.naming = false
      this.draft = ''
      this.editing = ''
    }
  }

  @Builder
  editor() {
    SButton({ icon: 'plus', text: $r('app.string.local_new'), disabled: this.shelf.busy })
      .onClick(() => { this.editing = ''; this.draft = ''; this.naming = true })
    SDialog({ open: this.naming!! }) {
      SDialogContent({ showCloseButton: false }) {
        SDialogTitle({ text: this.editing ? $r('app.string.local_rename') : $r('app.string.local_new') })
        SInput({ value: this.draft, placeholder: $r('app.string.local_name'),
        onValueChange: (v: string) => { this.draft = v }, onSubmit: (v: string) => {
          this.draft = v
          this.save()
        } })
        if (this.shelf.status) {
          SAlert({ compact: true, variant: 'warning', description: this.message() })
        }
        SDialogFooter() {
          SButton({ text: $r('app.string.account_cancel'), variant: 'ghost', disabled: this.shelf.busy })
            .onClick(() => { this.naming = false; this.shelf.status = '' })
          SButton({ text: $r('app.string.local_save'), disabled: this.shelf.busy || !this.draft.trim() })
            .onClick(() => this.save())
        }
      }
    }
  }

  @Builder
  favorite(song: Entry) {
    Row({ space: 14 }) {
      Stack() { CoverArt({ url: this.offline.coverFor(song, 240), radius: 14 }) }
        .width(76).height(76).borderRadius(14).clip(true)
      Column({ space: 5 }) {
        Text(song.title).fontSize(20).fontColor($r('app.color.ink')).fontWeight(FontWeight.Bold)
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(song.subtitle).fontSize(14).fontColor($r('app.color.muted')).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(song.provider === 'local' ? $r('app.string.device_label') :
          song.provider === 'netease' ? $r('app.string.source_ncm') : $r('app.string.source_omsp'))
          .fontColor(SparkUI.theme.colors.primary).fontSize(12)
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
    }.width('100%')
    if (song.provider !== 'local') {
      Row({ space: 10 }) {
        Stack() {
          if (this.particles) {
            SParticleBurst({ trigger: this.pulse, count: this.particleCount, duration: 760, spin: 0,
              color: SparkUI.theme.colors.primary }).width(92).height(92).position({ x: 0, y: -26 }).hitTestBehavior(HitTestMode.None)
          }
          if (this.shelf.checking) {
            SSpinner({ sizing: 22, label: $r('app.string.fetching') })
          } else if (this.shelf.cloud === undefined) {
            SButton({ text: $r('app.string.account_retry'), icon: 'refresh-cw', block: true, disabled: this.shelf.busy })
              .onClick(() => this.shelf.inspect(song))
          } else {
            SButton({ text: this.shelf.cloud ? $r('app.string.heart_yes') : $r('app.string.heart_no'),
              icon: 'heart', variant: this.shelf.cloud ? 'secondary' : 'default', block: true, disabled: this.shelf.busy })
              .onClick(async () => {
                await this.shelf.favorite(!this.shelf.cloud)
                if (this.particles && this.shelf.action === song && this.shelf.cloud) { this.pulse++ }
              })
          }
        }.layoutWeight(1).height(40)
        SButton({ text: this.downloaded ? $r('app.string.offline_existing') : $r('app.string.offline_download'),
          icon: 'download', variant: 'secondary', disabled: !this.available || !song.playable })
          .layoutWeight(1).onClick(() => this.download(song))
      }.width('100%')
    }
    Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
      if (song.playable && (!this.current || identity(this.current) !== identity(song))) {
        SButton({ text: this.current ? $r('app.string.play_next') : $r('app.string.play_music'),
          variant: 'outline', disabled: this.shelf.busy }).onClick(() => this.next(song))
      }
      if (song.artistId && song.artistNames?.[0]) {
        SButton({ text: $r('app.string.view_artist'), variant: 'outline', disabled: this.shelf.busy })
          .onClick(() => this.related(song, false))
      }
      if (song.albumId && song.albumName) {
        SButton({ text: $r('app.string.view_album'), variant: 'outline', disabled: this.shelf.busy })
          .onClick(() => this.related(song, true))
      }
    }.width('100%')
    if (this.service && song.provider === 'netease') {
      SToggleGroup({ value: [this.destination], deselectable: false, spacing: 8, variant: 'outline',
        onValueChange: (value: string[]) => { if (value[0]) { this.destination = value[0] } } }) {
        SToggleGroupItem({ value: 'local', text: $r('app.string.my_collection') })
        SToggleGroupItem({ value: 'cloud', text: $r('app.string.nav_cloud') })
      }
    } else {
      Text($r('app.string.local_organize')).fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
    }
  }

  private covers(list: Collection): string[] {
    const urls: string[] = []
    const covers = this.offline.artworkBySong
    if (!covers.size) { return urls }
    for (const song of list.tracks) {
      const url = covers.get(identity(song))
      if (url && !urls.includes(url)) { urls.push(url) }
      if (urls.length === 4) { break }
    }
    return urls
  }

  @Builder
  mosaic(urls: string[]) {
    Stack() {
      SymbolGlyph($r('sys.symbol.music_note_list')).fontSize(21).fontColor([SparkUI.theme.colors.primary])
      if (urls.length === 4) {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(urls, (url: string) => {
            Image(url).width(24).height(24).objectFit(ImageFit.Cover)
          }, (url: string) => url)
        }.width(48).height(48)
      } else if (urls.length) {
        Image(urls[0]).width(48).height(48).objectFit(ImageFit.Cover)
      }
    }.width(48).height(48).clip(true).borderRadius(12).backgroundColor(SparkUI.theme.colors.muted)
    .accessibilityLevel('no')
  }

  @Builder
  row(list: Collection) {
    Column({ space: 8 }) {
      Row({ space: 10 }) {
        if (!this.shelf.action) { this.mosaic(this.covers(list)) }
        Text(list.id === 'hearts' ? $r('app.string.local_hearts') : list.name)
          .fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        Text(String(list.tracks.length)).fontSize(14).fontColor($r('app.color.muted'))
        if (this.shelf.action) {
          SButton({ text: this.shelf.contains(list.id, this.shelf.action) ?
            $r('app.string.local_remove') : $r('app.string.local_add'), sizing: 'sm', disabled: this.shelf.busy })
            .onClick(() => {
              const song = this.shelf.action
              if (song) { this.shelf.membership(list.id, song, !this.shelf.contains(list.id, song)) }
            })
        } else {
          SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([$r('app.color.muted')])
        }
      }.width('100%').focusable(true).onClick(() => {
        if (!this.shelf.action && !this.shelf.busy) { this.shelf.selected = list.id }
      })
      if (!this.shelf.action && list.id !== 'hearts') {
        if (this.deleting === list.id) {
          Text($r('app.string.local_confirm')).fontSize(14).fontColor($r('app.color.muted'))
          Row() {
            SButton({ text: $r('app.string.account_cancel'), sizing: 'sm', variant: 'secondary' })
              .onClick(() => { this.deleting = '' })
            SButton({ text: $r('app.string.local_delete'), sizing: 'sm', variant: 'destructive', disabled: this.shelf.busy })
              .onClick(() => { this.shelf.deleteList(list.id) })
          }
        } else {
          Row() {
            SButton({ text: $r('app.string.local_rename'), sizing: 'sm', variant: 'ghost' })
              .onClick(() => { this.editing = list.id; this.draft = list.name; this.deleting = ''; this.naming = true })
            SButton({ icon: 'trash', sizing: 'icon-sm', variant: 'ghost' })
              .accessibilityText($r('app.string.local_delete'))
              .onClick(() => { this.deleting = list.id; this.editing = ''; this.draft = '' })
          }
        }
      }
    }.width('100%').padding(14).borderRadius(16).backgroundColor($r('app.color.surface'))
    .alignItems(HorizontalAlign.Start)
  }

  private scroll: Scroller = new Scroller()

  build() {
    Column({ space: 12 }) {
      if (this.shelf.action) {
        Row({ space: 10 }) {
          SButton({ icon: 'chevron-left', sizing: 'icon', variant: 'ghost' })
            .accessibilityText($r('app.string.return_results')).onClick(() => { this.shelf.action = undefined })
          Text($r('app.string.song_manage')).fontSize(18).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
            .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }.width('100%')
      }
      Scroll(this.scroll) {
        Column({ space: 12 }) {
          if (this.shelf.action) {
            this.favorite(this.shelf.action)
            if (this.destination === 'cloud' && this.service && this.shelf.action.provider === 'netease') {
              CloudPanel({ shelf: this.shelf, service: this.service, song: this.shelf.action,
                list: this.parentList, changed: () => this.changed() })
                .transition(pageMotion('tabs', 6))
            }
          } else {
            Text($r('app.string.local_description')).fontSize(14).fontColor($r('app.color.muted'))
          }
          if (this.shelf.status) {
            SAlert({ variant: 'warning', compact: true, description: this.message() })
          }
          if (this.shelf.ready && (!this.shelf.action || this.destination === 'local')) {
            this.editor()
            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
              ForEach(this.shelf.lists, (list: Collection) => {
                if (!this.shelf.action || list.id !== 'hearts') {
                  Column() { this.row(list) }.width(this.columns === 2 ? '49%' : '100%').margin({ bottom: 10 })
                }
              }, (list: Collection) => JSON.stringify([list.id, list.name, list.tracks.length, this.covers(list)]))
            }.width('100%').onSizeChange((_, size) => { this.columns = Number(size.width) >= 680 ? 2 : 1 })
              .transition(pageMotion('tabs', 5))
          } else if (!this.shelf.ready && this.shelf.status === 'read') {
            SButton({ text: $r('app.string.account_retry') }).onClick(() => this.shelf.refresh())
          } else if (!this.shelf.ready) {
            SSpinner({ sizing: 24, label: $r('app.string.fetching') })
          }
        }.width('100%').alignItems(HorizontalAlign.Start).padding({ bottom: 16 })
      }.width('100%').layoutWeight(1).align(Alignment.Top)
    }.width('100%').height('100%')
  }
}
