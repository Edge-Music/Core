import { abilityAccessCtrl, common } from '@kit.AbilityKit'
import { BuilderNode, display, FrameNode, NodeController, PiPWindow, typeNode, window } from '@kit.ArkUI'
import { SparkColor, SparkUI } from '@ospark/sparkui'
import { WindowUtils } from './WindowUtils'
import { LyricStage } from './LyricStage'
import { Transport } from '../playback/Transport'

class Caption {
  line: string = ''
  detail: string = ''
}

@Builder
function renderCaption(caption: Caption) {
  Column({ space: 7 }) {
    Text(caption.line).fontColor($r('app.color.float_light')).fontWeight(FontWeight.Bold).fontSize(21)
      .minFontSize(15).maxFontSize(21).maxLines(2).textAlign(TextAlign.Center).textOverflow({ overflow: TextOverflow.Ellipsis })
    Text(caption.detail).fontColor($r('app.color.float_hint')).fontSize(13).maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
  }.width('100%').height('100%').backgroundColor($r('app.color.float_bg'))
  .justifyContent(FlexAlign.Center).padding({ left: 16, right: 16, top: 8, bottom: 8 })
}

class CaptionNode extends NodeController {
  private node?: BuilderNode<[Caption]>
  private caption = new Caption()

  makeNode(context: UIContext): FrameNode | null {
    this.node = new BuilderNode<[Caption]>(context)
    this.node.build(wrapBuilder<[Caption]>(renderCaption), this.caption)
    return this.node.getFrameNode()
  }

  set(line: string, detail: string): void {
    this.caption = { line, detail }
    this.node?.update(this.caption)
  }

  release(): void {
    this.node?.dispose()
    this.node = undefined
  }
}

@ObservedV2
export class LyricWindows {
  readonly chrome = new WindowUtils()
  readonly lyrics = new LyricStage()
  @Trace floating: boolean = false
  @Trace inApp: boolean = false
  stage?: window.WindowStage
  @Trace pip: boolean = false
  @Trace busy: boolean = false
  @Trace error: string = ''
  @Trace line: string = ''
  @Trace detail: string = ''
  private playing = false
  private panel?: window.Window
  private controller?: PiPWindow.PiPController
  private surface?: typeNode.XComponent
  private caption = new CaptionNode()
  private disposed = false

  refresh(line: string, detail: string, playing: boolean): void {
    if (this.line === line && this.detail === detail && this.playing === playing) { return }
    this.line = line
    this.detail = detail
    this.playing = playing
    this.redraw()
  }

  private redraw(): void {
    if (!this.pip) { return }
    try {
      this.caption.set(this.line, this.detail)
      this.controller?.updatePiPControlStatus(PiPWindow.PiPControlType.VIDEO_PLAY_PAUSE,
        this.playing ? PiPWindow.PiPControlStatus.PLAY : PiPWindow.PiPControlStatus.PAUSE)
    } catch { this.error = 'pip' }
  }

  private automatic = false

  autoPip(ui: UIContext, player: Transport, enabled: boolean): void {
    if (this.disposed || this.automatic === enabled) { return }
    this.automatic = enabled
    if (this.controller) {
      try { this.controller.setAutoStartEnabled(enabled) } catch { this.error = 'pip' }
    } else if (enabled) { this.togglePip(ui, player, true) }
  }

  async togglePip(ui: UIContext, player: Transport, prepareOnly: boolean = false): Promise<void> {
    if (this.busy || this.disposed) { return }
    this.busy = true
    this.error = ''
    try {
      if (this.pip && !prepareOnly) { await this.controller?.stopPiP(); return }
      const context = ui.getHostContext()
      if (!context || !PiPWindow.isPiPEnabled()) { throw new Error() }
      if (!this.controller) {
        const component = new XComponentController()
        this.surface = typeNode.createNode(ui, 'XComponent', { type: XComponentType.SURFACE, controller: component })
        if (!this.surface) { throw new Error() }
        const controller = await PiPWindow.create({ context, componentController: component,
          templateType: PiPWindow.PiPTemplateType.VIDEO_PLAY, customUIController: this.caption,
          contentWidth: 840, contentHeight: 360, controlGroups: [PiPWindow.VideoPlayControlGroup.VIDEO_PREVIOUS_NEXT]
        }, this.surface)
        this.controller = controller
        if (this.disposed) { await this.close(); return }
        controller.on('stateChange', (state: PiPWindow.PiPState) => {
          if (state === PiPWindow.PiPState.STARTED) { this.pip = true; this.redraw() }
          if (state === PiPWindow.PiPState.STOPPED || state === PiPWindow.PiPState.ERROR) { this.pip = false }
          if (state === PiPWindow.PiPState.ERROR) { this.error = 'pip' }
        })
        controller.on('controlEvent', (event: PiPWindow.ControlEventParam) => {
          if (this.disposed) { return }
          if (event.controlType === PiPWindow.PiPControlType.VIDEO_NEXT) { player.step(1) }
          if (event.controlType === PiPWindow.PiPControlType.VIDEO_PREVIOUS) { player.step(-1) }
          if (event.controlType === PiPWindow.PiPControlType.VIDEO_PLAY_PAUSE) {
            if (event.status === PiPWindow.PiPControlStatus.PLAY) { player.play() }
            if (event.status === PiPWindow.PiPControlStatus.PAUSE) { player.pause() }
          }
        })
      }
      this.caption.set(this.line, this.detail)
      try { this.controller.setAutoStartEnabled(this.automatic) } catch { if (prepareOnly) { this.error = 'pip' } }
      if (!prepareOnly) { await this.controller.startPiP() }
    } catch { this.error = 'pip' } finally { this.busy = false }
  }

  async toggleFloat(context: common.UIAbilityContext): Promise<void> {
    if (this.busy || this.disposed) { return }
    this.busy = true
    this.error = ''
    try {
      if (this.panel) { await this.hide(); return }
      const screen = display.getDefaultDisplaySync()
      const width = Math.min(Math.round(screen.densityPixels * 360), Math.floor(screen.width * 0.94))
      const height = Math.round(screen.densityPixels * 104)
      let panel: window.Window
      try {
        const manager = abilityAccessCtrl.createAtManager()
        if (manager.checkAccessTokenSync(context.applicationInfo.accessTokenId, 'ohos.permission.SYSTEM_FLOAT_WINDOW') !== 0) {
          throw new Error()
        }
        panel = await window.createWindow({ name: 'MusicEnjoyLyrics', windowType: window.WindowType.TYPE_FLOAT,
          ctx: context })
      } catch {
        if (!this.stage) { throw new Error() }
        panel = await this.stage.createSubWindow('MusicEnjoyInAppLyrics')
        this.inApp = true
      }
      this.panel = panel
      await panel.resize(width, height)
      await panel.moveWindowTo(Math.round((screen.width - width) / 2), Math.round(screen.height * 0.2))
      await panel.setUIContent('pages/Floating')
      try { panel.setWindowBackgroundColor(SparkColor.alpha(SparkUI.theme.colors.background, 0)) } catch {}
      if (this.disposed) { await this.hide(); return }
      await panel.showWindow()
      this.floating = true
    } catch {
      this.error = 'float'
      await this.hide()
    } finally { this.busy = false }
  }

  move(): void {
    const panel = this.panel
    if (!panel) { return }
    try {
      panel.startMoving().catch(() => { this.error = 'float' })
    } catch { this.error = 'float' }
  }

  async hide(): Promise<void> {
    try { await this.panel?.destroyWindow() } catch { this.error = 'float' }
    this.panel = undefined
    this.floating = false
    this.inApp = false
  }

  async close(): Promise<void> {
    this.disposed = true
    this.chrome.detach()
    await this.lyrics.leave()
    this.stage = undefined
    await this.hide()
    try { if (this.pip) { await this.controller?.stopPiP() } } catch {}
    try {
      this.controller?.off('controlEvent')
      this.controller?.off('stateChange')
      this.caption.release()
      this.surface?.dispose()
    } catch {}
    this.controller = undefined
    this.surface = undefined
    this.pip = false
  }
}
