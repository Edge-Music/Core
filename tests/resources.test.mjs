import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync, readdirSync } from 'node:fs'

const main = new URL('../entry/src/main/', import.meta.url)
const files = readdirSync(new URL('ets/', main), { recursive: true }).filter(name => name.endsWith('.ets'))
const source = file => readFileSync(new URL(file, main), 'utf8')

function keys(locale, type) {
  const rows = JSON.parse(source('resources/' + locale + '/element/' + type + '.json'))[type]
  const names = rows.map(row => row.name)
  assert.equal(new Set(names).size, names.length, locale + ' duplicate resource')
  for (const row of rows) assert.ok(row.value.trim(), row.name)
  return names.sort()
}

test('base, zh_CN and en_US expose identical non-empty strings', () => {
  for (const locale of ['zh_CN', 'en_US']) assert.deepEqual(keys(locale, 'string'), keys('base', 'string'))
})

test('every application color has a dark variant', () => {
  assert.deepEqual(keys('dark', 'color'), keys('base', 'color'))
})

test('UI uses resource references and SparkUI theme tokens', () => {
  const strings = keys('base', 'string')
  const colors = keys('base', 'color')
  for (const file of files) {
    const code = source('ets/' + file.replaceAll('\\', '/')).replace(/^\s*\/\/.*$/gm, '')
    assert.doesNotMatch(code, /['"](?:#[\da-f]{3,8}\b|rgba?\()/i, file)
    assert.doesNotMatch(code, /(?:\bText|\bButton|\.accessibilityText)\(\s*['"\x60]|(?:text|placeholder|title):\s*['"\x60]/, file)
    for (const [, category, key] of code.matchAll(/app\.(string|color)\.(\w+)/g)) {
      assert.ok((category === 'string' ? strings : colors).includes(key), file + ' ' + key)
    }
  }
})

test('SparkUI page callbacks keep their owning component when the transition calls them', () => {
  for (const file of files) {
    const code = source('ets/' + file.replaceAll('\\', '/'))
    for (const [,method] of code.matchAll(/\bpageBuilder:\s*this\.(\w+)/g)) {
      assert.match(code, new RegExp('@LocalBuilder\\s+' + method + '\\s*\\('),
        file + ' pageBuilder must retain the page instance')
    }
  }
})
