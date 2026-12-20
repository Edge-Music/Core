import { PcmStreamDecoder } from '@ospark/free-pcm'

// Two low-pass filters per channel isolate bass, midrange and treble before RMS aggregation.
export class Dynamics {
  readonly bands: number[] = [0, 0, 0]
  private peaks: number[] = [0, 0, 0]
  private low = new Float64Array(8)
  private upper = new Float64Array(8)
  private owners = new Set<number>()
  enabled: boolean = false

  subscribe(id: number, active: boolean): void {
    if (active) { this.owners.add(id) } else { this.owners.delete(id) }
    this.enabled = this.owners.size > 0
    if (!this.enabled) { this.reset() }
  }
  private peak: number = 0
  private envelope: number = 0
  private baseline: number = 0

  reset(): void {
    this.peak = 0
    this.envelope = 0
    this.baseline = 0
    this.low.fill(0)
    this.upper.fill(0)
    this.peaks.fill(0)
    this.bands.fill(0)
  }

  capture(buffer: ArrayBuffer, bytes: number, format: number, channels: number, rate: number = 48000): void {
    if (!this.enabled || bytes <= 0 || (format !== 1 && format !== 3) || channels < 1 || channels > 8) { return }
    const width = format === 1 ? 2 : 4
    const frames = Math.floor(Math.min(bytes, buffer.byteLength) / (channels * width))
    if (!frames) { return }
    const data = new DataView(buffer)
    const hz = rate >= 8000 && rate <= 384000 ? rate : 48000
    const a = 1 - Math.exp(-2 * Math.PI * 220 / hz)
    const b = 1 - Math.exp(-2 * Math.PI * 3000 / hz)
    let bass = 0
    let mids = 0
    let highs = 0
    let power = 0
    let count = 0
    for (let i = 0; i < frames; i++) {
      for (let c = 0; c < channels; c++) {
        const offset = (i * channels + c) * width
        const value = width === 2 ? data.getInt16(offset, true) / 32768 : data.getInt32(offset, true) / 2147483648
        this.low[c] += (value - this.low[c]) * a
        this.upper[c] += (value - this.upper[c]) * b
        const mid = this.upper[c] - this.low[c]
        const high = value - this.upper[c]
        bass += this.low[c] * this.low[c]
        mids += mid * mid
        highs += high * high
        power += value * value
        count++
      }
    }
    this.peaks[0] = Math.max(this.peaks[0], Math.sqrt(bass / count))
    this.peaks[1] = Math.max(this.peaks[1], Math.sqrt(mids / count))
    this.peaks[2] = Math.max(this.peaks[2], Math.sqrt(highs / count))
    this.peak = Math.max(this.peak, Math.sqrt(power / count))
  }

  // Called every 50 ms by a visible lyric panel. Sustained loud sections settle back down.
  tick(): number {
    for (let i = 0; i < 3; i++) {
      const level = Math.min(1, Math.max(this.bands[i] * 0.68, Math.sqrt(this.peaks[i] * 2)))
      this.bands[i] = level < 0.01 ? 0 : level
      this.peaks[i] = 0
    }
    const level = this.peak
    this.peak = 0
    const pulse = Math.max(0, level - this.baseline - 0.008) / (0.16 + this.baseline)
    this.baseline += (level - this.baseline) * 0.12
    this.envelope = Math.min(1, Math.max(this.envelope * 0.72, pulse))
    return this.envelope < 0.01 ? 0 : this.envelope
  }
}

export function monitorAudio(source: PcmStreamDecoder, meter: Dynamics, format: number, channels: number, rate: number = 48000): PcmStreamDecoder {
  const measure = (buffer: ArrayBuffer, bytes: number): number => {
    if (meter.enabled) {
      try { meter.capture(buffer, bytes, format, channels, rate) } catch {}
    }
    return bytes
  }
  const decoder: PcmStreamDecoder = {
    ready: source.ready,
    done: source.done,
    fill: (buffer: ArrayBuffer) => measure(buffer, source.fill(buffer)),
    close: () => source.close(),
    getPosition: () => source.getPosition(),
    seekTo: (ms: number) => source.seekTo(ms),
    setEqEnabled: (on: boolean) => source.setEqEnabled(on),
    setEqGains: (gains: number[]) => source.setEqGains(gains)
  }
  if (source.fillForWriteData) {
    decoder.fillForWriteData = (buffer: ArrayBuffer) => measure(buffer, source.fillForWriteData!(buffer))
  }
  if (source.seekToAsync) { decoder.seekToAsync = (ms: number) => source.seekToAsync!(ms) }
  if (source.isAlive) { decoder.isAlive = () => source.isAlive!() }
  if (source.pauseDecoder) { decoder.pauseDecoder = () => source.pauseDecoder!() }
  if (source.resumeDecoder) { decoder.resumeDecoder = () => source.resumeDecoder!() }
  if (source.setEqGainsLR) { decoder.setEqGainsLR = (l: number[], r: number[]) => source.setEqGainsLR!(l, r) }
  if (source.setChannelVolumes) { decoder.setChannelVolumes = (l: number, r: number) => source.setChannelVolumes!(l, r) }
  if (source.setDrcEnabled) { decoder.setDrcEnabled = (on: boolean) => source.setDrcEnabled!(on) }
  if (source.setDrcParams) {
    decoder.setDrcParams = (t: number, r: number, a: number, d: number, g: number) => source.setDrcParams!(t, r, a, d, g)
  }
  return decoder
}
