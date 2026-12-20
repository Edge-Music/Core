import { pageMotion, detailMotion } from '../theme/PageMotion'
import { Tabletop } from '../system/Tabletop'
import { StageOptions } from '../music/StageOptions'
import { LyricOptions } from '../music/LyricOptions'
import { RhythmStage } from '../music/RhythmStage'
import { InfoPanel } from './InfoPanel'
import { BackupPanel } from '../upgrade/BackupPanel'
import { NightClock } from '../music/NightClock'
import { MusicPage } from '../music/MusicPage'
import { SoundPanel } from '../playback/SoundPanel'
import { SystemPanel } from '../system/SystemPanel'
import { MusicModel, MusicRuntime } from '../music/MusicModel'
import { AccountCard } from '../account/AccountCard'
import { LibraryCheck } from '../upgrade/LibraryCheck'
import { SettingsMenu, sectionName } from './SettingsMenu'
import { SParticleBurst, SIcon, SSlider, SAlert, SparkAnim, SparkProvider, SparkUI, SButton, SSwitch, SToggleGroup, SToggleGroupItem } from '@ospark/sparkui'
import { Appearance, AppearanceStore } from '../theme/Appearance'

@Entry
@ComponentV2
struct Index {
  @Local music: MusicModel = MusicRuntime.current()
  @Local stage: boolean = false
  @Local clock: boolean = false
  @Local settings: boolean = false
  @Local section: string = ''
  @Local tall: boolean = true
  @Local appearance: Appearance = new Appearance()
  @Local wide: boolean = false
  @Local pulse: number = 0

  @Local saveFailed: boolean = false
  @Local private posture: Tabletop = new Tabletop()

  @Computed
  get hover(): boolean {
    return this.posture.active(this.music.style.rack !== 'off', !!this.music.playback.track)
  }

  @Computed
  get playerExpanded(): boolean {
    return this.hover || (this.expanded && !this.wide && this.tall)
  }

  private togglePlayer(): void {
    if (this.hover) { this.posture.close(); return }
    this.expanded = !this.expanded
  }

  onPageShow(): void { this.posture.refresh() }

  aboutToDisappear(): void { this.posture.detach() }

  @Local expanded: boolean = false
  private cover: string = ''
  private css: string = ''

  @Computed
  get automaticLyrics(): boolean {
    return this.music.style.autoPip && this.music.playback.phase === 'playing'
  }

  @Monitor('automaticLyrics')
  syncPip(): void {
    this.music.windows.autoPip(this.getUIContext(), this.music.transport, this.automaticLyrics)
  }

  @Monitor('music.playback')
  trackChanged(): void {
    if (!this.music.playback.track) { this.expanded = false; this.stage = false; this.posture.close() }
    const url = this.music.offline.coverFor(this.music.playback.track)
    if (url === this.cover) { return }
    this.cover = url
    if (this.css) {
      this.css = ''
      this.appearance.apply('')
    }
  }

  private receivePalette(url: string, css: string): void {
    if ((url !== this.music.offline.coverFor(this.music.playback.track) &&
      url !== this.music.offline.coverFor(this.music.playback.track, 192)) || !this.appearance.matchCover || css === this.css) { return }
    this.cover = url
    this.css = css
    this.appearance.apply(css)
  }

  private store?: AppearanceStore

  aboutToAppear(): void {
    const context = this.getUIContext().getHostContext()
    if (context) {
      try {
        this.store = new AppearanceStore(context)
        this.appearance = this.store.read()
      } catch {
        this.saveFailed = true
      }
    }
    this.trackChanged()
    this.syncPip()
    this.posture.attach(this.music.windows.chrome)
    this.appearance.apply(this.css)
    this.music.windows.chrome.refresh()
    this.updateBars()
    this.motion()
  }

  @Computed
  get reduced(): boolean { return this.music.style.reduceMotion }

  @Monitor('reduced', 'appearance')
  motion(): void {
    SparkUI.themes.setMotionEnabled(!this.music.style.reduceMotion)
  }

  @Monitor('clock', 'stage', 'appearance')
  updateBars(): void {
    this.music.windows.chrome.icons(this.clock || this.stage || SparkUI.theme.isDark)
  }

  private directSection: boolean = false

  private settingsVisible(show: boolean, key: string = ''): void {
    if (!this.settings && show) { this.directSection = !!key }
    if (show && this.settings && this.wide) {
      this.section = key
      return
    }
    SparkAnim.run(this.getUIContext(), SparkUI.theme, 'tabs', 'fast', () => {
      this.section = key
      this.settings = show
    })
  }

  private closeSection(): void {
    this.settingsVisible(!this.directSection && !this.wide && !!this.section)
  }

  onBackPress(): boolean {
    if (this.music.windows.lyrics.active) { this.music.windows.lyrics.leave(); return true }
    if (this.stage) { this.stage = false; return true }
    if (this.clock) { this.clock = false; return true }
    if (this.settings) { this.closeSection(); return true }
    if (this.music.shelf.action) { return this.music.back() }
    if (this.playerExpanded && !this.music.showingLyrics && !this.music.showingQueue) {
      this.togglePlayer()
      return true
    }
    return this.music.back()
  }

  private change(value: Appearance): void {
    this.appearance = value
    if (!value.matchCover) { this.css = '' }
    value.apply(this.css)
    if (!this.store) {
      this.saveFailed = true
      return
    }
    this.store.save(value).then(() => {
      if (this.appearance === value) { this.saveFailed = false }
    }).catch(() => {
      if (this.appearance === value) { this.saveFailed = true }
    })
  }

  @Builder
  stageBackdrop() {
    Stack() {
      Column().width('100%').height('100%')
        .linearGradient({ direction: GradientDirection.Bottom,
          colors: [[SparkUI.theme.colors.primary, 0], [$r('app.color.canvas'), 0.85]] }).opacity(0.14)
      if (this.music.offline.coverFor(this.music.playback.track, 256)) {
        ForEach([this.music.offline.coverFor(this.music.playback.track, 256)], (cover: string) => {
          Image(cover).width('100%').height('100%').objectFit(ImageFit.Cover)
            .blur(this.music.style.blur).opacity(this.music.style.opacity / 100).scale({ x: 1.16, y: 1.16 })
            .transition(SparkAnim.enter(SparkUI.theme, 'player', 'slow', 1, 0))
        }, (cover: string) => cover)
      }
    }.width('100%').height('100%').clip(true)
      .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM, SafeAreaEdge.START, SafeAreaEdge.END])
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
  }

  @Builder
  preview() {
    Column({ space: 16 }) {
      Text($r('app.string.preview')).fontSize(14).fontColor($r('app.color.muted'))
      Stack() {
        Column().width(148).height(148).borderRadius(74).backgroundColor(SparkUI.theme.colors.primary)
        ForEach([126, 112, 98, 84], (diameter: number) => {
          Column().width(diameter).height(diameter).borderRadius(diameter / 2)
            .border({ color: $r('app.color.surface'), width: 1 }).opacity(0.28)
        })
        Column().width(56).height(56).borderRadius(28).backgroundColor($r('app.color.surface'))
        Column().width(12).height(12).borderRadius(6).backgroundColor(SparkUI.theme.colors.primary)
      }.accessibilityLevel('no')
      Text($r('app.string.product_name')).fontSize(20).fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.ink'))
    }.padding(24).width('100%')
    .backgroundColor($r('app.color.surface')).borderRadius(24)
  }

  @LocalBuilder
  heartIcon() {
    SIcon({ name: 'heart', sizing: 26, color: SparkUI.theme.colors.primary })
  }

  @Builder
  controls() {
    Column({ space: 16 }) {
      if (this.section !== 'lyrics') {
      Text($r('app.string.mode')).fontColor($r('app.color.ink')).fontWeight(FontWeight.Medium)
      SToggleGroup({ spacing: 8, value: [this.appearance.mode], variant: 'outline', wrap: true, deselectable: false,
        onValueChange: (values: string[]) => this.change(new Appearance(values[0], this.appearance.accent, this.appearance.matchCover, this.appearance.rhythm)) }) {
        SToggleGroupItem({ value: 'system', text: $r('app.string.system') })
        SToggleGroupItem({ value: 'light', text: $r('app.string.light') })
        SToggleGroupItem({ value: 'dark', text: $r('app.string.dark') })
      }
      Text($r('app.string.accent')).fontColor($r('app.color.ink')).fontWeight(FontWeight.Medium).margin({ top: 8 })
      SToggleGroup({ spacing: 8, value: [this.appearance.accent], variant: 'outline', wrap: true, deselectable: false,
        onValueChange: (values: string[]) => this.change(new Appearance(this.appearance.mode, values[0], this.appearance.matchCover, this.appearance.rhythm)) }) {
        SToggleGroupItem({ value: 'blue', text: $r('app.string.blue') })
        SToggleGroupItem({ value: 'violet', text: $r('app.string.violet') })
        SToggleGroupItem({ value: 'rose', text: $r('app.string.rose') })
        SToggleGroupItem({ value: 'green', text: $r('app.string.green') })
        SToggleGroupItem({ value: 'orange', text: $r('app.string.accent_orange') })
        SToggleGroupItem({ value: 'red', text: $r('app.string.accent_red') })
        SToggleGroupItem({ value: 'yellow', text: $r('app.string.accent_yellow') })
        SToggleGroupItem({ value: 'none', text: $r('app.string.accent_none') })
      }
      Divider().color(SparkUI.theme.colors.border).margin({ top: 4 })
      Text($r('app.string.settings_record')).fontSize(18).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
      SSwitch({ card: true, checked: this.appearance.matchCover, label: $r('app.string.match_cover'),
        description: $r('app.string.match_detail'), onCheckedChange: (on: boolean) =>
          this.change(new Appearance(this.appearance.mode, this.appearance.accent, on, this.appearance.rhythm)) })
      SSwitch({ card: true, checked: this.appearance.rhythm, label: $r('app.string.rhythm'),
        description: $r('app.string.rhythm_detail'), onCheckedChange: (on: boolean) =>
          this.change(new Appearance(this.appearance.mode, this.appearance.accent, this.appearance.matchCover, on)) })
      SSwitch({ checked: this.music.style.particles, card: true, label: $r('app.string.burst_enabled'),
        description: $r('app.string.burst_help'), onCheckedChange: (value: boolean) => {
          this.music.style.particles = value
          this.music.style.save()
        } })
      if (this.music.style.particles) {
        Row({ space: 10 }) {
          Column({ space: 10 }) {
            Text($r('app.string.burst_count', this.music.style.particleCount)).fontColor($r('app.color.ink'))
            SSlider({ min: 16, max: 96, step: 8, value: this.music.style.particleCount,
              onValueChange: (count: number) => { this.music.style.particleCount = count },
              onValueCommit: () => { this.music.style.save(); this.pulse++ } })
            SButton({ text: $r('app.string.burst_demo'), sizing: 'sm', variant: 'secondary' })
              .onClick(() => { this.pulse++ })
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          SParticleBurst({ trigger: this.pulse, count: this.music.style.particleCount, duration: 760,
            spin: 0, color: SparkUI.theme.colors.primary, content: this.heartIcon }).width(112).height(112)
        }.width('100%')
      }
      SSwitch({ checked: this.music.style.record, label: $r('app.string.disc_style'),
        onCheckedChange: (on: boolean) => { this.music.style.record = on; this.music.style.save() } })
      SSwitch({ checked: this.music.style.neighbors, label: $r('app.string.art_neighbors'),
        onCheckedChange: (v: boolean) => { this.music.style.neighbors = v; this.music.style.save() } })
      SSwitch({ checked: this.music.style.playerLeft, label: $r('app.string.player_left'),
        onCheckedChange: (v: boolean) => { this.music.style.playerLeft = v; this.music.style.save() } })
      Text($r('app.string.rack_title')).fontColor($r('app.color.ink'))
      SToggleGroup({ value: [this.music.style.rack], deselectable: false, wrap: true, spacing: 8, variant: 'outline',
        onValueChange: (v: string[]) => { this.music.style.rack = v[0]; this.music.style.save() } }) {
        SToggleGroupItem({ value: 'disc', text: $r('app.string.rack_disc') })
        SToggleGroupItem({ value: 'cover', text: $r('app.string.rack_cover') })
        SToggleGroupItem({ value: 'grid', text: $r('app.string.rack_grid') })
        SToggleGroupItem({ value: 'off', text: $r('app.string.rack_off') })
      }
      Text($r('app.string.rack_hint')).fontSize(13).fontColor($r('app.color.muted'))
      Text($r('app.string.art_round')).fontColor($r('app.color.ink'))
      SSlider({ value: this.music.style.roundness, min: 0, max: 64, step: 1,
        onValueChange: (v: number) => { this.music.style.roundness = v }, onValueCommit: () => this.music.style.save() })
      Text($r('app.string.art_blur')).fontColor($r('app.color.ink'))
      SSlider({ value: this.music.style.blur, min: 0, max: 120, step: 1,
        onValueChange: (v: number) => { this.music.style.blur = v }, onValueCommit: () => this.music.style.save() })
      Text($r('app.string.art_alpha')).fontColor($r('app.color.ink'))
      SSlider({ value: this.music.style.opacity, min: 0, max: 50, step: 1,
        onValueChange: (v: number) => { this.music.style.opacity = v }, onValueCommit: () => this.music.style.save() })
      SSwitch({ checked: this.music.style.haptic, label: $r('app.string.stage_vibrate'),
        onCheckedChange: (v: boolean) => { this.music.style.haptic = v; this.music.style.save() } })
      SSwitch({ checked: this.music.style.reduceMotion, label: $r('app.string.stage_motion'),
        onCheckedChange: (v: boolean) => { this.music.style.reduceMotion = v; this.music.style.save() } })
      } else {
        LyricOptions({ music: this.music })
      }
      SButton({ text: $r('app.string.reset'), block: true, variant: 'secondary' })
        .onClick(() => {
          if (this.section === 'lyrics') { this.music.style.resetLyrics() }
          else {
            this.music.style.resetArtwork()
            this.change(new Appearance())
          }
        })
      if (this.saveFailed || this.music.style.failed) {
        SAlert({ compact: true, variant: 'warning', description: $r('app.string.save_failed') })
      }
    }.alignItems(HorizontalAlign.Start).padding(20).width('100%')
    .backgroundColor($r('app.color.surface')).borderRadius(24)
  }

  @Builder
  detail(key: string) {
    Scroll() {
      Column({ space: 16 }) {
        if (key === 'services') {
          Column() { AccountCard({ local: true, included: !this.music.personal.hidden.includes('netease'),
            include: (on: boolean) => this.music.include('netease', on), onAccountChange: () => this.music.changed('netease') }) }.width('100%')
          Column() { AccountCard({ local: false, alias: this.music.personal.aliases['omsp'] ?? '',
            saving: this.music.personal.saving, rename: (name: string) => this.music.personal.rename('omsp', name),
            included: !this.music.personal.hidden.includes('omsp'),
            include: (on: boolean) => this.music.include('omsp', on), onAccountChange: () => this.music.changed('omsp') }) }.width('100%')
        ForEach(this.music.personal.slots, (slot: string) => {
          AccountCard({ slot, alias: this.music.personal.aliases[slot] ?? '', saving: this.music.personal.saving,
            last: this.music.personal.slots.indexOf(slot) === this.music.personal.slots.length - 1,
            rename: (name: string) => this.music.personal.rename(slot, name),
            move: (delta: number) => this.music.moveSource(slot, delta), included: !this.music.personal.hidden.includes(slot),
            include: (on: boolean) => this.music.include(slot, on), number: this.music.personal.slots.indexOf(slot) + 2,
            removeSlot: () => this.music.configureSlot(slot),
            onAccountChange: () => this.music.changed('omsp', slot) })
        }, (slot: string) => slot)
        if (this.music.personal.failed) {
          SAlert({ variant: 'warning', compact: true, description: $r('app.string.pref_failed') })
        }
        SButton({ icon: 'plus', text: $r('app.string.add_source'), variant: 'outline',
          loading: this.music.personal.saving }).onClick(() => this.music.configureSlot())
        } else if (key === 'play') {
        SSwitch({ checked: this.music.personal.autoFill, card: true, label: $r('app.string.radio_auto'),
          description: $r('app.string.radio_detail'), onCheckedChange: (on: boolean) => this.music.setAutoFill(on) })
        SSwitch({ checked: this.music.style.fadeAudio, card: true, label: $r('app.string.fade_audio'),
          onCheckedChange: (on: boolean) => { this.music.style.fadeAudio = on; this.music.style.save() } })
        SSwitch({ checked: this.music.style.mixAudio, card: true, label: $r('app.string.mix_audio'),
          description: $r('app.string.mix_hint'),
          onCheckedChange: (on: boolean) => { this.music.style.mixAudio = on; this.music.style.save() } })
        SSwitch({ checked: this.music.resumeOnFocus, card: true, label: $r('app.string.resume_focus'),
          description: $r('app.string.resume_focus_detail'),
          onCheckedChange: (enabled: boolean) => { this.music.setResumeOnFocus(enabled) } })
        if (this.music.optionFailed) {
          SAlert({ compact: true, variant: 'warning', description: $r('app.string.save_failed') })
        }
        } else if (key === 'sound') {
          SoundPanel({ sound: this.music.sound })
        } else if (key === 'theme' || key === 'lyrics') {
          if (key === 'theme') { this.preview() }
          this.controls()
        } else if (key === 'visual' || key === 'night') {
          Column() { StageOptions({ style: this.music.style, clock: key === 'night' }) }
            .width('100%').padding(20).borderRadius(22).backgroundColor($r('app.color.surface'))
        } else if (key === 'backup') {
        BackupPanel({ music: this.music })
        LibraryCheck({ music: this.music, restoreMode: async (mode: string) => {
          if (!this.store) { throw new Error() }
          const value = await this.store.importMode(mode)
          if (value) {
            this.appearance = value
            value.apply(this.css)
          }
        } })
        } else if (['sleep', 'windows', 'sync'].includes(key)) {
          SystemPanel({ music: this.music, section: key })
        } else {
          InfoPanel({ music: this.music, tab: key })
        }
      }.width('100%').padding({ bottom: 28 })
    }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)

  }

  @Builder
  preferences() {
    Column({ space: 16 }) {
      Row({ space: 10 }) {
        SButton({ icon: 'chevron-left', sizing: 'icon', variant: 'secondary' })
          .accessibilityText($r('app.string.return_results')).onClick(() => this.closeSection())
        Text(sectionName(this.wide ? '' : this.section)).fontSize(24).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink')).layoutWeight(1)
      }.width('100%')
      Row({ space: 24 }) {
          Scroll() {
            Column() {
              SettingsMenu({ active: this.wide ? this.section || 'services' : '',
                select: (key: string) => this.settingsVisible(true, key) })
            }.width('100%').padding({ bottom: 28 })
          }.width(this.wide ? '38%' : '100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
            .visibility(this.wide || !this.section ? Visibility.Visible : Visibility.None)
        if (this.wide || this.section) {
          Column({ space: 14 }) {
            if (this.wide) {
              Text(sectionName(this.section || 'services')).fontSize(19).fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.ink')).width('100%')
            }
            Stack() {
              ForEach([this.section || 'services'], (key: string) => {
                Column() { this.detail(key) }.width('100%').height('100%')
                  .transition(detailMotion(this.wide))
              }, (key: string) => key)
            }.layoutWeight(1).width('100%')
          }.layoutWeight(1).height('100%')
        }
      }.layoutWeight(1).width('100%')
    }.width('100%').height('100%').constraintSize({ maxWidth: 1100 })
      .padding({ left: 20, right: 20, top: 12 }).backgroundColor($r('app.color.canvas'))
      .transition(pageMotion('tabs', 12, 0.995))
  }

  build() {
    Stack() {
      Column().width('100%').height('100%').backgroundColor(this.clock || this.stage ? $r('app.color.clock_bg') : $r('app.color.canvas'))
        .animation(SparkAnim.attr(SparkUI.theme, 'player', 'normal'))
        .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM, SafeAreaEdge.START, SafeAreaEdge.END])
        .hitTestBehavior(HitTestMode.None)
      // The artwork belongs to the full window. Only the foreground stack below receives insets.
      if (this.stage && this.music.offline.coverFor(this.music.playback.track, 320)) {
        Image(this.music.offline.coverFor(this.music.playback.track, 320)).objectFit(ImageFit.Cover)
          .width('100%').height('100%').blur(72).opacity(0.28).scale({ x: 1.2, y: 1.2 })
          .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT],
            [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM, SafeAreaEdge.START, SafeAreaEdge.END])
          .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
          .transition(pageMotion('rhythm'))
      } else if (this.playerExpanded && !this.stage && !this.clock && !this.settings && !this.music.shelf.action) {
        this.stageBackdrop()
      }
      SparkProvider({ paintBackground: false, immersive: true }) {
        Stack({ alignContent: Alignment.Top }) {

          Stack({ alignContent: Alignment.Top }) {
          MusicPage({ model: this.music, wide: !this.hover && (this.wide || !this.tall),
            browse: () => { this.expanded = false; this.posture.close() },
            expanded: this.playerExpanded, hovering: this.hover,
            creaseStart: this.posture.start, creaseEnd: this.posture.end,
            toggleRack: () => {
              if (this.hover) { this.posture.close() } else { this.posture.open() }
            },
            rhythmStage: () => { this.stage = true }, night: () => { this.clock = true },
            expand: () => SparkAnim.run(this.getUIContext(), SparkUI.theme, 'player', 'normal',
              () => this.togglePlayer()), sample: !this.stage && !this.clock && !this.settings && this.appearance.matchCover,
            picked: (url: string, css: string) => this.receivePalette(url, css),
            rhythm: !this.stage && !this.clock && !this.settings && this.appearance.rhythm && !this.music.style.still,
            openSettings: (key: string) => this.settingsVisible(true, key),
            services: () => this.settingsVisible(true, 'services'), settings: () => this.settingsVisible(true) })
            .visibility(this.settings || this.clock || this.stage ? Visibility.None : Visibility.Visible)
          if (this.stage) {
            RhythmStage({ model: this.music, close: () => { this.stage = false } })
              .transition(pageMotion('rhythm', 0, 0.98))
          } else if (this.clock) {
            NightClock({ model: this.music, close: () => { this.clock = false } })
              .transition(pageMotion('clock', 0, 0.99))
          } else if (this.settings) {
            this.preferences()
          }
          }.width('100%').height('100%')
          .onSizeChange((_, size) => {
          this.posture.refresh()
          this.wide = Number(size.width) >= 720
          this.tall = Number(size.height) >= 520 || Number(size.width) < 600
          })
        }.width('100%').height('100%')
          .padding({ top: this.music.windows.chrome.top, bottom: this.music.windows.chrome.bottom,
            left: this.music.windows.chrome.left, right: this.music.windows.chrome.right })
      }
    }.width('100%').height('100%')
  }
}
