import { Entry } from '../music/Catalog'
import { Playback, PlayMode } from './Transport'

export interface QueueCursor {
  key: string
  index: number
  position: number
  mode: PlayMode
}

export interface Snapshot {
  radio?: string
  version: number
  tracks: Entry[]
  order: number[]
  cursor: QueueCursor
}

export function cursorFor(key: string, value: Playback): QueueCursor {
  return { key, index: value.index, mode: value.mode, position: value.phase === 'ended' ? 0 : Math.round(value.position) }
}

// Explicit allowlist: no session, remote cover (may contain a signature), or temporary playback URL.
function durable(track: Entry): Entry {
  if (!track || track.kind !== 'songs' || !track.playable ||
    (track.provider !== 'netease' && track.provider !== 'omsp' && track.provider !== 'local') ||
    (track.provider === 'local' && track.owner !== 'device') ||
    typeof track.owner !== 'string' || !track.owner || typeof track.id !== 'string' || !track.id ||
    typeof track.title !== 'string' || typeof track.subtitle !== 'string' ||
    !Number.isFinite(track.duration) || track.duration < 0) { throw new Error() }
  return { provider: track.provider, owner: track.owner, id: track.id, kind: 'songs', playable: true,
    offlineId: track.offlineId && /^[0-9a-f-]{36}$/i.test(track.offlineId) ? track.offlineId : undefined,
    artistId: typeof track.artistId === 'string' && /^[\w.-]{1,128}$/.test(track.artistId) ? track.artistId : undefined,
    albumId: typeof track.albumId === 'string' && /^[\w.-]{1,128}$/.test(track.albumId) ? track.albumId : undefined,
    albumName: typeof track.albumName === 'string' ? track.albumName : undefined,
    artistNames: track.artistNames?.filter(name => typeof name === 'string'),
    title: track.title, subtitle: track.subtitle, duration: track.duration, cover: '' }
}

export function snapshotFor(cursor: QueueCursor, tracks: Entry[], order: number[], radio: string = ''): Snapshot {
  const result: Snapshot = { version: 1, cursor, tracks: tracks.map(durable), order: order.slice() }
  if (['daily', 'fresh', 'familiar'].includes(radio)) { result.radio = radio }
  return result
}

function valid(point: QueueCursor, count: number): boolean {
  return !!point && typeof point.key === 'string' && point.key.length > 0 &&
    Number.isInteger(point.index) && point.index >= 0 && point.index < count &&
    Number.isSafeInteger(point.position) && point.position >= 0 &&
    ['sequence', 'single', 'loop', 'shuffle'].includes(point.mode)
}

export function decodeSnapshot(raw: string, progress: string): Snapshot | undefined {
  if (!raw) { return undefined }
  const saved = JSON.parse(raw) as Snapshot
  if (saved?.version !== 1 || !Array.isArray(saved.tracks) || !Array.isArray(saved.order) ||
    !valid(saved.cursor, saved.tracks.length)) { throw new Error() }
  let cursor = saved.cursor
  if (progress) {
    try {
      const point = JSON.parse(progress) as QueueCursor
      if (valid(point, saved.tracks.length) && point.key === cursor.key) { cursor = point }
    } catch {
      // The queue file carries a complete fallback position for interrupted progress writes.
    }
  }
  const track = saved.tracks[cursor.index]
  if (track?.duration > 0 && cursor.position >= track.duration) { cursor.position = 0 }
  return snapshotFor(cursor, saved.tracks, saved.order, saved.radio)
}
