// Builds the Connect Market npm packages, rewrites their manifests for the
// @cnt-ai scope and publishes them. Source stays @spree/*; only the packed
// package.json changes, so upstream merges never conflict with this script.
//
//   node scripts/connect-publish.mjs --pack-only [--out <dir>]   build, pack and rewrite into <dir>
//   node scripts/connect-publish.mjs --publish                   the same, then npm publish each
//
// CONNECT_PATCH (0 to 99, default 0) sets the last number of our version:
// upstream 6.0.7 becomes 6.0.700 with 0 and 6.0.712 with 12.
import { execFileSync } from 'node:child_process'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')

// Dependencies first: npm needs each dependency on the registry before its dependents install.
export const PACKAGES = ['core', 'sdk', 'admin-sdk', 'seller-sdk']

const PURPOSE = {
  core: 'shared utilities',
  sdk: 'storefront SDK',
  'admin-sdk': 'admin API SDK',
  'seller-sdk': 'seller API SDK',
  'dashboard-ui': 'dashboard UI kit',
  'dashboard-core': 'dashboard framework',
  dashboard: 'admin dashboard',
  'seller-dashboard': 'seller panel',
  'dashboard-sentry': 'dashboard Sentry integration',
}

const SPREE_SCOPE = '@spree/'
// Our repository holds many packages, so every published name carries market-.
const PUBLISHED_PREFIX = '@cnt-ai/market-'
const REPOSITORY = 'git+https://github.com/cnt-ai-corp/connect-marketplace.git'
const HOMEPAGE = 'https://market.cnt.me'
const DROPPED_SCRIPTS = ['prepack', 'prepublishOnly', 'prepare', 'postinstall']
// Packages without their own LICENSE file get the MIT notice the sibling
// packages ship; pnpm pack would otherwise add the repository's BSD-3 file.
const MIT_LICENSE = 'packages/sdk/LICENSE'

function folderOf(name) {
  if (!name.startsWith(SPREE_SCOPE)) throw new Error(`Not a Spree package name: ${name}`)
  return name.slice(SPREE_SCOPE.length)
}

export function connectVersion(upstream, patch) {
  const match = /^(\d+)\.(\d+)\.(\d+)$/.exec(upstream)
  if (!match) throw new Error(`Expected a plain X.Y.Z version, got ${upstream}`)
  if (!Number.isInteger(patch) || patch < 0 || patch > 99) {
    throw new Error(`CONNECT_PATCH must be an integer from 0 to 99, got ${patch}`)
  }
  const [, major, minor, release] = match
  return `${major}.${minor}.${Number(release) * 100 + patch}`
}

// `versions` maps each published @spree name to its upstream version. Dependencies
// on names missing from it are left alone.
function alias(name, versions, patch, range) {
  const folder = folderOf(name)
  return `npm:${PUBLISHED_PREFIX}${folder}@${range}${connectVersion(versions[name], patch)}`
}

export function rewriteManifest(manifest, { versions, patch }) {
  const folder = folderOf(manifest.name)
  if (!PURPOSE[folder]) throw new Error(`No description for ${manifest.name}`)
  const out = structuredClone(manifest)

  out.name = `${PUBLISHED_PREFIX}${folder}`
  out.version = connectVersion(manifest.version, patch)

  for (const field of ['dependencies', 'optionalDependencies']) {
    for (const name of Object.keys(out[field] ?? {})) {
      if (Object.hasOwn(versions, name)) out[field][name] = alias(name, versions, patch, '')
    }
  }
  // Peers keep their @spree name. npm resolves the alias for the consumer's install.
  for (const name of Object.keys(out.peerDependencies ?? {})) {
    if (Object.hasOwn(versions, name))
      out.peerDependencies[name] = alias(name, versions, patch, '^')
  }

  delete out.devDependencies
  for (const script of DROPPED_SCRIPTS) delete out.scripts?.[script]

  out.repository = { type: 'git', url: REPOSITORY, directory: `packages/${folder}` }
  out.homepage = HOMEPAGE
  out.bugs = { url: HOMEPAGE }
  out.description = `Connect Market ${PURPOSE[folder]}`
  out.publishConfig = { ...out.publishConfig, access: 'public' }
  return out
}

function readme(folder) {
  return `# @cnt-ai/market-${folder}

Connect Market ${PURPOSE[folder]}, published under the @cnt-ai scope on npm.

Install it under the name your code already imports:

\`\`\`sh
pnpm add @spree/${folder}@npm:@cnt-ai/market-${folder}
\`\`\`

Import paths stay \`@spree/${folder}\`.
`
}

function run(command, args, options = {}) {
  return execFileSync(command, args, { cwd: repoRoot, encoding: 'utf8', ...options })
}

function build() {
  const filters = PACKAGES.flatMap((folder) => ['--filter', `${SPREE_SCOPE}${folder}`])
  run('pnpm', ['exec', 'turbo', 'build', ...filters], { stdio: 'inherit' })
}

function readSourceManifest(folder) {
  const file = path.join(repoRoot, 'packages', folder, 'package.json')
  return JSON.parse(fs.readFileSync(file, 'utf8'))
}

function packOne(folder, { stage, out, versions, patch }) {
  const sourceDir = path.join(repoRoot, 'packages', folder)
  const packDir = fs.mkdtempSync(path.join(stage, 'pnpm-'))
  run('pnpm', ['pack', '--pack-destination', packDir], { cwd: sourceDir, stdio: 'inherit' })
  const tgz = fs.readdirSync(packDir).find((file) => file.endsWith('.tgz'))
  if (!tgz) throw new Error(`pnpm pack produced no tarball in ${sourceDir}`)

  const extractDir = path.join(stage, folder)
  fs.mkdirSync(extractDir, { recursive: true })
  run('tar', ['-xzf', path.join(packDir, tgz), '-C', extractDir])

  const pkgDir = path.join(extractDir, 'package')
  const manifestFile = path.join(pkgDir, 'package.json')
  const manifest = JSON.parse(fs.readFileSync(manifestFile, 'utf8'))
  const rewritten = rewriteManifest(manifest, { versions, patch })
  fs.writeFileSync(manifestFile, `${JSON.stringify(rewritten, null, 2)}\n`)
  fs.writeFileSync(path.join(pkgDir, 'README.md'), readme(folder))
  if (!fs.existsSync(path.join(repoRoot, 'packages', folder, 'LICENSE'))) {
    fs.copyFileSync(path.join(repoRoot, MIT_LICENSE), path.join(pkgDir, 'LICENSE'))
  }

  const [packed] = JSON.parse(run('npm', ['pack', pkgDir, '--pack-destination', out, '--json']))
  return {
    folder,
    name: rewritten.name,
    version: rewritten.version,
    file: path.join(out, packed.filename),
  }
}

function isPublished(name, version) {
  try {
    const found = run('npm', ['view', `${name}@${version}`, 'version'], {
      stdio: ['ignore', 'pipe', 'pipe'],
    })
    return found.trim() !== ''
  } catch {
    return false
  }
}

function patchFromEnv() {
  const raw = process.env.CONNECT_PATCH ?? ''
  if (raw === '') return 0
  if (!/^\d+$/.test(raw))
    throw new Error(`CONNECT_PATCH must be an integer from 0 to 99, got ${raw}`)
  return Number(raw)
}

function printSummary(results) {
  console.log(`${'package'.padEnd(28)}${'version'.padEnd(14)}status`)
  for (const result of results) {
    console.log(`${result.name.padEnd(28)}${result.version.padEnd(14)}${result.status}`)
  }
}

export async function main(args) {
  const publish = args.includes('--publish')
  if (publish === args.includes('--pack-only')) {
    throw new Error('Pass exactly one of --pack-only or --publish')
  }
  const outFlag = args.indexOf('--out')
  const out =
    outFlag === -1 ? path.join(repoRoot, '.connect-publish') : path.resolve(args[outFlag + 1] ?? '')
  if (outFlag !== -1 && !args[outFlag + 1]) throw new Error('--out needs a directory')

  const patch = patchFromEnv()
  const versions = Object.fromEntries(
    PACKAGES.map((folder) => {
      const manifest = readSourceManifest(folder)
      if (manifest.name !== `${SPREE_SCOPE}${folder}`) {
        throw new Error(`packages/${folder} is named ${manifest.name}`)
      }
      return [manifest.name, manifest.version]
    }),
  )
  fs.mkdirSync(out, { recursive: true })

  const stage = fs.mkdtempSync(path.join(os.tmpdir(), 'connect-publish-'))
  try {
    build()
    const results = PACKAGES.map((folder) => packOne(folder, { stage, out, versions, patch }))
    if (publish) {
      for (const result of results) {
        if (isPublished(result.name, result.version)) {
          result.status = 'skipped (already published)'
          continue
        }
        run('npm', ['publish', result.file, '--access', 'public', '--tag', 'latest'], {
          stdio: 'inherit',
        })
        result.status = 'published'
      }
    } else {
      for (const result of results) result.status = `packed to ${result.file}`
    }
    printSummary(results)
  } finally {
    fs.rmSync(stage, { recursive: true, force: true })
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) {
  main(process.argv.slice(2)).catch((error) => {
    console.error(error.message)
    process.exitCode = 1
  })
}
