import { SparkAnim, SparkUI } from '@ospark/sparkui'

// Keep outgoing content brief so labels and controls do not linger above the new page.
export function pageMotion(key: string, rise: number = 0, scale: number = 1): TransitionEffect {
  const theme = SparkUI.theme
  if (!SparkAnim.duration(theme, key, 'normal')) { return TransitionEffect.IDENTITY }
  return TransitionEffect.asymmetric(
    SparkAnim.enter(theme, key, 'normal', scale, rise),
    TransitionEffect.OPACITY.animation(SparkAnim.attr(theme, key, 'fast')))
}

export function detailMotion(wide: boolean): TransitionEffect {
  const theme = SparkUI.theme
  if (!SparkAnim.duration(theme, 'tabs', 'normal')) { return TransitionEffect.IDENTITY }
  const enter = TransitionEffect.OPACITY.combine(TransitionEffect.translate({ x: wide ? 10 : 24 }))
  const leave = TransitionEffect.OPACITY.combine(TransitionEffect.translate({ x: wide ? -6 : 12 }))
  return TransitionEffect.asymmetric(enter.animation(SparkAnim.attr(theme, 'tabs', 'normal')),
    leave.animation(SparkAnim.attr(theme, 'tabs', 'fast')))
}
