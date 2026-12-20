import { LegacyLibrary, LegacySpring, TrackRef } from './LegacyLibrary'
import { Entry, identity } from '../music/Catalog'
import { Collection, Shelf } from '../music/Shelf'
import { Listen } from '../music/Listening'
import { Profile } from '../playback/Sound'
import { PlayMode } from '../playback/Transport'

export interface AudioCopy {
  song: Entry
  path: string
  size: number
  added: number
}

export class ImportPlan {
  audio: AudioCopy[] = []
  lists: Collection[] = []
  history: Listen[] = []
  queue: Entry[] = []
  index: number = 0
  mode: PlayMode = 'sequence'
  skipped: number = 0
  sound?: Profile
  resume?: boolean
  autoFill?: boolean
  spring?: LegacySpring
  theme: string = ''

  hasChanges(): boolean {
    return !!(this.lists.length || this.history.length || this.queue.length || this.sound ||
      this.resume !== undefined || this.autoFill !== undefined || this.spring || this.theme)
  }
}

function qualityName(value: string): string {
  switch (value) {
    case '128000': return 'standard'
    case '192000': return 'higher'
    case '320000': return 'exhigh'
    case '350000': return 'lossless'
    case '999000': return 'hires'
    default: return ''
  }
}

function volume(value: string): number | undefined {
  if (!value || !value.trim()) { return undefined }
  const n = Number(value)
  return Number.isFinite(n) && n >= 0 && n <= 1 ? Math.round(n * 100) : undefined
}

function readSound(options: Record<string, string>): Profile | undefined {
  const value = new Profile()
  let found = false
  const stream = qualityName(options['playing_level'])
  const download = qualityName(options['download_level'])
  if (stream) { value.stream = stream; found = true }
  if (download) { value.download = download; found = true }
  const left = volume(options['vol_left'])
  const right = volume(options['vol_right'])
  if (left !== undefined) { value.left = left; found = true }
  if (right !== undefined) { value.right = right; found = true }
  const gains = (options['eq_gains_db'] ?? '').split(',')
  if (gains.length === 10 && gains.every(v => !!v.trim() && Number.isFinite(Number(v)) && Math.abs(Number(v)) <= 12)) {
    value.gains = gains.map(v => Number(v))
    value.equalizer = options['eq_enabled'] === '1'
    found = true
  }
  const preset = ['Default', 'Speech', 'Vocal', 'Night', 'Mastering', 'Punch', 'Broadcast', 'Limiter']
    .indexOf(options['drc_preset'] ?? 'Default')
  if (preset >= 0 && ['0', '1'].includes(options['drc_enabled'])) {
    value.preset = preset
    value.compress = options['drc_enabled'] === '1'
    found = true
  }
  return found ? value : undefined
}

export function planImport(old: LegacyLibrary, shelf: Shelf, emptyQueue: boolean): ImportPlan {
  const plan = new ImportPlan()
  const accounts = new Map<string, string>()
  for (const account of old.accounts) { accounts.set(account.id, account.digest) }
  const find = (ref: TrackRef): Entry | undefined => {
    const owner = accounts.get(ref.sourceId)
    if (!owner || !ref.title.trim() || ref.id.length > 512) { return undefined }
    const subtitle = [ref.artists.join(' / '), ref.album].filter(value => !!value).join(' · ')
    return shelf.currentSong({ provider: 'omsp', owner, kind: 'songs', id: ref.id, title: ref.title,
      artistNames: ref.artists, subtitle, cover: '', duration: ref.duration, playable: ref.playable })
  }

  for (const file of old.audio) {
    const song = find(file.track)
    if (song) { plan.audio.push({ song, path: file.path, size: file.size, added: file.added }) }
    else { plan.skipped++ }
  }
  for (const list of old.collections) {
    if (list.alternate || !list.name.trim() || list.name.length > 60) { plan.skipped += list.tracks.length; continue }
    const tracks: Entry[] = []
    for (const ref of list.tracks) {
      const item = find(ref)
      if (item) { tracks.push(item) } else { plan.skipped++ }
    }
    if (tracks.length) { plan.lists.push({ id: list.id, name: list.name.trim(), tracks }) }
  }
  for (const row of old.history) {
    const song = find(row.track)
    if (!song || !row.plays || row.last > Date.now() + 86400000) { plan.skipped++; continue }
    plan.history.push({ song, plays: row.plays, last: row.last, millis: 0, slots: [0, 0, 0, 0] })
  }
  if (emptyQueue) {
    for (const ref of old.queue) {
      const song = find(ref)
      if (song?.playable) { plan.queue.push(song) } else { plan.skipped++ }
    }
    const last = old.last ? find(old.last) : undefined
    if (last?.playable) {
      if (!plan.queue.length) { plan.queue.push(last) }
      plan.index = Math.max(0, plan.queue.findIndex(song => identity(song) === identity(last)))
    }
    plan.mode = old.mode === 1 ? 'single' : old.mode === 2 ? 'loop' : old.mode === 3 ? 'shuffle' : 'sequence'
  }
  plan.sound = readSound(old.settings)
  plan.spring = old.spring
  const autoFill = old.settings['v3_auto_topup']
  if (autoFill === '0' || autoFill === '1') { plan.autoFill = autoFill === '1' }
  const resume = old.settings['interrupting_continue']
  if (resume === '0' || resume === '1') { plan.resume = resume === '1' }
  const theme = old.settings['v3_theme_override']
  if (theme === 'light' || theme === 'dark') { plan.theme = theme }
  return plan
}

export function combineLists(original: Collection[], incoming: Collection[], shelf: Shelf): Collection[] {
  const result = original.slice()
  for (const list of incoming) {
    const index = result.findIndex(row => row.id === list.id)
    const prior = result[index]
    const tracks = prior ? prior.tracks.slice() : []
    const seen = new Set(tracks.map(song => identity(song)))
    for (const item of list.tracks) {
      const song = shelf.storedSong(item)
      if (!song) { throw new Error() }
      const key = identity(song)
      if (seen.has(key)) { continue }
      tracks.push(song)
      seen.add(key)
    }
    if (prior) {
      result[index] = { id: prior.id, name: prior.name, tracks }
    } else {
      let name = list.name
      let suffix = 2
      while (result.some(row => row.name === name)) { name = list.name.slice(0, 50) + ' (' + suffix++ + ')' }
      result.push({ id: list.id, name, tracks })
    }
  }
  return result
}
