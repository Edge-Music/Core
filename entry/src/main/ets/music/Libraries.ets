import { playlistCreate, playlistDelete, playlistNameUpdate, playlistTracks, playlistSubscribe } from 'ncmapi'
import { LyricText } from './Lyrics'
import { songDownloadUrlV1 } from 'ncmapi'
import { recommendSongs, personalized, personalizedNewsong, toplist, like, likelist } from 'ncmapi'
import { lyricNew, album, artists, cloudsearch, NcmClient, playlistDetail, playlistTrackAll, songDetail,
  songUrlV1, userPlaylist } from 'ncmapi'
import { DeviceSession } from '../account/DeviceSession'
import { Omsp } from '../account/Omsp'
import { Session } from '../account/SignIn'
import { Entry, Kind, Library, Provider, Query } from './Catalog'
import { mapItems, orderedTracks, RemoteItem, TrackId } from './Mapping'

interface Results {
  playlists?: RemoteItem[]
  songs?: RemoteItem[]
  artists?: RemoteItem[]
  albums?: RemoteItem[]
}

interface SearchResponse {
  result?: Results
}

interface Playlists {
  more?: boolean
  playlist?: RemoteItem[]
}

interface PlaylistBody {
  tracks?: RemoteItem[]
  trackIds?: TrackId[]
}

interface Detail {
  playlist?: PlaylistBody
  hotSongs?: RemoteItem[]
  songs?: RemoteItem[]
}

interface RawLyric {
  lyric?: string
}

interface LyricResponse {
  lrc?: RawLyric
  yrc?: RawLyric
  ytlrc?: RawLyric
  yromalrc?: RawLyric
  tlyric?: RawLyric
  romalrc?: RawLyric
}

interface Location {
  br?: number
  bitrate?: number
  code?: number
  freeTrialInfo?: Object
  isFavorite?: boolean
  lyric?: LyricText
  url?: string
}

interface Stream {
  meta?: Location
  data?: Location[]
}

function select(results: Results, kind: Kind): RemoteItem[] {
  switch (kind) {
    case 'albums': return results.albums ?? []
    case 'artists': return results.artists ?? []
    case 'playlists': return results.playlists ?? []
    default: return results.songs ?? []
  }
}

abstract class ConnectedLibrary implements Library {
  slot?: string
  scope?: string
  enabled: boolean = true
  abstract download(track: Entry, level: string, words?: (value: LyricText) => void): Promise<string>
  abstract liked(track: Entry): Promise<boolean>
  abstract favorite(track: Entry, wanted: boolean): Promise<void>

  protected async account(track: Entry): Promise<Session> {
    const session = await new DeviceSession(this.slot ?? this.provider).read()
    if (!session || track.kind !== 'songs' || track.provider !== this.provider ||
      track.owner !== (session.scope ?? session.user.id)) { throw new Error() }
    return session
  }
  abstract provider: Provider
  protected abstract entries(session: Session, query: Query): Promise<RemoteItem[]>
  protected abstract stream(session: Session, id: string, level: string, report?: (br: number) => void): Promise<string>

  async read(query: Query): Promise<Entry[] | undefined> {
    const session = await new DeviceSession(this.slot ?? this.provider).read()
    if (!session) { return undefined }
    if (query.parent && (query.parent.owner !== (session.scope ?? session.user.id) || query.parent.provider !== this.provider)) {
      throw new Error()
    }
    return mapItems(await this.entries(session, query), query.kind, this.provider, session.scope ?? session.user.id)
  }

  protected abstract words(session: Session, id: string): Promise<LyricText>

  async lyrics(track: Entry): Promise<LyricText> {
    const session = await new DeviceSession(this.slot ?? this.provider).read()
    if (!session || track.owner !== (session.scope ?? session.user.id) || track.provider !== this.provider) {
      throw new Error()
    }
    return this.words(session, track.id)
  }

  async resolve(track: Entry, level: string = 'exhigh', report?: (br: number) => void): Promise<string> {
    const session = await new DeviceSession(this.slot ?? this.provider).read()
    if (!session || track.owner !== (session.scope ?? session.user.id) || track.provider !== this.provider) { throw new Error() }
    return this.stream(session, track.id, level, report)
  }
}

export class OmspLibrary extends ConnectedLibrary {
  provider: Provider = 'omsp'
  constructor(slot: string = 'omsp') {
    super()
    this.slot = slot
  }

  async artwork(track: Entry): Promise<string> {
    const session = await this.account(track)
    const row = await new Omsp(session.endpoint).get<RemoteItem>('/song/detail', session.credential,
      { 'id': track.id, 'uid': session.user.id } as Record<string, string>)
    return mapItems([row], 'songs', 'omsp', track.owner).find(item => item.id === track.id)?.cover ?? ''
  }

  async favorite(track: Entry, wanted: boolean): Promise<void> {
    const session = await this.account(track)
    await new Omsp(session.endpoint).favorite(session.credential, track.id, wanted)
  }

  async liked(track: Entry): Promise<boolean> {
    const session = await this.account(track)
    const song = await new Omsp(session.endpoint).get<Stream>('/song/detail', session.credential,
      { 'id': track.id, 'uid': session.user.id } as Record<string, string>)
    if (typeof song.meta?.isFavorite !== 'boolean') { throw new Error() }
    return song.meta.isFavorite
  }

  protected async entries(session: Session, query: Query): Promise<RemoteItem[]> {
    const api = new Omsp(session.endpoint)
    const token = session.credential
    if (query.feed === 'daily') {
      const daily = await api.get<Detail>('/playlist/detail', token, { 'id': 'daily_songs' } as Record<string, string>)
      if (!daily.songs) { throw new Error() }
      return daily.songs
    }
    if (query.feed) {
      const path = query.feed === 'mix' ? '/song/recommend' :
        query.feed === 'charts' ? '/playlist/toplist' : '/playlist/recommend'
      return api.get<RemoteItem[]>(path, token, { 'limit': '20' } as Record<string, string>)
    }
    if (query.parent) {
      const path = query.parent.kind === 'albums' ? '/album/detail' :
        query.parent.kind === 'artists' ? '/artist/detail' : '/playlist/detail'
      const detail = await api.get<Detail>(path, token, { 'id': query.parent.id, 'limit': '5000' } as Record<string, string>)
      return detail.songs ?? []
    }
    if (!query.keyword) {
      return api.get<RemoteItem[]>('/playlist/list', token, { 'uid': session.user.id, 'limit': '1000' } as Record<string, string>)
    }
    const result = await api.get<Results>('/search', token, { 'keywords': query.keyword, 'limit': String(30 + (query.offset ?? 0)) } as Record<string, string>)
    return select(result, query.kind)
  }

  private lyricKey = ''
  private currentLyrics: LyricText = {}
  private requestNumber = 0

  protected async words(session: Session, id: string): Promise<LyricText> {
    const key = JSON.stringify([session.scope ?? session.user.id, id])
    if (this.lyricKey !== key) { throw new Error() }
    return this.currentLyrics
  }

  private async location(session: Session, id: string, level: string): Promise<Location> {
    const br = level === 'standard' ? '128000' : level === 'higher' ? '192000' :
      level === 'exhigh' ? '320000' : '999000'
    const api = new Omsp(session.endpoint)
    const song = await api.get<Stream>('/song/detail', session.credential,
      { 'id': id, 'uid': session.user.id, 'br': br } as Record<string, string>)
    return song.meta ?? {}
  }

  async download(track: Entry, level: string, words?: (value: LyricText) => void): Promise<string> {
    const meta = await this.location(await this.account(track), track.id, level)
    if (meta.freeTrialInfo || !meta.url) { throw new Error() }
    if (meta.lyric) { words?.(meta.lyric) }
    return meta.url
  }

  protected async stream(session: Session, id: string, level: string, report?: (br: number) => void): Promise<string> {
    const ticket = ++this.requestNumber
    const meta = await this.location(session, id, level)
    if (ticket === this.requestNumber) {
      this.lyricKey = JSON.stringify([session.scope ?? session.user.id, id])
      this.currentLyrics = meta.lyric ?? {}
      report?.(meta.bitrate ?? 0)
    }
    return meta.url ?? ''
  }
}

interface DownloadResponse {
  data?: Location
  code?: number
}

interface NewSong {
  song?: RemoteItem
}

interface NewSongs {
  result?: NewSong[]
}

interface DiscoveryBody {
  code?: number
  data?: DailyBody
  result?: RemoteItem[]
  list?: RemoteItem[]
  ids?: number[]
}

interface DailyBody {
  dailySongs?: RemoteItem[]
}

export class NetEaseLibrary extends ConnectedLibrary {
  provider: Provider = 'netease'
  private pending?: Promise<NcmClient>

  async artwork(track: Entry): Promise<string> {
    const session = await this.account(track)
    const response = await songDetail(await this.client(), { cookie: session.credential, ids: track.id })
    const rows = response.cast<Detail>().body.songs ?? []
    return mapItems(rows, 'songs', 'netease', track.owner).find(item => item.id === track.id)?.cover ?? ''
  }

  async hearts(scope: string): Promise<Entry[]> {
    const session = await this.bound(scope)
    const client = await this.client()
    const cookie = session.credential
    const ids = async (): Promise<number[]> => {
      const response = await likelist(client, { cookie, uid: session.user.id })
      const data = response.cast<DiscoveryBody>().body
      if (data.code !== 200 || !Array.isArray(data.ids) ||
        !data.ids.every(id => Number.isSafeInteger(id) && id > 0)) { throw new Error() }
      return Array.from(new Set<number>(data.ids))
    }
    const before = await ids()
    const rows = await orderedTracks([], before.map((id: number): TrackId => ({ id })), async (batch: string) => {
      const response = await songDetail(client, { cookie, ids: batch })
      return response.cast<Detail>().body.songs ?? []
    })
    const tracks = mapItems(rows, 'songs', 'netease', scope)
    if (tracks.length !== before.length || JSON.stringify(before) !== JSON.stringify(await ids())) { throw new Error() }
    await this.bound(scope)
    return tracks
  }

  private async bound(scope: string): Promise<Session> {
    const session = await new DeviceSession(this.slot ?? this.provider).read()
    if (!session || (session.scope ?? session.user.id) !== scope) { throw new Error() }
    return session
  }

  async change(scope: string, op: string, list?: Entry, name: string = '', song?: Entry): Promise<void> {
    const client = await this.client()
    const cookie = (await this.bound(scope)).credential
    const title = name.trim()
    if (['create', 'rename'].includes(op) && (!title || title.length > 40)) { throw new Error() }
    let code: number | undefined
    if (op === 'create') {
      code = (await playlistCreate(client, { cookie, name: title })).cast<DiscoveryBody>().body.code
    } else {
      if (!list || list.kind !== 'playlists' || list.provider !== 'netease' || list.owner !== scope ||
        !/^[1-9]\d*$/.test(list.id)) { throw new Error() }
      const id = list.id
      if (op === 'follow' || op === 'unfollow') {
        if (list.managed || list.protectedList) { throw new Error() }
        code = (await playlistSubscribe(client, { cookie, id, t: op === 'follow' ? 1 : 0 })).cast<DiscoveryBody>().body.code
      } else if (!list.managed) { throw new Error() }
      else if (op === 'rename') {
        code = (await playlistNameUpdate(client, { cookie, id, name: title })).cast<DiscoveryBody>().body.code
      } else if (op === 'delete') {
        code = (await playlistDelete(client, { cookie, id })).cast<DiscoveryBody>().body.code
      } else if ((op === 'add' || op === 'del') && song && song.provider === 'netease' &&
        song.owner === scope && song.kind === 'songs' && /^[1-9]\d*$/.test(song.id)) {
        const response = await playlistTracks(client, { cookie, pid: id, op, tracks: song.id })
        code = response.cast<DiscoveryBody>().body.code
      }
    }
    if (code !== 200) { throw new Error() }
  }

  async liked(track: Entry): Promise<boolean> {
    const session = await this.account(track)
    const response = await likelist(await this.client(), { cookie: session.credential, uid: session.user.id })
    const body = response.cast<DiscoveryBody>().body
    if (body.code !== 200 || !Array.isArray(body.ids)) { throw new Error() }
    return body.ids.some((id: number) => String(id) === track.id)
  }

  async favorite(track: Entry, wanted: boolean): Promise<void> {
    const session = await this.account(track)
    const response = await like(await this.client(), { cookie: session.credential, id: track.id, like: wanted })
    if (response.cast<DiscoveryBody>().body.code !== 200) { throw new Error() }
  }

  private async client(): Promise<NcmClient> {
    if (!this.pending) {
      const client = new NcmClient()
      this.pending = client.initialize().then(result => {
        if (!result.xeapiKeyReady) { throw new Error() }
        return client
      }).catch(() => {
        this.pending = undefined
        throw new Error()
      })
    }
    return this.pending
  }

  protected async entries(session: Session, query: Query): Promise<RemoteItem[]> {
    const client = await this.client()
    const cookie = session.credential
    if (query.feed === 'mix') {
      const fresh = await personalizedNewsong(client, { cookie, limit: 20 })
      const songs = fresh.cast<NewSongs>().body.result
      if (!Array.isArray(songs)) { throw new Error() }
      const tracks: RemoteItem[] = []
      for (const item of songs) {
        if (item.song) { tracks.push(item.song) }
      }
      return tracks
    }
    if (query.feed) {
      const response = query.feed === 'daily' ? await recommendSongs(client, { cookie, afresh: 0 }) :
        query.feed === 'charts' ? await toplist(client, { cookie }) : await personalized(client, { cookie, limit: 20 })
      const body = response.cast<DiscoveryBody>().body
      const rows = query.feed === 'daily' ? body.data?.dailySongs : query.feed === 'charts' ? body.list : body.result
      if (!rows) { throw new Error() }
      return rows
    }
    if (query.parent) {
      const id = query.parent.id
      if (query.parent.kind === 'albums') {
        return (await album(client, { cookie, id })).cast<Detail>().body.songs ?? []
      }
      if (query.parent.kind === 'artists') {
        return (await artists(client, { cookie, id })).cast<Detail>().body.hotSongs ?? []
      }
      const response = await playlistTrackAll(client, { cookie, id })
        .catch(() => playlistDetail(client, { cookie, id }))
      const list = response.cast<Detail>().body.playlist
      if (!list) { throw new Error() }
      return orderedTracks(list.tracks ?? [], list.trackIds ?? [], async (ids: string) => {
        return (await songDetail(client, { cookie, ids })).cast<Detail>().body.songs ?? []
      })
    }
    if (!query.keyword) {
      const output: RemoteItem[] = []
      const seen = new Set<string>()
      while (true) {
        const response = await userPlaylist(client, { cookie, uid: session.user.id, offset: output.length, limit: 100 })
        const body = response.cast<Playlists>().body
        const page = body.playlist
        if (!Array.isArray(page) || (!page.length && body.more)) { throw new Error() }
        for (const row of page) {
          const id = String(row.id)
          if (seen.has(id)) { throw new Error() }
          seen.add(id)
          row.managed = String(row.userId) === session.user.id && !row.subscribed && row.specialType === 0
          row.protectedList = String(row.userId) === session.user.id && !row.managed
          output.push(row)
        }
        if (body.more === false || (!body.more && page.length < 100)) { return output }
      }
    }
    const type = query.kind === 'songs' ? 1 : query.kind === 'albums' ? 10 : query.kind === 'artists' ? 100 : 1000
    const result = await cloudsearch(client, { cookie, keywords: query.keyword, type, limit: 30, offset: query.offset ?? 0 })
    return select(result.cast<SearchResponse>().body.result ?? {}, query.kind)
  }

  protected async words(session: Session, id: string): Promise<LyricText> {
    const response = await lyricNew(await this.client(), { id, cookie: session.credential })
    const body = response.cast<LyricResponse>().body
    return { normal: body.lrc?.lyric, wordforword: body.yrc?.lyric, translation: body.tlyric?.lyric,
      wordTranslation: body.ytlrc?.lyric, wordTransliteration: body.yromalrc?.lyric,
      transliteration: body.romalrc?.lyric }
  }

  async download(track: Entry, level: string): Promise<string> {
    const session = await this.account(track)
    const result = await songDownloadUrlV1(await this.client(), { cookie: session.credential, id: track.id, level })
    const body = result.cast<DownloadResponse>().body
    const data = body.data
    if (body.code !== 200 || !data?.url || data.freeTrialInfo ||
      (data.code !== undefined && data.code !== 200)) { throw new Error() }
    return data.url
  }

  protected async stream(session: Session, id: string, level: string, report?: (br: number) => void): Promise<string> {
    const result = await songUrlV1(await this.client(), { cookie: session.credential, id, level })
    const data = result.cast<Stream>().body.data?.[0]
    report?.(data?.br ?? 0)
    return data?.url ?? ''
  }
}
