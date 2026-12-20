import { preferences } from '@kit.ArkData'
import { common } from '@kit.AbilityKit'
import { SparkAccentName, SparkThemeMode, SparkUI } from '@ospark/sparkui'

export class Appearance {
  readonly mode: SparkThemeMode
  readonly accent: SparkAccentName

  readonly matchCover: boolean
  readonly rhythm: boolean

  constructor(mode: string = 'system', accent: string = 'blue', matchCover: boolean = false,
    rhythm: boolean = false) {
    this.matchCover = matchCover
    this.rhythm = rhythm
    this.mode = mode === 'dark' || mode === 'light' ? mode : 'system'
    this.accent = accent === 'none' || accent === 'orange' || accent === 'red' || accent === 'yellow' ||
      accent === 'violet' || accent === 'rose' || accent === 'green' ? accent : 'blue'
  }

  apply(css: string): void {
    SparkUI.themes.setMode(this.mode)
    if (SparkUI.themes.accent !== this.accent) { SparkUI.themes.useAccent(this.accent) }
    if (this.matchCover && css) {
      SparkUI.themes.loadString(css)
    } else {
      SparkUI.themes.resetOverrides()
    }
  }
}

// Keep the new UI independent of the 3.2 preference store until migration has been verified.
export class AppearanceStore {
  private readonly store: preferences.Preferences

  constructor(context: common.Context) {
    this.store = preferences.getPreferencesSync(context, { name: 'appearance_v1' })
  }

  read(): Appearance {
    try {
      return new Appearance(String(this.store.getSync('mode', 'system')), String(this.store.getSync('accent', 'blue')),
        this.store.getSync('cover', false) === true, this.store.getSync('rhythm', false) === true)
    } catch {
      throw new Error('appearance_read')
    }
  }

  async importMode(mode: string): Promise<Appearance | undefined> {
    try {
      if (!['dark', 'light'].includes(mode) || this.store.getSync('mode', '')) { return undefined }
      this.store.putSync('mode', mode)
      await this.store.flush()
      return this.read()
    } catch {
      throw new Error('appearance_import')
    }
  }

  async save(value: Appearance): Promise<void> {
    try {
      this.store.putSync('mode', value.mode)
      this.store.putSync('accent', value.accent)
      this.store.putSync('cover', value.matchCover)
      this.store.putSync('rhythm', value.rhythm)
      await this.store.flush()
    } catch {
      throw new Error('appearance_save')
    }
  }
}
