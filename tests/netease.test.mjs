import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes as strip } from 'node:module'

const source = readFileSync(new URL('../entry/src/main/ets/account/NetEase.ets', import.meta.url), 'utf8')
  .replace(/^import .*$/gm, '')
class FakeCookie extends Map {
  static parse(value) {
    return new FakeCookie(value.split(';').map(part => part.trim().split('=')))
  }
  toRawString() { return Array.from(this).map(pair => pair.join('=')).join('; ') }
}
function create(code, cookies = '', profile = undefined) {
  const sdk = {
    NcmClient: class { async initialize() { return { xeapiKeyReady: true } } },
    Cookie: FakeCookie,
    loginQrKey: async () => ({ body: { unikey: 'abc&test' } }),
    loginQrCheck: async () => ({ body: { code }, cookieString: () => cookies }),
    userAccount: async () => ({ cast: () => ({ body: { profile } }) })
  }
  return Function(...Object.keys(sdk), strip(source).replace('export ', '') +
    '\nreturn new NetEase()')(...Object.values(sdk))
}

test('NetEase QR URLs are encoded; waiting, scanned and expired never return a cookie', async () => {
  const challenge = await create(801).issue()
  assert.equal(challenge.url, 'https://music.163.com/login?codekey=abc%26test')
  for (const code of [800, 801, 802]) {
    assert.deepEqual(await create(code, 'MUSIC_U=ignored').check(challenge.key), { status: code - 801 })
  }
})

test('authorization requires a user session and ignores unrelated cookie attributes', async () => {
  assert.equal((await create(803, 'MUSIC_A=anon').check('key')).credential, '')
  const account = create(803, 'MUSIC_U=sample; Path=/; __csrf=fixture; unused=skip', { userId: 3, nickname: 'Test' })
  const result = await account.check('key')
  assert.equal(result.credential, 'MUSIC_U=sample; __csrf=fixture')
  assert.deepEqual(await account.identify(result.credential), { id: '3', name: 'Test' })
})

test('HTTP success with empty profile is not an authenticated account', async () => {
  await assert.rejects(create(803).identify('sample'))
  await assert.rejects(create(803, '', { userId: 0, nickname: 'Guest' }).identify('sample'))
})

test('NetEase accepts an HTTPS avatar without persisting a signed query string',async()=>{
  for (const avatarUrl of ['https://p1.music.126.net/me.jpg','file:///data/private','https://test.invalid/a?token=secret']){
    const user=await create(803,'',{userId:7,nickname:'Test',avatarUrl}).identify('sample')
    assert.equal(user.avatar,avatarUrl.endsWith('.jpg')?avatarUrl:undefined)
  }
})
