import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

// Exercise the production request builder, substituting only HarmonyOS networking and URL APIs.
const source = readFileSync(new URL('../entry/src/main/ets/account/Omsp.ets', import.meta.url), 'utf8')
  .replace(/^import .*$/gm, '')
const calls = []
const responses = []
const rcp = {
  Request: class {
    constructor(address, method, headers) { Object.assign(this, { address, method, headers }) }
  },
  createSession(options) {
    const session = { options, closed: false }
    calls.push(session)
    return {
      async fetch(request) {
        session.request = request
        const next = responses.shift()
        if (next instanceof Error) throw next
        return { statusCode: next.http ?? 200, toJSON: () => next }
      },
      close() { session.closed = true }
    }
  }
}
const { Omsp, endpointValid } = Function('url', 'rcp',
  stripTypeScriptTypes(source).replaceAll('export ', '') + '\nreturn { Omsp, endpointValid }')({ URL }, rcp)

test('OMSP QR endpoints preserve prefix and parameters, and only authentication receives a token', async () => {
  responses.push({ code: 0, data: { unikey: 'a/b&c=d' } }, { code: 0, data: { qrurl: 'qr:sample' } },
    { code: 0, data: { status: 2, cookie: 'example' } }, { code: 0, data: { id: 1, name: 'Test' } })
  const service = new Omsp('https://server.invalid/api/?tenant=sample%20name')
  const challenge = await service.issue()
  assert.equal(challenge.url, 'qr:sample')
  const result = await service.check(challenge.key)
  assert.deepEqual(await service.identify(result.credential), { id: '1', name: 'Test' })
  assert.deepEqual(calls.map(c => c.request.address), [
    'https://server.invalid/api/connect/qr/key?tenant=sample%20name',
    'https://server.invalid/api/connect/qr/create?tenant=sample%20name&key=a%2Fb%26c%3Dd',
    'https://server.invalid/api/connect/qr/check?tenant=sample%20name&key=a%2Fb%26c%3Dd',
    'https://server.invalid/api/connect/status?tenant=sample%20name'
  ])
  assert.deepEqual(calls.map(c => c.request.headers.Token), [undefined, undefined, undefined, 'example'])
  for (const call of calls) {
    assert.equal(call.options.requestConfiguration.transfer.autoRedirect, false)
    assert.ok(call.closed)
  }
})

test('OMSP validates the response envelope and closes sessions on all errors', async () => {
  const service = new Omsp('https://server.invalid')
  for (const response of [{ http: 302 }, { code: -1 }, { code: 0, data: null },
    { code: 0, data: { name: 'no id' } }, new Error('network')]) {
    responses.push(response)
    await assert.rejects(service.identify('synthetic-token'))
    assert.ok(calls.at(-1).closed)
  }
})

test('credential submission requires HTTPS without URL credentials or fragments', () => {
  for (const url of ['http://example.invalid', 'https://user:secret@example.invalid',
    'https://server.invalid/#fragment', 'https://invalid name', 'file:///tmp/music', '']) {
    assert.equal(endpointValid(url), false)
  }
})

test('OMSP favorites require authenticated PUT and matching state and song id', async () => {
  const service = new Omsp('https://music.invalid/api?tenant=1')
  const id = '7&like=true'
  responses.push({ code: 0, data: { id, like: false } }, { code: 0, data: { id, like: true } },
    { code: 0, data: { id: 8, like: false } })
  await service.favorite('credential', id, false)
  const call = calls.at(-1)
  assert.equal(call.request.method, 'PUT')
  assert.equal(call.request.address, 'https://music.invalid/api/song/like?tenant=1&id=7%26like%3Dtrue&like=false')
  assert.equal(call.request.headers.Token, 'credential')
  assert.equal(call.closed, true)
  await assert.rejects(service.favorite('credential', id, false))
  await assert.rejects(service.favorite('credential', id, false))
  await assert.rejects(service.get('/song/like', 'credential', {}))
})

test('OMSP optional avatars reject URLs with credentials or non-HTTPS schemes',async()=>{
  const service=new Omsp('https://test.invalid/')
  for(const avatar of ['https://test.invalid/a.jpg','http://test.invalid/b','https://u:p@test.invalid/b','https://test.invalid/a?token=secret']){
    responses.push({code:0,data:{id:1,name:'Test',avatar}})
    assert.equal((await service.identify('test')).avatar,avatar.endsWith('.jpg')?avatar:undefined)
  }
})

test('OMSP accepts inline QR images but never loads arbitrary image URLs',async()=>{
  const server=new Omsp('https://server.invalid')
  for(const qrimg of ['data:image/png;base64,iVBORw==','file:///private','data:image/svg+xml;base64,YQ==','https://elsewhere.invalid']){
    responses.push({code:0,data:{unikey:'abc'}},{code:0,data:{qrimg}})
    if(qrimg.startsWith('data:image/png')) assert.equal((await server.issue()).url,qrimg)
    else await assert.rejects(server.issue())
  }
})
