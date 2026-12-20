import { LyricText } from './Lyrics'
export type Kind = 'songs' | 'playlists' | 'artists' | 'albums'
export type Provider = 'netease' | 'omsp' | 'local'

// Resize only known NetEase artwork. Preserve signed or third-party URLs byte for byte.
export function cover(url: string, pixels: number): string {
  if (!url || url.startsWith('cover://')) { return '' }
  if (!/^https?:\/\/(?:[a-z0-9-]+\.)*music\.126\.net\//i.test(url) || pixels <= 0) { return url }
  const side = Math.max(64, Math.min(1600, Math.round(pixels)))
  const param = 'param=' + side + 'y' + side
  const hash = url.indexOf('#')
  const base = hash < 0 ? url : url.slice(0, hash)
  const tail = hash < 0 ? '' : url.slice(hash)
  if (/[?&](?:signature|sign|token|auth_key|expires)=/i.test(base)) { return url }
  if (/[?&]param=/i.test(base)) { return base.replace(/([?&])param=[^&]*/i, '$1' + param) + tail }
  return base + (base.includes('?') ? '&' : '?') + param + tail
}

export interface Entry {
  provider: Provider
  owner: string
  kind: Kind
  id: string
  title: string
  subtitle: string
  protectedList?: boolean
  managed?: boolean
  subscribed?: boolean
  artistId?: string
  albumId?: string
  albumName?: string
  artistNames?: string[]
  offlineId?: string
  cover: string
  duration: number
  playable: boolean
}

export interface Query {
  offset?: number
  feed?: 'daily' | 'picks' | 'charts' | 'mix'
  kind: Kind
  keyword: string
  parent?: Entry
}

export interface Library {
  slot?: string
  scope?: string
  enabled?: boolean
  artwork?(track: Entry): Promise<string>
  favorite(track: Entry, wanted: boolean): Promise<void>
  liked(track: Entry): Promise<boolean>
  provider: Provider
  lyrics(track: Entry): Promise<LyricText>
  read(query: Query): Promise<Entry[] | undefined>
  resolve(track: Entry, level?: string, report?: (br: number) => void): Promise<string>
  download(track: Entry, level: string, words?: (value: LyricText) => void): Promise<string>
}

export interface CatalogState {
  pages?: Map<string, number>
  query: Query
  items: Entry[]
  failed: Provider[]
  connected: number
  loading: boolean
}

export function identity(item: Entry): string {
  return JSON.stringify([item.provider, item.owner, item.kind, item.id])
}

export function filterTracks(items: Entry[], text: string): Entry[] {
  const term = text.trim().toLowerCase()
  return term ? items.filter(item => (item.title + ' ' + item.subtitle).toLowerCase().includes(term)) : items
}

export function queueFor(items: Entry[]): Entry[] {
  return items.filter(item => item.kind === 'songs' && item.playable)
}

export function serves(source: Library, item: Entry): boolean {
  return source.provider === item.provider && (source.scope === undefined || source.scope === item.owner)
}

interface CachedQuery {
  rows: Entry[]
  until: number
}

export class Catalog {
  private queries = new Map<string, CachedQuery>()
  private cacheGeneration = 0
  cacheEnabled: boolean = true

  cacheCount(): number { return this.queries.size }

  clearCache(): void {
    this.cacheGeneration++
    this.queries.clear()
  }

  private async request(source: Library, query: Query): Promise<Entry[] | undefined> {
    if (!this.cacheEnabled || !query.keyword || !source.scope || query.parent || query.feed) { return source.read(query) }
    const generation = this.cacheGeneration
    const key = JSON.stringify([source.slot ?? source.provider, source.scope, query.kind, query.keyword, query.offset])
    const cached = this.queries.get(key)
    if (cached && cached.until > Date.now()) { return cached.rows }
    const rows = await source.read(query)
    if (generation === this.cacheGeneration && rows?.length && rows.length <= 300) {
      if (this.queries.size >= 24) { this.queries.delete(Array.from(this.queries.keys())[0]) }
      this.queries.set(key, { rows, until: Date.now() + 60000 })
    }
    return rows
  }

  private revision: number = 0
  private readonly libraries: Library[]

  constructor(libraries: Library[]) {
    this.libraries = libraries
  }

  cancel(): void {
    this.revision++
  }

  async load(query: Query, render: (state: CatalogState) => void, prior?: CatalogState): Promise<void> {
    if (prior && (prior.loading || !prior.pages?.size)) { return }
    const revision = ++this.revision
    const sources = this.libraries.filter(service => (query.parent ? serves(service, query.parent) : service.enabled !== false) &&
      (!prior || prior.pages?.has(service.slot ?? service.provider)))
    const batches = new Map<string, Entry[]>()
    const pages = new Map<string, number>()
    const failed: Provider[] = []
    const search = !!query.keyword && !query.parent
    const existing = new Set((prior?.items ?? []).map(row => identity(row)))
    let pending = sources.length
    const publish = (): void => {
      if (revision !== this.revision) { return }
      const items: Entry[] = prior?.items.slice() ?? []
      const seen = new Set<string>(existing)
      for (const source of sources) {
        const batch = batches.get(source.slot ?? source.provider) ?? []
        for (const entry of batch) {
          const key = identity(entry)
          if (query.parent || !seen.has(key)) { items.push(entry) }
          seen.add(key)
        }
      }
      render({ query, items, failed: failed.slice(), connected: Math.max(prior?.connected ?? 0, batches.size),
        pages: new Map<string, number>(pages), loading: pending > 0 })
    }
    publish()
    await Promise.all(sources.map(async (source: Library) => {
      const key = source.slot ?? source.provider
      const offset = prior?.pages?.get(key) ?? 0
      try {
        const request: Query = search ? { keyword: query.keyword, kind: query.kind, offset } : query
        const result = await this.request(source, request)
        if (result !== undefined) {
          batches.set(key, result)
          const limit = source.provider === 'omsp' ? offset + 30 : 30
          if (search && result.length >= limit && result.some(row => !existing.has(identity(row)))) {
            pages.set(key, offset + 30)
          }
        }
      } catch {
        failed.push(source.provider)
        if (search) { pages.set(key, offset) }
      }
      pending--
      publish()
    }))
  }

  async lyrics(track: Entry): Promise<LyricText> {
    const service = this.libraries.find(item => serves(item, track))
    if (!service || track.kind !== 'songs') { throw new Error() }
    return service.lyrics(track)
  }

  async resolve(track: Entry, level: string = 'exhigh', report?: (br: number) => void): Promise<string> {
    const service = this.libraries.find(item => serves(item, track))
    if (!service || track.kind !== 'songs' || !track.playable) { throw new Error() }
    const address = await service.resolve(track, level, report)
    if (!/^https?:\/\/[^\s]+$/i.test(address)) { throw new Error() }
    return address
  }
}
