export function playerWidth(width: number, split: number): number {
  const room = Math.max(0, width - 24)
  const min = Math.min(308, room * 0.5)
  const max = Math.max(min, room - 320)
  return Math.round(Math.min(max, Math.max(min, room * split)))
}

export function dragRatio(width: number, start: number, delta: number): number {
  if (width <= 24) { return 0.42 }
  const ratio = (start - delta) / (width - 24)
  return Math.max(0.30, Math.min(0.65, playerWidth(width, ratio) / (width - 24)))
}

export function coverAction(x: number, y: number, wide: boolean, expanded: boolean): string {
  if (Math.abs(x) >= 55 && Math.abs(x) > Math.abs(y) * 1.25) { return x < 0 ? 'next' : 'previous' }
  if (wide || Math.abs(y) < 64 || Math.abs(y) <= Math.abs(x) * 1.25) { return '' }
  if (expanded && y > 0) { return 'collapse' }
  if (!expanded && y < 0) { return 'expand' }
  return ''
}
