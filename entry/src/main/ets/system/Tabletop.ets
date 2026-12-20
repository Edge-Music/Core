import { display } from '@kit.ArkUI'
import { WindowUtils } from './WindowUtils'

export interface RackSplit {
  upper: number
  gap: number
}

// All geometry is in vp relative to the content area, after WindowUtils insets.
export function rackSplit(height: number, start: number, end: number): RackSplit {
  if (start >= 112 && end >= start && height - end >= 152) {
    return { upper: start, gap: end - start }
  }
  const gap = height > 400 ? 16 : 6
  return { upper: Math.max(0, Math.min((height - gap) / 2, height - gap - 152)), gap }
}

@ObservedV2
export class Tabletop {
  @Trace half: boolean = false
  @Trace manual: boolean = false
  @Trace dismissed: boolean = false
  @Trace start: number = 0
  @Trace end: number = 0
  private chrome?: WindowUtils
  private subscribed: boolean = false
  private settle: number = -1

  active(enabled: boolean, hasTrack: boolean): boolean {
    return hasTrack && (this.manual || (enabled && this.half && !this.dismissed))
  }

  open(): void {
    this.manual = true
    this.dismissed = false
    this.measure()
  }

  close(): void {
    this.manual = false
    this.dismissed = this.half
  }

  private changed = (status: display.FoldStatus): void => {
    if (!this.chrome) { return }
    if (status !== display.FoldStatus.FOLD_STATUS_UNKNOWN) {
      const half = status === display.FoldStatus.FOLD_STATUS_HALF_FOLDED
      if (this.half !== half) {
        this.half = half
        this.dismissed = false
        this.manual = false
      }
    }
    this.measure()
    // Window rotation and the new crease can arrive after the posture event.
    clearTimeout(this.settle)
    this.settle = setTimeout(() => this.measure(), 320)
  }

  attach(chrome: WindowUtils): void {
    this.detach()
    this.chrome = chrome
    try {
      if (!display.isFoldable()) { return }
      display.on('foldStatusChange', this.changed)
      this.subscribed = true
    } catch { /* Foreground and size changes also sample the posture. */ }
    this.refresh()
  }

  refresh(): void {
    if (!this.chrome) { return }
    try { this.changed(display.getFoldStatus()) } catch { this.measure() }
  }

  private measure(): void {
    let start = 0
    let end = 0
    const chrome = this.chrome
    if (chrome && this.half) {
      try {
        const bounds = chrome.bounds()
        const region = display.getCurrentFoldCreaseRegion()
        if (bounds && bounds.displayId === region.displayId) {
          const rect = bounds.windowRect
          const screen = display.getDefaultDisplaySync()
          for (const crease of region.creaseRects) {
            let y = crease.top
            let depth = crease.height
            if (crease.height > crease.width) {
              if (screen.rotation !== 1 && screen.rotation !== 3) { continue }
              y = screen.rotation === 1 ? crease.left : screen.height - crease.left - crease.width
              depth = crease.width
            } else if (screen.rotation === 2) {
              y = screen.height - crease.top - crease.height
            }
            if (y <= rect.top || y + depth >= rect.top + rect.height) { continue }
            start = chrome.pixelsToVp(y - rect.top) - chrome.top
            end = chrome.pixelsToVp(y + depth - rect.top) - chrome.top
            break
          }
        }
      } catch { /* The inner display may still be switching. */ }
    }
    this.start = start
    this.end = end
  }

  detach(): void {
    clearTimeout(this.settle)
    this.chrome = undefined
    if (this.subscribed) {
      try { display.off('foldStatusChange', this.changed) } catch {}
      this.subscribed = false
    }
  }
}
