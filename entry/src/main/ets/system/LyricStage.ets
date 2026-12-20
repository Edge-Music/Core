import { deviceInfo } from '@kit.BasicServicesKit'
import { window } from '@kit.ArkUI'

// Keep the original window preference across an asynchronous lock/unlock pair.
@ObservedV2
export class LyricStage {
  @Trace active: boolean = false
  @Trace limited: boolean = false
  private pending: Promise<void> = Promise.resolve()
  private owner?: window.Window
  private original?: window.Orientation

  enter(stage?: window.WindowStage): Promise<void> {
    if (this.active) { return this.pending }
    this.active = true
    this.limited = false
    this.pending = this.pending.then(async () => {
      if (!this.active || deviceInfo.deviceType === '2in1') { return }
      try {
        if (!stage) { throw new Error('window_unavailable') }
        const main = stage.getMainWindowSync()
        if (this.owner !== main) {
          this.original = main.getPreferredOrientation()
          this.owner = main
        }
        if (canIUse('SystemCapability.WindowManager.WindowManager.Core')) {
          await main.setPreferredOrientation(window.Orientation.AUTO_ROTATION_LANDSCAPE)
        } else { throw new Error('orientation_unavailable') }
      } catch { this.limited = true }
    })
    return this.pending
  }

  leave(): Promise<void> {
    this.active = false
    this.pending = this.pending.then(async () => {
      this.limited = false
      if (!this.owner || this.original === undefined) { return }
      try {
        if (canIUse('SystemCapability.WindowManager.WindowManager.Core')) {
          await this.owner.setPreferredOrientation(this.original)
        } else { throw new Error('orientation_unavailable') }
        this.owner = undefined
        this.original = undefined
      } catch { this.limited = true }
    })
    return this.pending
  }
}
