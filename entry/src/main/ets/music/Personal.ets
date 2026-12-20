import { preferences } from '@kit.ArkData'
import { common } from '@kit.AbilityKit'
import { util } from '@kit.ArkTS'

function strings(value: string): string[] {
  const raw = JSON.parse(value) as string[]
  if (!Array.isArray(raw)) { throw new Error() }
  return Array.from(new Set(raw.filter(v => typeof v === 'string' && !!v.trim())))
}

@ObservedV2
export class Personal {
  @Trace hidden: string[] = []
  @Trace slots: string[] = []
  @Trace aliases: Record<string, string> = {}
  @Trace terms: string[] = []
  @Trace remember: boolean = true
  @Trace autoFill: boolean = true
  @Trace listening: boolean = true
  @Trace failed: boolean = false
  @Trace saving: boolean = false
  private db?: preferences.Preferences

  start(context: common.Context): void {
    try {
      const db = preferences.getPreferencesSync(context, { name: 'private_options_v1' })
      this.db = db
      this.remember = db.getSync('remember', true) === true
      this.autoFill = db.getSync('autofill', true) === true
      this.listening = db.getSync('listen', true) === true
      this.hidden = strings(String(db.getSync('hidden', '[]')))
      this.slots = strings(String(db.getSync('slots', '[]'))).filter(v => /^omsp-[0-9a-f-]{36}$/i.test(v))
      if (this.remember) { this.terms = strings(String(db.getSync('terms', '[]'))).slice(0, 12) }
      const names = JSON.parse(String(db.getSync('aliases', '{}'))) as Record<string, string>
      const clean: Record<string, string> = {}
      for (const key of ['omsp'].concat(this.slots)) {
        if (names && typeof names[key] === 'string') { clean[key] = this.label(names[key]) }
      }
      this.aliases = clean
    } catch { this.failed = true }
  }

  private label(value: string): string {
    return Array.from(value.trim().replace(/\s+/g, ' ')).slice(0, 18).join('')
  }

  async rename(slot: string, name: string): Promise<boolean> {
    if (slot !== 'omsp' && !this.slots.includes(slot)) { return false }
    const names: Record<string, string> = {}
    for (const key of ['omsp'].concat(this.slots)) {
      const value = key === slot ? this.label(name) : this.aliases[key]
      if (value) { names[key] = value }
    }
    return this.commitSources(this.slots, names)
  }

  async move(slot: string, delta: number): Promise<boolean> {
    const from = this.slots.indexOf(slot)
    const to = from + delta
    if (from < 0 || Math.abs(delta) !== 1 || to < 0 || to >= this.slots.length) { return false }
    const next = this.slots.slice()
    next.splice(from, 1)
    next.splice(to, 0, slot)
    return this.commitSources(next, this.aliases)
  }

  async configure(remove: string = ''): Promise<boolean> {
    if (remove && !this.slots.includes(remove)) { return false }
    const next = remove ? this.slots.filter(slot => slot !== remove) :
      this.slots.concat(['omsp-' + util.generateRandomUUID()])
    const names: Record<string, string> = {}
    for (const key of ['omsp'].concat(next)) {
      if (this.aliases[key]) { names[key] = this.aliases[key] }
    }
    return this.commitSources(next, names)
  }

  private async commitSources(next: string[], names: Record<string, string>): Promise<boolean> {
    if (!this.db || this.saving) { return false }
    this.saving = true
    try {
      this.db.putSync('slots', JSON.stringify(next))
      this.db.putSync('aliases', JSON.stringify(names))
      await this.db.flush()
      this.aliases = names
      this.slots = next
      return true
    } catch {
      this.failed = true
      // Preferences keeps staged writes in memory. A later unrelated flush must not commit a failed reorder.
      try {
        this.db.putSync('slots', JSON.stringify(this.slots))
        this.db.putSync('aliases', JSON.stringify(this.aliases))
      } catch {}
      return false
    } finally { this.saving = false }
  }

  async setAutoFill(enabled: boolean, importing: boolean = false): Promise<void> {
    try {
      if (!this.db) { throw new Error() }
      if (importing && this.db.getSync('autofill', '') !== '') { return }
      this.autoFill = enabled
      this.db.putSync('autofill', enabled)
      await this.db.flush()
    } catch {
      this.failed = true
      if (importing) { throw new Error('autofill_import') }
    }
  }

  record(term: string): void {
    const text = term.trim()
    if (!this.remember || !text || text.length > 256) { return }
    this.terms = [text].concat(this.terms.filter(item => item !== text)).slice(0, 12)
    this.save()
  }

  clear(term: string = ''): void {
    this.terms = term ? this.terms.filter(item => item !== term) : []
    this.save()
  }

  async save(): Promise<void> {
    try {
      if (!this.db) { throw new Error() }
      this.db.putSync('listen', this.listening)
      this.db.putSync('hidden', JSON.stringify(this.hidden))
      this.db.putSync('remember', this.remember)
      this.db.putSync('terms', JSON.stringify(this.terms))
      await this.db.flush()
    } catch { this.failed = true }
  }
}
