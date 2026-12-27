// /api/version: the version pmdr's update check compares itself with.
//
//   GET   → { latest }. Nothing is counted.
//   POST  → { latest }, and counts the check. pmdr sends one a day at most, with exactly these
//           fields: { version, os, from, firstThisWeek, firstThisMonth }.
//
// There is no install ID and the IP address isn't passed on, so a check can be counted but not
// tied to anyone. The two "first" flags are worked out on the machine that sends them; adding
// them up gives weekly and monthly active installs.

// PostHog's public, write-only project key. The page uses the same one (src/analytics.js).
const POSTHOG_KEY = 'phc_n7bZcWdDKx9PSvJgEaf3yqZ3EavWGQn7PSiEnZYDNRhj'
const POSTHOG_CAPTURE = 'https://eu.i.posthog.com/i/v0/e/'
const NPM_LATEST = 'https://registry.npmjs.org/@pmdr/cli/latest'
const TIMEOUT_MS = 3_000

const VERSION = /^\d{1,4}\.\d{1,4}\.\d{1,4}(-[\w.]{1,20})?$/
const OSES = new Set(['darwin', 'linux', 'win32'])
const SOURCES = new Set(['cli', 'app'])

const json = (body, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json', 'cache-control': 'no-store' },
  })

// Asked of npm, so a release needs no site deploy. Cloudflare keeps the answer for five minutes.
async function latestVersion() {
  const res = await fetch(NPM_LATEST, {
    cf: { cacheEverything: true, cacheTtlByStatus: { '200-299': 300, '300-599': 0 } },
    signal: AbortSignal.timeout(TIMEOUT_MS),
  })
  if (!res.ok) throw new Error(`npm answered ${res.status}`)
  const { version } = await res.json()
  if (!VERSION.test(version)) throw new Error('npm sent no usable version')
  return version
}

// Only known fields with known values get through, so nothing else can end up being stored.
export function parseCheck(body) {
  const { version, os, from, firstThisWeek, firstThisMonth } = body ?? {}
  if (typeof version !== 'string' || !VERSION.test(version)) return null
  if (!SOURCES.has(from)) return null
  if (typeof firstThisWeek !== 'boolean' || typeof firstThisMonth !== 'boolean') return null
  return { version, os: OSES.has(os) ? os : 'other', from, firstThisWeek, firstThisMonth }
}

async function count(check) {
  try {
    await fetch(POSTHOG_CAPTURE, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({
        api_key: POSTHOG_KEY,
        event: 'update_checked',
        distinct_id: 'pmdr-update-check', // the same for everyone, on purpose
        properties: {
          version: check.version,
          os: check.os,
          from: check.from,
          first_this_week: check.firstThisWeek,
          first_this_month: check.firstThisMonth,
          $process_person_profile: false,
          $geoip_disable: true,
        },
      }),
      signal: AbortSignal.timeout(TIMEOUT_MS),
    })
  } catch {
    // A lost count is fine. The person checking still gets their answer.
  }
}

export async function handleVersion(request, ctx) {
  if (request.method !== 'GET' && request.method !== 'POST') {
    return json({ error: 'method not allowed' }, 405)
  }

  let check = null
  if (request.method === 'POST') {
    const text = await request.text()
    if (text.length > 1024) return json({ error: 'too large' }, 413)
    try {
      check = parseCheck(JSON.parse(text))
    } catch {
      return json({ error: 'invalid json' }, 400)
    }
    if (!check) return json({ error: 'invalid check' }, 400)
  }

  let latest
  try {
    latest = await latestVersion()
  } catch {
    // Not counted either: pmdr tries again later, and that one will be.
    return json({ error: 'latest version unavailable' }, 502)
  }
  if (check) ctx.waitUntil(count(check))
  return json({ latest })
}
