// Deploys the site without a moment where index.html is live but its hashed JS/CSS 404s.
//
// A deploy takes a few seconds to reach all of Cloudflare, so a page and its files can come
// from different versions. Two deploys keep every mix working:
//   1. the live index.html, with both the live and the new hashed files
//   2. the new index.html, with the same files, once the new ones have settled
// The new Worker and unhashed files (404.html, images) go out in step 1, so /api/* has to keep
// accepting what the live page sends. Open tabs need that anyway.
//
// If this stops part-way, the live page still works, and running it again is safe: every run
// rebuilds and starts from whatever index.html is live. Only files that page uses are carried
// over, so older builds drop out.
//
// For a first deploy, or if the live site is down, run `pnpm exec cf deploy` instead.
import { execFileSync } from 'node:child_process'
import { readdirSync, readFileSync, writeFileSync } from 'node:fs'
import { setDefaultAutoSelectFamilyAttemptTimeout } from 'node:net'
import { setTimeout as sleep } from 'node:timers/promises'

const ORIGIN = 'https://pmdr.app'
const OUT_DIR = new URL('../.cloudflare/output/v1/workers/default/assets/', import.meta.url)
const INDEX = new URL('index.html', OUT_DIR)
const ASSETS = new URL('assets/', OUT_DIR)

// Node drops a connection attempt after 250 ms by default, which a slow link to Cloudflare misses.
setDefaultAutoSelectFamilyAttemptTimeout(2_000)

const ATTEMPTS = 3
const TIMEOUT_MS = 10_000
const POLL_MS = 1_000
// Good checks needed in a row, so at least a minute. Polling only reaches the Cloudflare location
// nearest to us; the long run is there to give the others time as well. Stragglers have been seen
// 12 s after a deploy first showed up.
const GOOD_CHECKS = 60
const WAIT_LIMIT_MS = 5 * 60_000

// A quoted or url()-wrapped reference to a Vite-hashed file: /assets/x, assets/x or ./x.
// The name can't contain a slash, and it is only ever fetched from ORIGIN/assets/.
const ASSET_REF = /["'`(](?:\/?assets\/|\.\/)([\w-][\w.-]*-[\w-]{8}\.\w+)["'`)]/g

const findAssets = (text) => [...text.matchAll(ASSET_REF)].map((match) => match[1])
const isHtml = (type) => type.includes('text/html')
const cf = (...args) => execFileSync('cf', args, { stdio: 'inherit' })

function hasAssetType(name, type) {
  if (/\.m?js$/.test(name)) return type.includes('javascript')
  if (name.endsWith('.css')) return type.includes('text/css')
  return type !== '' && !isHtml(type)
}

async function request(path, isExpectedType, method = 'GET') {
  const url = new URL(path, ORIGIN)
  let res
  try {
    res = await fetch(url, {
      method,
      redirect: 'error',
      headers: { connection: 'close' }, // a new connection each time can reach a different server
      signal: AbortSignal.timeout(TIMEOUT_MS),
    })
    const type = res.headers.get('content-type') ?? ''
    if (res.status !== 200) throw new Error(`HTTP ${res.status}`)
    if (!isExpectedType(type)) throw new Error(`unexpected content type "${type}"`)
    return Buffer.from(await res.arrayBuffer())
  } catch (error) {
    const failure = new Error(`${url}: ${error.cause?.message || error.message}`, { cause: error })
    failure.answered = res !== undefined
    throw failure
  }
}

async function get(path, isExpectedType) {
  for (let attempt = 1; ; attempt++) {
    try {
      return await request(path, isExpectedType)
    } catch (error) {
      if (attempt === ATTEMPTS) throw error
      await sleep(1000 * attempt)
    }
  }
}

async function fetchLiveSite() {
  const html = await get('/', isHtml)
  const names = new Set(findAssets(html.toString()))
  if (names.size === 0) throw new Error(`${ORIGIN}/ references no hashed assets`)

  const assets = new Map()
  // A Set also visits names added while looping, so this follows lazy chunks and fonts.
  for (const name of names) {
    const body = await get(`/assets/${name}`, (type) => hasAssetType(name, type))
    assets.set(name, body)
    if (/\.(m?js|css)$/.test(name)) findAssets(body.toString()).forEach((ref) => names.add(ref))
  }
  return { html, assets }
}

async function waitUntilSteady(names) {
  const deadline = Date.now() + WAIT_LIMIT_MS
  // The query keeps these checks off the URLs visitors use, so an early 404 can't be cached there.
  const check = (name) =>
    request(`/assets/${name}?check=${Date.now()}`, (type) => hasAssetType(name, type), 'HEAD')

  let good = 0
  while (good < GOOD_CHECKS) {
    if (Date.now() > deadline) throw new Error('the new files did not settle in time')
    await sleep(POLL_MS)
    const results = await Promise.allSettled(names.map(check))
    const errors = results.filter((r) => r.status === 'rejected').map((r) => r.reason)
    // No answer says nothing about the files, so only a wrong answer restarts the count.
    const wrong = errors.find((error) => error.answered)
    if (wrong) {
      if (good > 0) console.log(`Starting the count again: ${wrong.message}`)
      good = 0
    } else if (errors.length === 0) {
      good++
    }
  }
}

let progress = 'Nothing was deployed.'
try {
  // Refused rather than ignored: a dropped --dry-run would be a real deploy.
  if (process.argv.length > 2) throw new Error('this script takes no arguments')

  // Read-only. Fails here, before anything is uploaded, if cf isn't logged in or can't tell
  // which account to use.
  cf('d1', 'list', '--name', 'pmdr-waitlist', '--fields', 'name')
  cf('build')

  const live = await fetchLiveSite()
  const newHtml = readFileSync(INDEX)
  const newAssets = readdirSync(ASSETS).filter((name) => !live.assets.has(name))
  for (const [name, body] of live.assets) writeFileSync(new URL(name, ASSETS), body)

  if (newAssets.length > 0) {
    console.log(`\nStep 1 of 2: the live page, plus ${newAssets.join(', ')}`)
    writeFileSync(INDEX, live.html)
    progress = 'The old page is still live and working. It is safe to run this again.'
    cf('deploy', '--prebuilt')

    console.log(`\nWaiting for ${GOOD_CHECKS} good checks in a row, one a second...`)
    await waitUntilSteady(newAssets)
    writeFileSync(INDEX, newHtml)
    console.log('\nStep 2 of 2: the new page')
  }
  progress =
    'The last deploy may not have finished. The live page works either way, and it is safe to run this again.'
  cf('deploy', '--prebuilt')
} catch (error) {
  console.error(`\nDeploy stopped: ${error.message}\n${progress}`)
  process.exitCode = 1
}
