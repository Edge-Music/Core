import { Entry, identity } from '../music/Catalog'
import { Shelf, Collection, copySong } from '../music/Shelf'
import { Playback, PlayMode } from '../playback/Transport'

export interface Handoff {
  version: number
  at: number
  track: Entry
  position: number
  playing: boolean
  mode: PlayMode
}

interface SharedLists {
  version: number
  lists: Collection[]
}

function portable(song: Entry, shelf: Shelf): Entry | undefined {
  if (song.provider === 'local') { return undefined }
  const stored = shelf.storedSong(song)
  if (!stored) { return undefined }
  stored.offlineId = undefined
  return stored
}

function rebind(raw: Entry, shelf: Shelf): Entry | undefined {
  if (raw.provider === 'local' || raw.offlineId || raw.id.length > 512 ||
    raw.title.length > 1024 || raw.subtitle.length > 4096 || raw.duration < 0 ||
    (raw.provider === 'netease' && !/^\d+$/.test(raw.id))) { throw new Error() }
  const song = copySong(raw, raw.owner)
  return shelf.currentSong(song)
}

export function packHandoff(value: Playback, shelf: Shelf, now: number): string {
  if (!value.track || !['playing', 'paused'].includes(value.phase) || value.track.offlineId) { return '' }
  const track = portable(value.track, shelf)
  if (!track) { return '' }
  const data: Handoff = { version: 1, at: now, track, position: Math.max(0, Math.round(value.position)),
    playing: value.phase === 'playing', mode: value.mode }
  const text = JSON.stringify(data)
  return text.length <= 16000 ? text : ''
}

export function unpackHandoff(text: string, shelf: Shelf, now: number): Handoff {
  if (!text || text.length > 16000) { throw new Error() }
  const data = JSON.parse(text) as Handoff
  if (data.version !== 1 || !Number.isSafeInteger(data.at) || Math.abs(now - data.at) > 300000 ||
    !Number.isSafeInteger(data.position) || data.position < 0 || data.position > 86400000 ||
    typeof data.playing !== 'boolean' || !['sequence', 'single', 'loop', 'shuffle'].includes(data.mode)) {
    throw new Error()
  }
  const track = rebind(data.track, shelf)
  if (!track || !track.playable || (track.duration > 0 && data.position > track.duration)) { throw new Error() }
  return { version: 1, track, at: data.at, position: data.position, playing: data.playing, mode: data.mode }
}

export function shareLists(shelf: Shelf): string {
  if (!shelf.ready) { throw new Error() }
  const lists: Collection[] = []
  for (const list of shelf.lists) {
    if (list.id === 'hearts') { continue }
    const tracks: Entry[] = []
    for (const song of list.tracks) {
      const track = portable(song, shelf)
      if (track) { tracks.push(track) }
    }
    if (tracks.length) { lists.push({ id: list.id, name: list.name, tracks }) }
  }
  if (!lists.length) { return '' }
  const data: SharedLists = { version: 1, lists }
  const text = JSON.stringify(data)
  if (text.length > 1000000) { throw new Error() }
  return text
}

// Merge by stable playlist ID. Keep existing names, order, other accounts and local-only songs.
export function mergeLists(saved: Collection[], text: string, shelf: Shelf): Collection[] {
  if (!shelf.ready || !text || text.length > 1000000) { throw new Error() }
  const data = JSON.parse(text) as SharedLists
  if (data.version !== 1 || !Array.isArray(data.lists)) { throw new Error() }
  const result = saved.slice()
  let matched = false
  for (const list of data.lists) {
    if (!/^[a-f0-9-]{36}$/i.test(list.id) || !Array.isArray(list.tracks) ||
      typeof list.name !== 'string' || !list.name.trim() || list.name.length > 60) { throw new Error() }
    const index = result.findIndex(row => row.id === list.id)
    const tracks: Entry[] = index < 0 ? [] : result[index].tracks.slice()
    const seen = new Set(tracks.map(row => identity(row)))
    const previous = tracks.length
    for (const raw of list.tracks) {
      const current = rebind(raw, shelf)
      if (!current) { continue }
      const song = portable(current, shelf)
      if (!song) { continue }
      matched = true
      const key = identity(song)
      if (!seen.has(key)) { tracks.push(song); seen.add(key) }
    }
    if (previous === tracks.length) { continue }
    if (index >= 0) {
      result[index] = { id: list.id, name: result[index].name, tracks }
    } else {
      let name = list.name.trim()
      let suffix = 2
      while (result.some(row => row.name === name)) { name = list.name.trim().slice(0, 50) + ' (' + suffix++ + ')' }
      result.push({ id: list.id, name, tracks })
    }
  }
  if (!matched) { throw new Error() }
  return result
}
