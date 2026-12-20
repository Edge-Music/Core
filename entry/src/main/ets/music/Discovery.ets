import { Listen } from './Listening'
import { Catalog, CatalogState, Entry, identity, Library } from './Catalog'

export function blendSongs(daily: Entry[], extras: Entry[], known: Entry[], mode: string): Entry[] {
  const familiar = new Set(known.map(song => identity(song)))
  const seen = new Set<string>()
  const pool: Entry[] = []
  const sources = [daily.filter(song => song.provider === 'netease'), daily.filter(song => song.provider === 'omsp'),
    extras.filter(song => song.provider === 'netease'), extras.filter(song => song.provider === 'omsp')]
  if (mode === 'familiar') { sources.unshift(known) }
  const count = Math.max(...sources.map(group => group.length))
  for (let i = 0; i < count; i++) {
    for (const group of sources) {
      const song = group[i]
      if (!song) { continue }
      const key = identity(song)
      if (seen.has(key) || (mode === 'fresh' && familiar.has(key))) { continue }
      seen.add(key)
      pool.push(song)
    }
  }
  return pool
}

interface WeightedSong {
  song: Entry
  score: number
}

function terms(title: string): string[] {
  const text = title.toLowerCase().replace(/\s+/g, '').slice(0, 64)
  const result = new Set<string>()
  for (let i = 1; i < text.length; i++) { result.add(text.slice(i - 1, i + 1)) }
  return Array.from(result)
}

// Keep the provider's daily sequence. Only the two opt-in mixes use the local taste profile.
export function personalizedMix(daily: Entry[], extras: Entry[], known: Entry[], mode: string,
  recent: Listen[], now: number = Date.now()): Entry[] {
  if (mode === 'daily' || !recent.length) { return blendSongs(daily, extras, known, mode) }
  const weights = new Map<string, number>()
  const artists = new Map<string, number>()
  const tokens = new Map<string, number>()
  const history: Entry[] = []
  for (const row of recent) {
    const age = Math.max(0, now - row.last) / 86400000
    const weight = Math.log2(1 + row.plays) / (1 + age / 30)
    weights.set(identity(row.song), weight)
    history.push(row.song)
    if (history.length > 100) { continue }
    for (const name of row.song.artistNames ?? []) { artists.set(name, (artists.get(name) ?? 0) + weight) }
    for (const term of terms(row.song.title)) { tokens.set(term, (tokens.get(term) ?? 0) + weight) }
  }
  const candidates = blendSongs(daily, extras, history.concat(known), mode)
  const ranked = candidates.map((song: Entry, index: number): WeightedSong => {
    let artist = 0
    for (const name of song.artistNames ?? []) { artist = Math.max(artist, artists.get(name) ?? 0) }
    const words = terms(song.title)
    let match = 0
    for (const term of words) { match += tokens.get(term) ?? 0 }
    const affinity = Math.log2(1 + artist) + Math.log2(1 + match / Math.max(1, words.length)) * 0.4
    const repeats = weights.get(identity(song)) ?? 0
    const score = repeats * 2 + affinity + 1 / (index + 1)
    return { song, score }
  })
  ranked.sort((a, b) => b.score - a.score)
  return ranked.map(item => item.song)
}

function blank(): CatalogState {
  return { items: [], connected: 0, loading: true, failed: [], query: { keyword: '', kind: 'playlists' } }
}

@ObservedV2
export class Discovery {
  @Trace daily: CatalogState = blank()
  @Trace mix: CatalogState = blank()
  @Trace picks: CatalogState = blank()
  @Trace charts: CatalogState = blank()
  @Trace mode: string = 'daily'
  private readonly feeds: Catalog[]

  constructor(sources: Library[]) {
    this.feeds = [new Catalog(sources), new Catalog(sources),
      new Catalog(sources), new Catalog(sources)]
  }

  start(): void {
    this.feeds[0].load({ feed: 'daily', kind: 'songs', keyword: '' }, state => { this.daily = state })
    this.feeds[1].load({ feed: 'mix', kind: 'songs', keyword: '' }, state => { this.mix = state })
    this.feeds[2].load({ feed: 'picks', kind: 'playlists', keyword: '' }, state => { this.picks = state })
    this.feeds[3].load({ feed: 'charts', kind: 'playlists', keyword: '' }, state => { this.charts = state })
  }

  stop(): void {
    this.feeds.forEach(feed => feed.cancel())
  }
}
