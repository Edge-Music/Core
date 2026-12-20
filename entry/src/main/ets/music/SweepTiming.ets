import { LineCue } from './Lyrics'

export function wordEnd(line: LineCue, index: number): number {
  const word = line.words[index]
  const next = line.words[index + 1]
  let end = word.end > word.start ? word.end : next && next.start > word.start ? next.start : word.start + 360
  if (line.end > word.start) { end = Math.min(end, line.end) }
  return end
}

// The renderer supplies samples about 250 ms apart. Never extrapolate through a stalled stream.
export function projectedPosition(position: number, elapsed: number, playing: boolean): number {
  return position + (playing ? Math.min(300, Math.max(0, elapsed)) : 0)
}

export interface SweepBox {
  x: number
  y: number
  width: number
  height: number
  rtl: boolean
  start: number
  end: number
}

export function distribute(boxes: SweepBox[], start: number, end: number): void {
  let total = 0
  for (const box of boxes) { total += box.width }
  if (!total) { return }
  let done = 0
  for (const box of boxes) {
    box.start = start + (end - start) * done / total
    done += box.width
    box.end = start + (end - start) * done / total
  }
}

export function sweepFraction(box: SweepBox, position: number): number {
  if (position <= box.start) { return 0 }
  if (position >= box.end) { return 1 }
  return (position - box.start) / (box.end - box.start)
}
