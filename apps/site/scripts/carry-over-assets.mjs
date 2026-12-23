// Copies the live site's hashed JS/CSS into the new build, between `cf build` and
// `cf deploy --prebuilt`. For a few seconds after a deploy Cloudflare can serve the old
// index.html while the old files already 404, which leaves the page blank.
//
// Only files reachable from the live index.html are copied, and `cf build` empties the output
// first, so each deploy carries one previous build and older ones drop out.
//
// Any failure stops the deploy. To deploy without this step (first deploy, or the live site is
// down), run `pnpm exec cf deploy`.
import { existsSync } from 'node:fs'
import { writeFile } from 'node:fs/promises'
import { setTimeout as sleep } from 'node:timers/promises'

const origin = process.argv[2] ?? 'https://pmdr.app'
const outDir = new URL('../.cloudflare/output/v1/workers/default/assets/assets/', import.meta.url)

const ATTEMPTS = 3
const TIMEOUT_MS = 10_000

// A quoted or url()-wrapped reference to a Vite-hashed file: /assets/x, assets/x or ./x.
// The name can't contain a slash, and it is only ever fetched from `origin`/assets/.
const ASSET_REF = /["'`(](?:\/?assets\/|\.\/)([\w-][\w.-]*-[\w-]{8}\.\w+)["'`)]/g

const findAssets = (text) => [...text.matchAll(ASSET_REF)].map((match) => match[1])

function hasExpectedType(name, type) {
  if (/\.m?js$/.test(name)) return type.includes('javascript')
  if (name.endsWith('.css')) return type.includes('text/css')
  return type !== '' && !type.includes('text/html')
}

async function get(path, isExpectedType) {
  const url = new URL(path, origin)
  for (let attempt = 1; ; attempt++) {
    try {
      const res = await fetch(url, { redirect: 'error', signal: AbortSignal.timeout(TIMEOUT_MS) })
      const type = res.headers.get('content-type') ?? ''
      if (res.status !== 200) throw new Error(`HTTP ${res.status}`)
      if (!isExpectedType(type)) throw new Error(`unexpected content type "${type}"`)
      return Buffer.from(await res.arrayBuffer())
    } catch (error) {
      if (attempt === ATTEMPTS) {
        throw new Error(`${url}: ${error.cause?.message || error.message}`, { cause: error })
      }
      await sleep(1000 * attempt)
    }
  }
}

async function fetchLiveAssets() {
  const html = await get('/', (type) => type.includes('text/html'))
  const queue = new Set(findAssets(html.toString()))
  if (queue.size === 0) throw new Error(`${origin}/ references no hashed assets`)

  const files = new Map()
  // A Set also visits names added while looping, so this follows lazy chunks and fonts.
  for (const name of queue) {
    const body = await get(`/assets/${name}`, (type) => hasExpectedType(name, type))
    files.set(name, body)
    if (/\.(m?js|css)$/.test(name)) findAssets(body.toString()).forEach((ref) => queue.add(ref))
  }
  return files
}

try {
  if (!existsSync(outDir)) throw new Error('no build output; run `pnpm run build` first')
  // Nothing is written until every file has been fetched and checked.
  for (const [name, body] of await fetchLiveAssets()) {
    const file = new URL(name, outDir)
    const inBuild = existsSync(file)
    if (!inBuild) await writeFile(file, body)
    console.log(`${inBuild ? 'Already in build' : 'Carried over'}: ${name}`)
  }
} catch (error) {
  console.error(`Could not carry over the live assets: ${error.message}`)
  console.error('Not deploying. To deploy without them, run `pnpm exec cf deploy`.')
  process.exitCode = 1
}
