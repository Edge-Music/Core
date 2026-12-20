import test from 'node:test'
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'
import { readFileSync } from 'node:fs'

const archive = name => fileURLToPath(new URL('../libs/' + name + '.har', import.meta.url))
const extract = (name, path) => execFileSync('tar', ['-xOf', archive(name), 'package/' + path],
  { maxBuffer: 16 * 1024 * 1024 })

test('SparkUI compatibility packaging preserves bytecode, resource IDs and all translations', () => {
  const config = JSON.parse(readFileSync(new URL('../entry/oh-package.json5', import.meta.url), 'utf8'))
  assert.equal(config.dependencies['@ospark/sparkui'], 'file:../libs/sparkui-compat.har')
  for (const file of ['ets/modules.abc','ResourceTable.txt','LICENSE']) {
    assert.ok(extract('sparkui',file).equals(extract('sparkui-compat',file)),file)
  }
  for (const locale of ['base','zh_CN','en_US']) {
    const path = 'src/main/resources/' + locale + '/element/'
    assert.ok(extract('sparkui', path + 'string.json').equals(extract('sparkui-compat', path + 'spark_strings.json')),locale)
  }
})

test('manifest declares every permission flagged by the ArkTS application checker', () => {
  const manifest = readFileSync(new URL('../entry/src/main/module.json5', import.meta.url), 'utf8')
  for (const name of ['INTERNET','KEEP_BACKGROUND_RUNNING','SYSTEM_FLOAT_WINDOW']) {
    assert.ok(manifest.includes('"ohos.permission.' + name + '"'),name)
  }
})

test('both HAR maps identify real source files from the matching builds',()=>{
  for(const [name,prefix] of [['sparkui','@ospark/sparkui|'],['ncmapi','ncmapi|']]){
    const mapped = name+'-compat'
    assert.ok(extract(name,'ets/modules.abc').equals(extract(mapped,'ets/modules.abc')))
    const entries = Object.entries(JSON.parse(extract(mapped,'ets/sourceMaps.map').toString()))
    assert.ok(entries.some(([key,value])=> key.startsWith(prefix) && value.mappings && value.sources?.length))
  }
})
