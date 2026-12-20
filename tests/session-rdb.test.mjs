import test from 'node:test'
import assert from 'node:assert/strict'
import { DatabaseSync } from 'node:sqlite'
import { stripTypeScriptTypes } from 'node:module'
import { readFileSync } from 'node:fs'
import { randomUUID } from 'node:crypto'

const src = readFileSync(new URL('../entry/src/main/ets/account/DeviceSession.ets', import.meta.url), 'utf8')
  .replace(/^import .*$/gm, '').replace('export ', '')

test('RDB login isolates sources, round-trips long credentials and preserves the prior row on failure', async () => {
  const db = new DatabaseSync(':memory:')
  let opened = 0, closed = 0
  const relationalStore = {
    SecurityLevel: {S3: 3},
    async getRdbStore(context, config) {
      assert.equal(config.encrypt,true)
      assert.equal(config.securityLevel,3)
      if (++opened === 1) throw Error('temporarily locked')
      return {
        async executeSql(sql, args = []) { db.prepare(sql).run(...args) },
        async querySql(sql, args) {
          const row = db.prepare(sql).get(...args)
          return {goToFirstRow:()=>!!row,getString:()=>row.payload,close:()=>closed++}
        }
      }
    }
  }
  const Session = Function('relationalStore','util',stripTypeScriptTypes(src)+'\nreturn DeviceSession')(
    relationalStore,{generateRandomUUID:randomUUID})
  Session.attach({getApplicationContext:()=>({})})
  const local = new Session('netease'), other = new Session("omsp' OR 1=1 --")
  await assert.rejects(local.read())
  const login = {user:{id:'1',name:'听歌'},endpoint:'',credential:"test=';".repeat(3000)}
  await Promise.all([local.save(login),other.save({...login,credential:'other'})])
  assert.equal(opened,2)
  const one = await new Session('netease').read()
  assert.equal(one.credential,login.credential)
  assert.equal((await other.read()).credential,'other')
  db.exec("CREATE TRIGGER stop BEFORE INSERT ON sessions BEGIN SELECT RAISE(ABORT,'storage'); END")
  await assert.rejects(local.save(login))
  assert.deepEqual(await local.read(),one)
  db.exec('DROP TRIGGER stop')
  await local.save(login)
  assert.notEqual((await local.read()).scope,one.scope)
  await local.clear()
  assert.equal(await local.read(),undefined)
  assert.equal((await other.read()).credential,'other')
  assert.equal(closed,6)
  db.close()
  const backup = readFileSync(new URL('../entry/src/main/resources/base/profile/backup_config.json', import.meta.url),'utf8')
  assert.doesNotMatch(backup,/music_sessions|\/database/)
})
