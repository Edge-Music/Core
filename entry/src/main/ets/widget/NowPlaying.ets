const binding = new LocalStorage()

@Entry(binding)
@Component
struct NowPlaying {
  @LocalStorageProp('formId') formId: string = ''
  @LocalStorageProp('kind') kind: string = ''
  @LocalStorageProp('song') song: string = ''
  @LocalStorageProp('subtitle') subtitle: string = ''
  @LocalStorageProp('line') line: string = ''
  @LocalStorageProp('playing') playing: boolean = false

  @LocalStorageProp('art') art: string = ''
  @LocalStorageProp('token') token: string = ''
  @LocalStorageProp('liked') liked: boolean = false
  @LocalStorageProp('canLike') canLike: boolean = false
  @LocalStorageProp('heartFailed') heartFailed: boolean = false

  private open(): void {
    postCardAction(this, { action: 'router', abilityName: 'EntryAbility', params: { view: 'now' } })
  }

  private call(code: string): void {
    if (!this.formId || !this.song) { this.open(); return }
    postCardAction(this, { action: 'call', abilityName: 'EntryAbility',
      params: { method: 'playByAction', playActionType: code, formId: this.formId, token: this.token } })
  }

  @Builder
  cover(size: number) {
    Stack() {
      if (this.art) {
        Image('memory://' + this.art).width('100%').height('100%').objectFit(ImageFit.Cover)
      } else {
        Image($r('app.media.card_play')).width('40%').height('40%').fillColor($r('app.color.card_sub'))
      }
    }.width(size).height(size).borderRadius(size * 0.22).clip(true)
      .backgroundColor($r('app.color.card_pill')).onClick(() => this.open())
  }

  @Builder
  compactTransport() {
    Row() {
      Image($r('app.media.card_previous')).width(32).height(30).objectFit(ImageFit.Contain).padding(7)
        .fillColor($r('app.color.card_text')).accessibilityText($r('app.string.prev_song')).onClick(() => this.call('2'))
      Stack() {
        Image(this.playing ? $r('app.media.card_pause') : $r('app.media.card_play'))
          .width(26).height(26).padding(6).borderRadius(13)
          .backgroundColor($r('app.color.card_text')).fillColor($r('app.color.card_dark'))
      }.width(32).height(30)
        .accessibilityText(this.playing ? $r('app.string.pause_music') : $r('app.string.play_music'))
        .onClick(() => this.call(this.playing ? '0' : '1'))
      Image($r('app.media.card_next')).width(32).height(30).objectFit(ImageFit.Contain).padding(7)
        .fillColor($r('app.color.card_text')).accessibilityText($r('app.string.next_song')).onClick(() => this.call('3'))
      if (this.canLike) {
        Stack() {
          Image(this.liked ? $r('app.media.card_liked') : $r('app.media.card_like'))
            .width(18).height(18).objectFit(ImageFit.Contain)
            .fillColor(this.liked ? $r('app.color.card_active') : $r('app.color.card_text'))
        }.width(32).height(30)
          .accessibilityText(this.liked ? $r('app.string.heart_yes') : $r('app.string.heart_no'))
          .onClick(() => this.call(this.liked ? '5' : '4'))
      }
    }.width('100%').justifyContent(FlexAlign.SpaceEvenly)
  }

  @Builder
  transport() {
    Row() {
      Image($r('app.media.card_previous')).width(30).height(36).padding(6).fillColor($r('app.color.card_text'))
        .accessibilityText($r('app.string.prev_song')).onClick(() => this.call('2'))
      Image(this.playing ? $r('app.media.card_pause') : $r('app.media.card_play'))
        .width(36).height(36).padding(8).borderRadius(18)
        .backgroundColor($r('app.color.card_text')).fillColor($r('app.color.card_dark'))
        .accessibilityText(this.playing ? $r('app.string.pause_music') : $r('app.string.play_music'))
        .onClick(() => this.call(this.playing ? '0' : '1'))
      Image($r('app.media.card_next')).width(30).height(36).padding(6).fillColor($r('app.color.card_text'))
        .accessibilityText($r('app.string.next_song')).onClick(() => this.call('3'))
      if (this.canLike) {
        Stack() {
          Image(this.liked ? $r('app.media.card_liked') : $r('app.media.card_like'))
            .width(21).height(21).objectFit(ImageFit.Contain)
            .fillColor(this.liked ? $r('app.color.card_active') : $r('app.color.card_text'))
        }.width(34).height(36)
          .accessibilityText(this.liked ? $r('app.string.heart_yes') : $r('app.string.heart_no'))
          .onClick(() => this.call(this.liked ? '5' : '4'))
      }
    }.width('100%').justifyContent(FlexAlign.SpaceEvenly)
  }

  @Builder
  title() {
    Column({ space: 3 }) {
      Text(this.song || $r('app.string.product_name')).fontSize(16).fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.card_text')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(this.heartFailed ? $r('app.string.heart_error') : this.subtitle || $r('app.string.form_music'))
        .fontSize(12).fontColor(this.heartFailed ? $r('app.color.card_active') : $r('app.color.card_sub'))
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
    }.width('100%').alignItems(HorizontalAlign.Start).onClick(() => this.open())
  }

  build() {
    Stack() {
      if (this.art) {
        Image('memory://' + this.art).width('100%').height('100%').objectFit(ImageFit.Cover)
          .blur(22).scale({ x: 1.35, y: 1.35 })
      }
      Column().width('100%').height('100%').backgroundColor($r('app.color.card_shade')).onClick(() => this.open())
      if (this.kind === 'PlayControlCard1x2') {
        Column({ space: 2 }) {
          Text(this.heartFailed ? $r('app.string.heart_error') : this.line || this.song || $r('app.string.product_name'))
            .width('100%').height(15).maxLines(1).fontSize('12vp').fontWeight(FontWeight.Medium)
            .textAlign(TextAlign.Center).padding({ left: 5, right: 5 })
            .fontColor($r('app.color.card_text')).textOverflow({ overflow: TextOverflow.Ellipsis }).onClick(() => this.open())
          this.compactTransport()
        }.width('100%').height('100%').justifyContent(FlexAlign.Center)
          .padding({ left: 7, right: 7, top: 4, bottom: 4 })
      } else if (this.kind === 'PlayControlCard2x2') {
        Column({ space: 6 }) {
          Row({ space: 8 }) {
            this.cover(34)
            Column() { this.title() }.layoutWeight(1)
          }.width('100%')
          Text(this.line || this.song || $r('app.string.form_music')).fontSize(14).fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.card_text')).width('100%').layoutWeight(1)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).onClick(() => this.open())
          this.transport()
        }.width('100%').height('100%').padding(10).justifyContent(FlexAlign.SpaceBetween)
      } else if (this.kind === 'PlayControlCardLargeLyrics') {
        Column({ space: 6 }) {
          Row({ space: 10 }) {
            this.cover(32)
            Text(this.song || $r('app.string.product_name')).fontColor($r('app.color.card_sub'))
              .fontSize(13).maxLines(1).layoutWeight(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              .onClick(() => this.open())
          }.width('100%')
          Text(this.heartFailed ? $r('app.string.heart_error') : this.line || this.subtitle || $r('app.string.form_music'))
            .fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.card_text'))
            .maxLines(2).width('100%').layoutWeight(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .onClick(() => this.open())
          this.transport()
        }.padding(13).height('100%').width('100%')
      } else {
        Row({ space: 14 }) {
          this.cover(96)
          Column({ space: 6 }) {
            this.title()
            Text(this.line).width('100%').height(34).fontSize(13).fontColor($r('app.color.card_text'))
              .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).onClick(() => this.open())
            this.transport()
          }.layoutWeight(1)
        }.width('100%').padding(14)
      }
    }.width('100%').height('100%').clip(true).backgroundColor($r('app.color.card_base'))
  }
}
