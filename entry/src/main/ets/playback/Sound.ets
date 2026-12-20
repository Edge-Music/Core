import { PcmStreamDecoder } from '@ospark/free-pcm'
import { preferences } from '@kit.ArkData'
import { common } from '@kit.AbilityKit'

export const bands: number[] = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

// Presets can be edited without mutating the reference curves.
const curves: number[][] = [
  [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  [2, 2, 0, -1, -1, 0, 2, 2, 1, 2],
  [4, 3, 2, 0, -2, -1, 1, 3, 3, 2],
  [2, 1, 0, 1, 2, 1, 0, 1, 3, 2],
  [2, 1, 1, 0, -1, 0, 1, 1, 2, 2],
  [4, 5, 3, 0, -1, 1, 2, 1, 3, 4],
  [1, 0, 1, 2, 2, 1, 2, 2, 1, 2],
  [4, 3, 1, -1, -2, 0, 1, 2, 3, 3],
  [-3, -2, -1, 0, 1, 3, 3, 2, 0, -1],
  [5, 3, 1, -1, -2, 0, 1, 3, 4, 3]
]

const compression: number[][] = [
  [-14, 2, 12, 160, 0], [-22, 3, 6, 100, 2], [-18, 2.5, 18, 240, 1],
  [-30, 6, 5, 420, 4], [-10, 1.5, 25, 350, 0], [-16, 3, 30, 70, 2],
  [-20, 4, 10, 180, 3], [-1, 20, 0.5, 60, 0]
]

function bounded(value: number, low: number, high: number, fallback: number): number {
  return Number.isFinite(value) ? Math.min(high, Math.max(low, value)) : fallback
}

function quality(value: string): string {
  return ['standard', 'higher', 'exhigh', 'lossless', 'hires'].includes(value) ? value : 'exhigh'
}

export class Profile {
  stream: string = 'exhigh'
  download: string = 'exhigh'
  equalizer: boolean = false
  gains: number[] = curves[0].slice()
  compress: boolean = false
  preset: number = 0
  left: number = 100
  right: number = 100
}

export function normalize(raw: Profile): Profile {
  const value = new Profile()
  value.stream = quality(raw.stream)
  value.download = quality(raw.download)
  value.equalizer = raw.equalizer === true
  value.compress = raw.compress === true
  value.preset = Number.isInteger(raw.preset) ? bounded(raw.preset, 0, compression.length - 1, 0) : 0
  value.left = bounded(raw.left, 0, 100, 100)
  value.right = bounded(raw.right, 0, 100, 100)
  if (Array.isArray(raw.gains) && raw.gains.length === 10) {
    value.gains = raw.gains.map(v => bounded(v, -12, 12, 0))
  }
  return value
}

export function configure(decoder: PcmStreamDecoder, value: Profile): boolean {
  let ok = true
  try {
    decoder.setEqGains(value.gains.slice())
    decoder.setEqEnabled(value.equalizer)
  } catch { ok = false }
  try {
    if (decoder.setChannelVolumes) { decoder.setChannelVolumes(value.left / 100, value.right / 100) }
    else if (value.left !== 100 || value.right !== 100) { ok = false }
  } catch { ok = false }
  try {
    const args = compression[value.preset]
    if (decoder.setDrcParams && decoder.setDrcEnabled) {
      if (value.compress) { decoder.setDrcParams(args[0], args[1], args[2], args[3], args[4]) }
      decoder.setDrcEnabled(value.compress)
    } else if (value.compress) { ok = false }
  } catch { ok = false }
  return ok
}

@ObservedV2
export class Sound {
  @Trace value: Profile = new Profile()
  @Trace limited: boolean = false
  @Trace failed: boolean = false
  private store?: preferences.Preferences
  private revision = 0
  private apply: (profile: Profile) => void

  constructor(apply: (profile: Profile) => void) { this.apply = apply }

  start(context: common.Context): void {
    try {
      this.store = preferences.getPreferencesSync(context, { name: 'sound_v1' })
      const text = this.store.getSync('profile', '') as string
      if (text) { this.value = normalize(JSON.parse(text) as Profile) }
    } catch { this.failed = true }
  }

  get curve(): string {
    return String(curves.findIndex(row => row.every((v, i) => this.value.gains[i] === v)))
  }

  async importIfUnset(profile: Profile): Promise<void> {
    if (!this.store || (this.failed && this.revision === 0)) { throw new Error() }
    try {
      if (this.store.getSync('profile', '') || this.revision > 0) {
        if (this.failed) { await this.save() }
      } else {
        this.value = normalize(profile)
        this.apply(this.value)
        await this.save()
      }
    } catch {
      throw new Error('sound_import')
    }
    if (this.failed) { throw new Error() }
  }

  selectCurve(index: number): void {
    if (!curves[index]) { return }
    this.change(v => { v.gains = curves[index].slice(); v.equalizer = true })
  }

  change(edit: (value: Profile) => void, save: boolean = true): void {
    const draft = normalize(this.value)
    edit(draft)
    this.value = normalize(draft)
    this.apply(this.value)
    if (save) { this.save() }
  }

  reset(): void {
    this.value = new Profile()
    this.apply(this.value)
    this.save()
  }

  async save(): Promise<void> {
    const revision = ++this.revision
    try {
      if (!this.store) { throw new Error() }
      this.store.putSync('profile', JSON.stringify(this.value))
      await this.store.flush()
      if (revision === this.revision) { this.failed = false }
    } catch { if (revision === this.revision) { this.failed = true } }
  }
}
