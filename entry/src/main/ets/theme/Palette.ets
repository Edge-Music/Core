export interface RGB {
  red: number
  green: number
  blue: number
}

function linear(byte: number): number {
  const s = byte / 255
  return s <= 0.04045 ? s / 12.92 : Math.pow((s + 0.055) / 1.055, 2.4)
}

export function luminance(rgb: RGB): number {
  return linear(rgb.red) * 0.2126 + linear(rgb.green) * 0.7152 + linear(rgb.blue) * 0.0722
}

function blend(rgb: RGB, target: number, amount: number): RGB {
  return {
    red: Math.round(rgb.red + (target - rgb.red) * amount),
    green: Math.round(rgb.green + (target - rgb.green) * amount),
    blue: Math.round(rgb.blue + (target - rgb.blue) * amount)
  }
}

function tone(rgb: RGB, dark: boolean): RGB {
  // Leave contrast headroom for the tinted player surface in each mode.
  for (let step = 0; step <= 50; step++) {
    const candidate = blend(rgb, dark ? 255 : 0, step / 50)
    if (dark ? luminance(candidate) >= 0.36 : luminance(candidate) <= 0.13) { return candidate }
  }
  return rgb
}

function hex(rgb: RGB): string {
  return '#' + [rgb.red, rgb.green, rgb.blue].map((v: number) => v.toString(16).padStart(2, '0')).join('')
}

function block(selector: string, rgb: RGB, dark: boolean): string {
  const primary = hex(tone(rgb, dark))
  const foreground = hex(blend(rgb, dark ? 0 : 255, 1))
  return selector + ' { --primary: ' + primary + '; --primary-foreground: ' + foreground +
    '; --ring: ' + primary + '; }'
}

export function palette(main: RGB, vivid: RGB): string {
  for (const sample of [main, vivid]) {
    const channels = [sample.red, sample.green, sample.blue]
    if (!channels.every((v: number) => Number.isInteger(v) && v >= 0 && v <= 255)) { continue }
    if (Math.max(...channels) - Math.min(...channels) >= 28) {
      return block(':root', sample, false) + '\n' + block('.dark', sample, true)
    }
  }
  return ''
}
