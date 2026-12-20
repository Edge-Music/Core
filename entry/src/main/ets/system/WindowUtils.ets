import { SparkColor, SparkUI } from '@ospark/sparkui'
import { deviceInfo } from '@kit.BasicServicesKit'
import { window } from '@kit.ArkUI'

@ObservedV2
export class WindowUtils {
  @Trace top: number = 0
  @Trace bottom: number = 0
  @Trace left: number = 0
  @Trace right: number = 0
  private main?: window.Window
  private readonly types: window.AvoidAreaType[] = [window.AvoidAreaType.TYPE_SYSTEM,
    window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR, window.AvoidAreaType.TYPE_CUTOUT]
  private areaChanged = (event: window.AvoidAreaOptions): void => {
    if (this.types.includes(event.type)) { this.refresh(event) }
  }
  private resized = (): void => { this.refresh() }

  // Areas overlap, e.g. the camera hole is often inside the status bar.
  refresh(event?: window.AvoidAreaOptions): void {
    const main = this.main
    if (!main) { return }
    let top = 0
    let bottom = 0
    let left = 0
    let right = 0
    for (const type of this.types) {
      try {
        const area = event?.type === type ? event.area : main.getWindowAvoidArea(type)
        top = Math.max(top, area.topRect.height)
        bottom = Math.max(bottom, area.bottomRect.height)
        left = Math.max(left, area.leftRect.width)
        right = Math.max(right, area.rightRect.width)
      } catch {
        // Some window modes expose only a subset of avoid areas.
      }
    }
    try {
      const ui = main.getUIContext()
      this.top = ui.px2vp(top)
      this.bottom = ui.px2vp(bottom)
      this.left = ui.px2vp(left)
      this.right = ui.px2vp(right)
    } catch {
      // The stage refreshes again once ArkUI has loaded the page.
    }
  }
  bounds(): window.WindowProperties | undefined {
    try { return this.main?.getWindowProperties() } catch { return undefined }
  }

  pixelsToVp(value: number): number {
    try { return this.main?.getUIContext().px2vp(value) ?? 0 } catch { return 0 }
  }

  private dark: boolean = false
  private writes: Promise<void> = Promise.resolve()

  async attach(stage: window.WindowStage): Promise<void> {
    this.detach()
    try {
      this.main = stage.getMainWindowSync()
      await this.main.setWindowLayoutFullScreen(true)
      this.main.on('avoidAreaChange', this.areaChanged)
      this.main.on('windowSizeChange', this.resized)
      this.refresh()
      await this.icons(this.dark)
    } catch {
      // A desktop or floating window can refuse full-screen layout. Still load its page.
    }
  }

  icons(light: boolean): Promise<void> {
    this.dark = light
    const main = this.main
    this.writes = this.writes.then(async () => {
      if (!main || this.main !== main || deviceInfo.deviceType === '2in1') { return }
      try {
        await main.setWindowSystemBarProperties({
          statusBarColor: SparkColor.alpha(SparkUI.theme.colors.background, 0), navigationBarColor: SparkColor.alpha(SparkUI.theme.colors.background, 0),
          isStatusBarLightIcon: this.dark, isNavigationBarLightIcon: this.dark
        })
      } catch {
        // System-owned window decorations cannot be changed in all window modes.
      }
    })
    return this.writes
  }

  detach(): void {
    const main = this.main
    this.main = undefined
    if (!main) { return }
    try { main.off('avoidAreaChange', this.areaChanged) } catch {}
    try { main.off('windowSizeChange', this.resized) } catch {}
  }
}
