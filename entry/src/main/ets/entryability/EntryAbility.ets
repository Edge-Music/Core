import { MusicRuntime } from '../music/MusicModel'
import { AbilityConstant, UIAbility, Want, wantConstant } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'
import { rpc } from '@kit.IPCKit'
import { Cards } from '../system/Cards'
import { packHandoff } from '../system/TransferData'

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launch: AbilityConstant.LaunchParam): void {
    const music = MusicRuntime.current()
    music.attach(this.context)
    try {
      this.callee.on('playByAction', (message: rpc.MessageSequence) => {
        try { Cards.command(message.readString(), music.transport, music.ready) } catch {}
        return null
      })
    } catch {
      music.systemLimited = true
    }
    this.onNewWant(want, launch)
  }

  onNewWant(want: Want, launch: AbilityConstant.LaunchParam): void {
    if (launch.launchReason !== AbilityConstant.LaunchReason.CONTINUATION) { return }
    const payload = want.parameters?.['musicHandoff']
    MusicRuntime.current().receive(typeof payload === 'string' ? payload : '')
  }

  onContinue(params: Record<string, Object>): AbilityConstant.OnContinueResult {
    const music = MusicRuntime.current()
    const payload = packHandoff(music.playback, music.shelf, Date.now())
    if (!payload) { return AbilityConstant.OnContinueResult.REJECT }
    params['musicHandoff'] = payload
    params[wantConstant.Params.SUPPORT_CONTINUE_PAGE_STACK_KEY] = false
    params[wantConstant.Params.SUPPORT_CONTINUE_SOURCE_EXIT_KEY] = true
    return AbilityConstant.OnContinueResult.AGREE
  }

  onForeground(): void {
    const music = MusicRuntime.current()
    music.foreground = true
    music.sleep.tick()
  }

  onBackground(): void {
    MusicRuntime.current().foreground = false
    MusicRuntime.current().checkpoint()
  }

  async onDestroy(): Promise<void> {
    try { this.callee.off('playByAction') } catch {}
    await MusicRuntime.destroy()
  }

  async onWindowStageCreate(stage: window.WindowStage): Promise<void> {
    const windows = MusicRuntime.current().windows
    windows.stage = stage
    await windows.chrome.attach(stage)
    try {
      await stage.loadContent('pages/Index')
      windows.chrome.refresh()
    } catch {
      this.onWindowStageDestroy()
    }
  }

  onWindowStageDestroy(): void {
    const windows = MusicRuntime.current().windows
    windows.chrome.detach()
    windows.stage = undefined
  }

  onWindowStageRestore(stage: window.WindowStage): void {
    this.onWindowStageCreate(stage)
  }
}
