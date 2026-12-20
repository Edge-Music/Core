import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

const ark = readFileSync(new URL('../entry/src/main/ets/account/SignIn.ets', import.meta.url), 'utf8')
const { SignIn } = await import('data:text/javascript;base64,' +
  Buffer.from(stripTypeScriptTypes(ark)).toString('base64'))

const turn = () => new Promise(resolve => setImmediate(resolve))
function scenario(t, responses = [], overrides = {}) {
  t.mock.timers.enable({ apis: ['setTimeout', 'Date'], now: 1000 })
  const views = [], saved = [], requests = []
  const provider = {
    async issue() { return { key: 'private-key', url: 'scan-url' } },
    async check(key) {
      requests.push(key)
      const next = responses.shift()
      if (next instanceof Error) throw next
      return next
    },
    async identify(value) {
      assert.equal(value, 'private-token')
      return { id: '3', name: 'Test' }
    },
    ...overrides
  }
  const store = { async save(value) { saved.push(value) } }
  const flow = new SignIn(provider, store, 'https://fixture.invalid', view => views.push(view))
  const tick = async (ms = 3000) => { t.mock.timers.tick(ms); await turn() }
  return { flow, tick, views, saved, requests, store }
}

test('QR success verifies one account, saves once, never publishes secrets and stops polling', async t => {
  const { flow, tick, views, saved, requests } = scenario(t, [
    { status: 0 }, { status: 1 }, { status: 2, credential: 'private-token' }
  ])
  await flow.start()
  await flow.start()
  for (let i = 0; i < 6; i++) await tick()
  assert.deepEqual(views.map(v => v.phase), ['loading', 'waiting', 'waiting', 'confirm', 'verifying', 'saving', 'connected'])
  assert.equal(requests.length, 3)
  assert.equal(saved.length, 1)
  assert.equal(saved[0].credential, 'private-token')
  assert.doesNotMatch(JSON.stringify(views), /private-/)
})

test('manual token bypasses QR and rejects header line breaks before verification', async t => {
  const { flow, saved, views } = scenario(t)
  await flow.start('private-token\r\nHeader:value')
  assert.equal(saved.length, 0)
  assert.deepEqual(views, [{ phase: 'failed' }])
})

test('manual token is trimmed and verified before saving', async t => {
  const { flow, saved, requests, views } = scenario(t)
  await flow.start(' private-token ')
  assert.equal(requests.length, 0)
  assert.equal(saved[0].user.id, '3')
  assert.equal(views.at(-1).phase, 'connected')
})

test('cancel discards a late QR response and prevents concurrent poll requests', async t => {
  const pending = Promise.withResolvers()
  const { flow, tick, saved, requests, views } = scenario(t, [pending.promise])
  await flow.start()
  await tick()
  await tick(15000)
  assert.equal(requests.length, 1)
  flow.cancel()
  pending.resolve({ status: 2, credential: 'private-token' })
  await turn()
  assert.equal(saved.length, 0)
  assert.equal(views.at(-1).phase, 'waiting')
})

test('cancel during identity verification prevents any write', async t => {
  const pending = Promise.withResolvers()
  const { flow, saved, views } = scenario(t, [], { identify: () => pending.promise })
  const request = flow.start('private-token')
  flow.cancel()
  pending.resolve({ id: '7', name: 'Ignored' })
  await request
  assert.equal(saved.length, 0)
  assert.equal(views.at(-1).phase, 'verifying')
})

test('transient failure retries, expired codes stop', async t => {
  const { flow, tick, requests, views } = scenario(t, [new Error(), { status: -1 }])
  await flow.start()
  await tick()
  assert.equal(views.at(-1).phase, 'retry')
  await tick()
  await tick()
  assert.equal(views.at(-1).phase, 'expired')
  assert.equal(requests.length, 2)
})

test('deadline prevents endless polling if the network stays offline', async t => {
  const { flow, tick, requests, views } = scenario(t)
  await flow.start()
  await tick(181000)
  assert.equal(requests.length, 0)
  assert.equal(views.at(-1).phase, 'expired')
})

test('a failed asset write is never shown as a successful sign-in', async t => {
  const { flow, store, views } = scenario(t)
  store.save = async () => { throw new Error('private-token') }
  await flow.start('private-token')
  assert.equal(views.at(-1).phase, 'storage')
  assert.doesNotMatch(JSON.stringify(views), /private-/)
})
