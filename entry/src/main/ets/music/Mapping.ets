import { Entry, Kind, Provider } from './Catalog'

interface Name {
  id?: string | number
  name?: string
  nickname?: string
}

interface Cover {
  id?: string | number
  name?: string
  cover?: string
  picUrl?: string
}

interface Access {
  playable?: boolean
  st?: number
  pl?: number
}

export interface RemoteItem {
  id: string | number
  name?: string
  artists?: Name[]
  ar?: Name[]
  artist?: Name
  userId?: number | string
  subscribed?: boolean
  specialType?: number
  protectedList?: boolean
  managed?: boolean
  creator?: Name
  al?: Cover
  album?: Cover
  cover?: string
  coverImgUrl?: string
  avatar?: string
  picUrl?: string
  img1v1Url?: string
  dt?: number
  duration?: number
  privilege?: Access
}

export interface TrackId {
  id: number
}

function relatedId(value?: string | number): string | undefined {
  if (typeof value === 'number') { return Number.isSafeInteger(value) && value > 0 ? String(value) : undefined }
  return typeof value === 'string' && value.length <= 128 && /^[\w.-]+$/.test(value) && value !== '0' ? value : undefined
}

function label(name?: string): string {
  return typeof name === 'string' ? name.trim() : ''
}

export function mapItems(rows: RemoteItem[], kind: Kind, provider: Provider, owner: string): Entry[] {
  if (!Array.isArray(rows)) { throw new Error() }
  const items: Entry[] = []
  for (const raw of rows) {
    if (!raw || (typeof raw.id !== 'string' && !Number.isSafeInteger(raw.id))) { continue }
    const id = String(raw.id).trim()
    const title = label(raw.name)
    if (!id || !title || (provider === 'netease' && !/^\d+$/.test(id))) { continue }
    const album = raw.al ?? raw.album
    const creators = raw.ar ?? raw.artists
    const names = Array.isArray(creators) ? creators.map((item: Name) => label(item?.name)).filter(value => !!value) : []
    if (!names.length && label(raw.artist?.name)) { names.push(label(raw.artist?.name)) }
    const byline = names.join(' / ') || label(raw.creator?.nickname) || label(raw.creator?.name)
    const subtitle = kind === 'songs' && album?.name ? [byline, label(album.name)].filter(value => !!value).join(' · ') : byline
    const artwork = label(raw.cover ?? raw.coverImgUrl ?? raw.avatar ?? raw.picUrl ?? raw.img1v1Url ?? album?.cover ?? album?.picUrl)
    const duration = raw.dt ?? raw.duration ?? 0
    const access = raw.privilege
    items.push({ provider, owner, kind, id, title, subtitle, cover: /^https?:\/\//i.test(artwork) ||
      (kind === 'playlists' && /^cover:\/\/\d+$/.test(artwork)) ? artwork : '',
      protectedList: raw.protectedList, managed: provider === 'netease' && kind === 'playlists' && raw.managed === true,
      subscribed: raw.subscribed, artistNames: names,
      artistId: relatedId(creators?.[0]?.id ?? raw.artist?.id),
      albumId: relatedId(album?.id), albumName: label(album?.name),
      duration: Number.isFinite(duration) && duration > 0 ? duration : 0,
      playable: access?.playable !== false && (access?.st ?? 0) >= 0 && access?.pl !== 0 })
  }
  return items
}

// Track IDs, not the order of a batched detail response, define a NetEase playlist.
export async function orderedTracks(inline: RemoteItem[], order: TrackId[],
  fetch: (ids: string) => Promise<RemoteItem[]>): Promise<RemoteItem[]> {
  if (order.length === 0) { return inline }
  const byId = new Map<string, RemoteItem>()
  const missing = new Set<string>()
  for (const item of inline) { byId.set(String(item.id), item) }
  for (const ref of order) {
    if (!Number.isSafeInteger(ref.id) || ref.id <= 0) { continue }
    const key = String(ref.id)
    if (!byId.has(key)) { missing.add(key) }
  }
  const keys = Array.from(missing)
  for (let i = 0; i < keys.length; i += 200) {
    const rows = await fetch(keys.slice(i, i + 200).join(','))
    for (const item of rows) { byId.set(String(item.id), item) }
  }
  const result: RemoteItem[] = []
  for (const ref of order) {
    const item = byId.get(String(ref.id))
    if (item) { result.push(item) }
  }
  return result
}
