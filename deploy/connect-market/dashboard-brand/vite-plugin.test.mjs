import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import path from 'node:path'
import { test } from 'node:test'
import { fileURLToPath } from 'node:url'
import { SOURCE_SWAPS } from './source-swaps.mjs'
import { statusText } from './status-words.mjs'
import { connectMarketBrand } from './vite-plugin.mjs'

const here = path.dirname(fileURLToPath(import.meta.url))
const repo = path.resolve(here, '../../..')
const ctx = {
  error(message) {
    throw new Error(message)
  },
}

function realFile(relative) {
  const id = path.join(repo, relative)
  return { id, code: readFileSync(id, 'utf8') }
}

function transform(plugin, code, id) {
  return plugin.transform.call(ctx, code, id)
}

test('core i18n.ts starts in Russian and keeps English as the fallback', () => {
  const { id, code } = realFile('packages/dashboard-core/src/lib/i18n.ts')
  const out = transform(connectMarketBrand(), code, id).code
  assert.match(out, /return storedLocale\(\) \|\| 'ru'/)
  assert.match(out, /if \(current !== 'ru'\) reloadSoon\(\)/)
  assert.match(out, /isUiLocale\(stored\) \? stored : 'ru'/)
  assert.match(out, /fallbackLng: 'en'/)
})

test('the same core file is matched through the published package path', () => {
  const { code } = realFile('packages/dashboard-core/src/lib/i18n.ts')
  const id = '/app/node_modules/@spree/dashboard-core/src/lib/i18n.ts'
  assert.match(transform(connectMarketBrand(), code, id).code, /storedLocale\(\) \|\| 'ru'/)
})

test('the two account dialogs fall back to Russian', () => {
  for (const relative of [
    'packages/seller-dashboard/src/components/account-dialog.tsx',
    'packages/dashboard/src/components/spree/profile-dialog.tsx',
  ]) {
    const { id, code } = realFile(relative)
    const out = transform(connectMarketBrand(), code, id).code
    assert.match(out, /\? active : 'ru'/, relative)
    assert.doesNotMatch(out, /\? active : 'en'/, relative)
  }
})

test('a changed upstream file stops the build and names the file', () => {
  const id = '/app/packages/dashboard/src/components/spree/profile-dialog.tsx'
  assert.throws(
    () => transform(connectMarketBrand(), 'const active = 1', id),
    /once in .*profile-dialog\.tsx, found 0/,
  )
})

test('a core file without the swapped code stops the build', () => {
  const id = '/app/packages/dashboard-core/src/lib/i18n.ts'
  assert.throws(() => transform(connectMarketBrand(), 'export {}', id), /i18n\.ts/)
})

test('a missing core transform stops the build at buildEnd', () => {
  const buildEnd = (plugin) => plugin.buildEnd.call(ctx)
  assert.throws(() => buildEnd(connectMarketBrand()), /never transformed/)

  const plugin = connectMarketBrand()
  const { id, code } = realFile('packages/dashboard-core/src/lib/i18n.ts')
  transform(plugin, code, id)
  assert.doesNotThrow(() => buildEnd(plugin))
})

test('bare toLocaleString and toLocaleDateString follow the page language', () => {
  const id = '/app/packages/dashboard-ui/src/ui/chart.tsx'
  const code = 'a.toLocaleString(); b.toLocaleDateString(); c.toLocaleTimeString()'
  const out = transform(connectMarketBrand(), code, id).code
  assert.equal(
    out,
    'a.toLocaleString(document.documentElement.lang || undefined); ' +
      'b.toLocaleDateString(document.documentElement.lang || undefined); ' +
      'c.toLocaleTimeString()',
  )
})

test('calls that already pass arguments are untouched', () => {
  const id = '/app/packages/dashboard/src/tables/price-lists.tsx'
  const code = "a.toLocaleString('de-DE'); b.toLocaleDateString(locale, { year: 'numeric' })"
  assert.equal(transform(connectMarketBrand(), code, id), null)
})

const real = (suffix) => realFile(`packages${suffix}`)

test('every swap applies to the upstream file as it is now', () => {
  for (const { suffix, pieces } of SOURCE_SWAPS) {
    const { id, code } = real(suffix)
    const out = transform(connectMarketBrand(), code, id).code
    for (const [, to] of pieces) assert.ok(out.includes(to), `${suffix}: ${to}`)
  }
})

test('a missing or repeated piece stops the build and names the file', () => {
  for (const { suffix, pieces } of SOURCE_SWAPS) {
    const { id, code } = real(suffix)
    for (const [from] of pieces) {
      const file = suffix.split('/').pop()
      const missing = code.replace(from, () => '')
      assert.throws(
        () => transform(connectMarketBrand(), missing, id),
        (error) => error.message.includes(file) && error.message.includes('found 0'),
      )
      assert.throws(
        () => transform(connectMarketBrand(), `${code}\n${from}`, id),
        (error) => error.message.includes(file) && error.message.includes('found 2'),
      )
    }
  }
})

test('a build stops when a file to change never came through', () => {
  // The staff panel: its own files and the shared ones must be seen, the seller's must not.
  const staff = SOURCE_SWAPS.filter(({ suffix }) => !suffix.startsWith('/seller-dashboard/'))
  const build = (files) => {
    const plugin = connectMarketBrand()
    plugin.configResolved({ command: 'build' })
    for (const { suffix } of files) {
      const { id, code } = real(suffix)
      transform(plugin, code, id)
    }
    plugin.buildEnd.call(ctx)
  }

  assert.doesNotThrow(() => build(staff))
  const renamed = '/dashboard/src/tables/customers.tsx'
  assert.throws(() => build(staff.filter(({ suffix }) => suffix !== renamed)), /customers\.tsx/)
})

test('status words are Russian only, with just the first letter in upper case', () => {
  assert.equal(statusText('ru', 'balance_due'), 'Ожидает оплаты')
  assert.equal(statusText('ru', 'default', 'по умолчанию'), 'По умолчанию')
  assert.equal(statusText('ru', 'no_such_code'), undefined)
  assert.equal(statusText('ru', 'constructor'), undefined)
  assert.equal(statusText('en', 'approved'), undefined)
})

test('files outside the UI source folders are left alone', () => {
  const id = '/app/packages/core/src/money.ts'
  const code = "a.toLocaleString(); return 'en'"
  assert.equal(transform(connectMarketBrand(), code, id), null)
})
