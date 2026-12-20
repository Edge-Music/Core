import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

const load = name => stripTypeScriptTypes(readFileSync(
  new URL('../entry/src/main/ets/music/' + name + '.ets', import.meta.url), 'utf8')
  .replace(/^import [^;]*? from '[^']+'\r?$/gm, '')).replaceAll('export ', '')

const production = load('Mapping') + '\n' + load('Libraries')
function setup(sdk, session) {
  class DeviceSession { async read() { return session } }
  class NcmClient { async initialize() { return { xeapiKeyReady: true } } }
  return Function('DeviceSession', 'NcmClient', ...Object.keys(sdk), production +
    '\nreturn { OmspLibrary, NetEaseLibrary }')(DeviceSession, NcmClient, ...Object.values(sdk))
}
const account = { user: { id: '42' }, credential: 'token-test', endpoint: 'https://service.invalid/prefix' }
const body = data => ({ cast() { return { body: data } } })

test('OMSP catalog keeps credentials at the request boundary and resolves the stream on demand', async () => {
  const requests = []
  class Omsp {
    constructor(url) { assert.equal(url, account.endpoint) }
    async get(path, token, query) {
      requests.push({ path, token, query })
      if (path === '/search') return { playlists: [{ id: 'abc', name: 'Mix' }] }
      if (path === '/playlist/detail') return { songs: [{ id: 72, name: 'Track' }] }
      if (path === '/song/detail') return { meta: { url: 'https://service.invalid/file' } }
    }
  }
  const { OmspLibrary } = setup({ Omsp }, account)
  const source = new OmspLibrary()
  const [parent] = await source.read({ kind: 'playlists', keyword: 'a&b' })
  const [track] = await source.read({ kind: 'songs', keyword: '', parent })
  assert.equal(requests.length, 2)
  assert.doesNotMatch(JSON.stringify(track), /token-test|service.invalid/)
  assert.equal(await source.resolve(track), 'https://service.invalid/file')
  assert.deepEqual(requests.at(-1).query, { id: '72', uid: '42', br: '320000' })
  assert.ok(requests.every(item => item.token === account.credential))
})

test('a signed-out or replaced account cannot resolve tracks from the previous identity', async () => {
  const track = { id: '12', owner: '42', provider: 'netease' }
  for (const session of [undefined, { user: { id: '43' } }]) {
    const { NetEaseLibrary } = setup({ songUrlV1: async () => body({ data: [{ url: 'should-not-play' }] }) }, session)
    const library = new NetEaseLibrary()
    await assert.rejects(library.resolve(track))
  }
})

test('NetEase selects the requested search category and reads saved account playlists', async () => {
  const calls = []
  const { NetEaseLibrary } = setup({
    cloudsearch: async (_, args) => { calls.push(args); return body({ result: {} }) },
    userPlaylist: async (_, args) => { calls.push(args); return body({ playlist: [{ id: 91, name: 'Mix' }] }) }
  }, account)
  const service = new NetEaseLibrary()
  for (const kind of ['songs', 'albums', 'artists', 'playlists']) await service.read({ keyword: '星', kind })
  assert.deepEqual(calls.map(c => c.type), [1, 10, 100, 1000])
  const [playlist] = await service.read({ keyword: '', kind: 'playlists' })
  assert.equal(playlist.id, '91')
  assert.equal(calls.at(-1).uid, '42')
  assert.ok(calls.every(c => c.cookie === account.credential))
})

test('NetEase playlist fallback and missing detail batch still preserve track order', async () => {
  const { NetEaseLibrary } = setup({
    playlistTrackAll: async () => { throw new Error('unavailable') },
    playlistDetail: async () => body({ playlist: { trackIds: [{ id: 9 }, { id: 7 }], tracks: [{ id: 7, name: 'B' }] } }),
    songDetail: async (_, args) => {
      assert.equal(args.ids, '9')
      return body({ songs: [{ id: 9, name: 'A' }] })
    }
  }, account)
  const parent = { kind: 'playlists', id: 'abc', provider: 'netease', owner: '42' }
  const rows = await new NetEaseLibrary().read({ keyword: '', kind: 'songs', parent })
  assert.deepEqual(rows.map(item => item.title), ['A', 'B'])
})


test('different OMSP endpoints sharing a numeric UID cannot replay each other’s saved items', async () => {
  let sent = false
  class Omsp { async get() { sent = true } }
  const { OmspLibrary } = setup({ Omsp }, { ...account, scope: 'second-session' })
  const old = { provider: 'omsp', owner: 'first-session', id: 'id' }
  const service = new OmspLibrary()
  await assert.rejects(service.resolve(old))
  await assert.rejects(service.lyrics(old))
  await assert.rejects(service.read({ parent: old }))
  assert.equal(sent, false)
})

test('OMSP reuses the song response for lyrics without resolving another URL', async () => {
  let calls = 0
  class Omsp {
    async get() {
      calls++
      return { meta: { url: 'https://example.invalid/audio', lyric: { normal: '[00:00.00]Test' } } }
    }
  }
  const { OmspLibrary } = setup({ Omsp }, account)
  const service = new OmspLibrary()
  const track = { provider: 'omsp', owner: '42', id: '11' }
  await service.resolve(track)
  assert.equal((await service.lyrics(track)).normal, '[00:00.00]Test')
  assert.equal(calls, 1)
  await assert.rejects(service.lyrics({ ...track, id: '12' }))
})

test('NetEase discovery unwraps daily, new releases, playlists and charts independently', async () => {
  const mock = (payload) => async (_, query) => {
    assert.equal(query.cookie, account.credential)
    return body(payload)
  }
  const track = { id: 12, name: 'song' }
  const { NetEaseLibrary } = setup({
    recommendSongs: mock({ data: { dailySongs: [track] } }),
    personalizedNewsong: mock({ result: [{ song: { ...track, id: 13 } }] }),
    personalized: mock({ result: [{ ...track, id: 14 }] }),
    toplist: mock({ list: [{ ...track, id: 15 }] })
  }, account)
  const source = new NetEaseLibrary()
  for (const [feed, id] of Object.entries({ daily: '12', mix: '13', picks: '14', charts: '15' })) {
    const rows = await source.read({ kind: Number(id) < 14 ? 'songs' : 'playlists', keyword: '', feed })
    assert.equal(rows[0].id, id)
    assert.equal(rows[0].owner, '42')
  }
})

test('NetEase red heart writes use the requested boolean and reject wrong sessions or failure codes', async () => {
  let calls = 0
  const { NetEaseLibrary } = setup({
    likelist: async () => body({ code: 200, ids: [123, 456] }),
    like: async (_, q) => {
      calls++
      assert.equal(q.cookie, account.credential)
      assert.equal(q.id, '123')
      return body({ code: q.like === false ? 200 : 403 })
    }
  }, account)
  const track = { kind: 'songs', provider: 'netease', owner: '42', id: '123' }
  const source = new NetEaseLibrary()
  assert.equal(await source.liked(track), true)
  await source.favorite(track, false)
  await assert.rejects(source.favorite(track, true))
  await assert.rejects(source.favorite({ ...track, owner: 'different' }, false))
  assert.equal(calls, 2)
})

test('OMSP discovery distinguishes daily_songs, recommendations and chart lists', async () => {
  const requests = []
  class Omsp {
    async get(path, token, query) {
      assert.equal(token, account.credential)
      requests.push(path)
      if (path === '/playlist/detail') {
        assert.equal(query.id, 'daily_songs')
        return { songs: [{ id: 'd', name: 'Today' }] }
      }
      if (path === '/song/detail') return { meta: { isFavorite: false } }
      return []
    }
  }
  const { OmspLibrary } = setup({ Omsp }, account)
  const source = new OmspLibrary()
  const [track] = await source.read({ kind: 'songs', feed: 'daily', keyword: '' })
  assert.equal(await source.liked(track), false)
  for (const feed of ['picks', 'mix', 'charts']) {
    await source.read({ kind: feed === 'mix' ? 'songs' : 'playlists', feed, keyword: '' })
  }
  assert.deepEqual(requests, ['/playlist/detail', '/song/detail', '/playlist/recommend', '/song/recommend', '/playlist/toplist'])
})

test('NetEase playback and authorized downloads use independent quality levels and reject previews', async () => {
  const calls = []
  let data = { code: 200, url: 'https://cdn.invalid/save' }
  const { NetEaseLibrary } = setup({
    songUrlV1: async (_, q) => { calls.push(q.level); return body({ data: [{ br: 128000, url: 'https://cdn.invalid/play' }] }) },
    songDownloadUrlV1: async (_, q) => { calls.push(q.level); return body({ code: 200, data }) }
  }, account)
  const track = { id: '4', kind: 'songs', owner: '42', provider: 'netease' }
  const source = new NetEaseLibrary()
  let bitrate
  assert.equal(await source.resolve(track, 'higher', v => { bitrate = v }), 'https://cdn.invalid/play')
  assert.equal(bitrate, 128000)
  assert.equal(await source.download(track, 'hires'), 'https://cdn.invalid/save')
  assert.deepEqual(calls, ['higher', 'hires'])
  data = { code: 403, url: 'https://cdn.invalid/denied' }
  await assert.rejects(source.download(track, 'lossless'))
  data = { code: 200, url: 'https://cdn.invalid/preview', freeTrialInfo: { end: 10 } }
  await assert.rejects(source.download(track, 'exhigh'))
  await assert.rejects(source.download({ ...track, owner: 'expired' }, 'lossless'))
})

test('OMSP download does not replace current lyrics or report a requested rate as measured bitrate', async () => {
  const rates = []
  class Omsp {
    async get(path, token, q) {
      rates.push(q.br)
      return { meta: { url: 'https://cdn.invalid/' + q.id, lyric: { normal: q.id }, bitrate: 192000 } }
    }
  }
  const { OmspLibrary } = setup({ Omsp }, account)
  const source = new OmspLibrary()
  const track = { id: 'playing', kind: 'songs', owner: '42', provider: 'omsp' }
  const measured = []
  await source.resolve(track, 'lossless', v => measured.push(v))
  for (const level of ['standard','higher','exhigh','lossless','hires']) {
    await source.download({ ...track, id: 'download' }, level)
  }
  assert.deepEqual(rates, ['999000','128000','192000','320000','999000','999000'])
  assert.deepEqual(measured, [192000])
  assert.equal((await source.lyrics(track)).normal, 'playing')
})


test('NetEase likes hydrate complete ordered batches and reject partial or changing snapshots', async () => {
  const ids = Array.from({ length: 405 }, (_,i) => i + 1)
  let calls = 0, missing = false, change = false
  const { NetEaseLibrary } = setup({
    likelist: async () => body({ code: 200, ids: change && calls > 3 ? [] : ids }),
    songDetail: async (_, q) => {
      calls++
      return body({ songs: missing ? [] : q.ids.split(',').reverse().map(id => ({id,name:'Track'})) })
    }
  }, account)
  const api = new NetEaseLibrary()
  assert.deepEqual((await api.hearts('42')).map(t=>Number(t.id)), ids)
  assert.equal(calls,3)
  change = true
  await assert.rejects(api.hearts('42'))
  change = false
  missing = true
  await assert.rejects(api.hearts('42'))
  await assert.rejects(api.hearts('stale'))
})

test('NetEase pages personal playlists, limits writes by ownership, validates response codes', async () => {
  const ops = []
  const write = async (_,q) => { ops.push(q); return body({code: q.name === 'bad' ? 400 : 200}) }
  const { NetEaseLibrary } = setup({
    userPlaylist: async (_,q) => body({ more: !q.offset, playlist: [{ id: q.offset+1, name:'A', specialType:0,
      userId: q.offset ? 8 : 42, subscribed: !!q.offset }] }),
    playlistCreate:write, playlistNameUpdate:write, playlistDelete:write, playlistSubscribe:write, playlistTracks:write
  }, account)
  const api = new NetEaseLibrary()
  const [mine,other] = await api.read({keyword:'',kind:'playlists'})
  const song = { ...mine, kind:'songs', id:'99' }
  await api.change('42','create',undefined,' New ')
  await api.change('42','rename',mine,'Updated')
  await api.change('42','add',mine,'',song)
  await api.change('42','del',mine,'',song)
  await api.change('42','unfollow',other)
  await api.change('42','follow',other)
  await api.change('42','delete',mine)
  assert.deepEqual(ops.map(v=>v.name ?? v.op ?? v.t ?? v.id), ['New','Updated','add','del',0,1,'1'])
  await assert.rejects(api.change('42','delete',other))
  await assert.rejects(api.change('42','add',mine,'',{...song,owner:'elsewhere'}))
  await assert.rejects(api.change('old','delete',mine))
  assert.equal(ops.length,7)
  await assert.rejects(api.change('42','rename',mine,'bad'))
})

test('NetEase paginates by offset and OMSP expands its documented limit',async()=>{
  const requests=[]
  class Omsp {
    async get(path,token,params) {requests.push(params);return {songs:[]}}
  }
  const {NetEaseLibrary,OmspLibrary}=setup({Omsp,cloudsearch:async(_,params)=>{
    requests.push(params);return body({result:{songs:[]}})
  }},account)
  const page={keyword:'云',kind:'songs',offset:60}
  await new NetEaseLibrary().read(page)
  await new OmspLibrary('other').read(page)
  assert.equal(requests[0].offset,60)
  assert.equal(requests[0].limit,30)
  assert.deepEqual(requests[1],{keywords:'云',limit:'90'})
})
