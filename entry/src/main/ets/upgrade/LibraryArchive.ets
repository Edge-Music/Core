import { Entry } from '../music/Catalog'
import { Shelf, Collection, copySong } from '../music/Shelf'
import { Listening, Listen, parseLedger } from '../music/Listening'
import { combineLists } from './Migration'

export class LibraryArchive {
  format: string = 'MusicTogether/library/1'
  lists: Collection[] = []
  history: Listen[] = []
  skipped: number = 0
  tracks: number = 0
}

function portable(song: Entry, shelf: Shelf): Entry | undefined {
  if (song.provider === 'local') { return undefined }
  const stored = shelf.storedSong(song)
  if (stored) { stored.offlineId = undefined }
  return stored
}

function rowWithSong(row: Listen, song: Entry): Listen {
  return { song, plays: row.plays, legacy: row.legacy, slots: row.slots.slice(), last: row.last, millis: row.millis }
}

export function exportLibrary(shelf: Shelf, history: Listening): string {
  if (!shelf.ready || !history.ready) { throw new Error() }
  const archive = new LibraryArchive()
  for (const list of shelf.lists) {
    const tracks: Entry[] = []
    for (const row of list.tracks) {
      const song = portable(row, shelf)
      if (song) { tracks.push(song) }
    }
    if (tracks.length) { archive.lists.push({ id: list.id, name: list.name, tracks }) }
  }
  for (const row of history.recent) {
    const song = portable(row.song, shelf)
    if (song) { archive.history.push(rowWithSong(row, song)) }
  }
  if (!archive.lists.length && !archive.history.length) { return '' }
  return JSON.stringify(archive)
}

function bindArchived(raw: Entry, shelf: Shelf): Entry | undefined {
  if (raw.provider === 'local' || raw.offlineId || raw.duration < 0 || raw.id.length > 512 ||
    !raw.title.trim() || raw.title.length > 1024 || raw.subtitle.length > 4096 || raw.owner.length > 128 ||
    (raw.provider === 'netease' && !/^[1-9]\d*$/.test(raw.id))) { throw new Error() }
  return shelf.currentSong(copySong(raw, raw.owner))
}

export function previewLibrary(text: string, shelf: Shelf): LibraryArchive {
  if (!shelf.ready || text.length > 16777216) { throw new Error() }
  const input = JSON.parse(text) as LibraryArchive
  const plan = new LibraryArchive()
  if (input.format !== plan.format || !Array.isArray(input.lists) || !Array.isArray(input.history)) { throw new Error() }
  const ids = new Set<string>()
  for (const list of input.lists) {
    if (ids.has(list.id) || typeof list.name !== 'string' || !Array.isArray(list.tracks) ||
      (list.id !== 'hearts' && (!/^[a-f0-9-]{36}$/i.test(list.id) || !list.name.trim() ||
        list.name.length > 60))) { throw new Error() }
    ids.add(list.id)
    const tracks: Entry[] = []
    for (const item of list.tracks) {
      const song = bindArchived(item, shelf)
      if (song) { tracks.push(song); plan.tracks++ } else { plan.skipped++ }
    }
    if (tracks.length) { plan.lists.push({ id: list.id, name: list.name, tracks }) }
  }
  const records = parseLedger(JSON.stringify({ version: 1, records: input.history }))
  for (const row of records) {
    if (row.last > Date.now() + 86400000) { throw new Error() }
    const song = bindArchived(row.song, shelf)
    if (song) { plan.history.push(rowWithSong(row, song)) } else { plan.skipped++ }
  }
  return plan
}

export async function restoreLibrary(plan: LibraryArchive, shelf: Shelf, history: Listening): Promise<number> {
  if (!history.ready || !shelf.ready || plan.history.some(row => !shelf.storedSong(row.song))) { throw new Error() }
  if (plan.lists.length && !await shelf.mergeIncoming(original => combineLists(original, plan.lists, shelf))) {
    throw new Error()
  }
  return plan.history.length ? await history.importHistory(plan.history, true) : 0
}
