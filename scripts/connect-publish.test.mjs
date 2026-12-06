import assert from 'node:assert/strict'
import { test } from 'node:test'
import { connectVersion, rewriteManifest } from './connect-publish.mjs'

const versions = { '@spree/core': '6.0.7', '@spree/sdk': '6.0.7' }

function sdkManifest(overrides = {}) {
  return {
    name: '@spree/sdk',
    version: '6.0.7',
    license: 'MIT',
    main: './dist/index.cjs',
    scripts: { build: 'tsup', prepublishOnly: 'npm run build', postinstall: 'x' },
    dependencies: { '@spree/core': 'workspace:*', 'left-pad': '^1.0.0' },
    peerDependencies: { typescript: '>=4.7.0', '@spree/core': 'workspace:*' },
    devDependencies: { tsup: '^8.0.0' },
    publishConfig: { registry: 'https://registry.npmjs.org' },
    ...overrides,
  }
}

test('renames the package to the @cnt-ai scope', () => {
  const out = rewriteManifest(sdkManifest(), { versions, patch: 0 })
  assert.equal(out.name, '@cnt-ai/market-sdk')
})

test('converts the version with patch 0 and patch 12', () => {
  assert.equal(connectVersion('6.0.7', 0), '6.0.700')
  assert.equal(connectVersion('6.0.7', 12), '6.0.712')
  assert.equal(rewriteManifest(sdkManifest(), { versions, patch: 12 }).version, '6.0.712')
})

test('rejects prerelease versions and patch values out of range', () => {
  assert.throws(() => connectVersion('6.0.7-rc1', 0))
  assert.throws(() => connectVersion('6.0.7', 100))
  assert.throws(() => connectVersion('6.0.7', 1.5))
})

test('aliases dependencies on published packages to exact @cnt-ai versions', () => {
  const out = rewriteManifest(sdkManifest(), { versions, patch: 3 })
  assert.equal(out.dependencies['@spree/core'], 'npm:@cnt-ai/market-core@6.0.703')
  assert.equal(out.dependencies['left-pad'], '^1.0.0')
})

test('aliases peer dependencies with a caret range and keeps the @spree key', () => {
  const out = rewriteManifest(sdkManifest(), { versions, patch: 0 })
  assert.equal(out.peerDependencies['@spree/core'], 'npm:@cnt-ai/market-core@^6.0.700')
  assert.equal(out.peerDependencies.typescript, '>=4.7.0')
})

test('removes devDependencies and the install-time scripts', () => {
  const out = rewriteManifest(sdkManifest(), { versions, patch: 0 })
  assert.equal('devDependencies' in out, false)
  assert.deepEqual(out.scripts, { build: 'tsup' })
})

test('keeps the license and sets public access', () => {
  const out = rewriteManifest(sdkManifest(), { versions, patch: 0 })
  assert.equal(out.license, 'MIT')
  assert.deepEqual(out.publishConfig, { registry: 'https://registry.npmjs.org', access: 'public' })
})

test('sets our repository, homepage and description', () => {
  const out = rewriteManifest(sdkManifest(), { versions, patch: 0 })
  assert.deepEqual(out.repository, {
    type: 'git',
    url: 'git+https://github.com/cnt-ai-corp/connect-marketplace.git',
    directory: 'packages/sdk',
  })
  assert.equal(out.homepage, 'https://market.cnt.me')
  assert.deepEqual(out.bugs, { url: 'https://market.cnt.me' })
  assert.equal(out.description, 'Connect Market storefront SDK')
})

test('leaves a @spree dependency that is not in the list unchanged', () => {
  const manifest = sdkManifest({
    dependencies: { '@spree/dashboard-sentry': 'workspace:*' },
    peerDependencies: {},
  })
  const out = rewriteManifest(manifest, { versions, patch: 0 })
  assert.equal(out.dependencies['@spree/dashboard-sentry'], 'workspace:*')
})
