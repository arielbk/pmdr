import assert from 'node:assert/strict'
import { afterEach, beforeEach, test } from 'node:test'
import worker from './index.js'

const CHECK = { version: '0.7.0', os: 'darwin', from: 'app', firstThisWeek: true, firstThisMonth: false }

const realFetch = globalThis.fetch
let npm
let captured
let pending

beforeEach(() => {
  npm = () => Response.json({ version: '0.8.0' })
  captured = []
  pending = []
  globalThis.fetch = async (url, init) => {
    if (String(url).startsWith('https://registry.npmjs.org/')) return npm()
    captured.push({ url: String(url), headers: init.headers, body: JSON.parse(init.body) })
    return Response.json({ status: 'Ok' })
  }
})
afterEach(() => {
  globalThis.fetch = realFetch
})

async function call(method, body) {
  const request = new Request('https://pmdr.app/api/version', {
    method,
    body: body === undefined ? undefined : typeof body === 'string' ? body : JSON.stringify(body),
    headers: { 'cf-connecting-ip': '203.0.113.7', 'user-agent': 'secret-agent' },
  })
  const res = await worker.fetch(request, {}, { waitUntil: (promise) => pending.push(promise) })
  await Promise.all(pending)
  return { status: res.status, body: await res.json() }
}

test('GET answers without counting', async () => {
  assert.deepEqual(await call('GET'), { status: 200, body: { latest: '0.8.0' } })
  assert.equal(captured.length, 0)
})

test('POST answers and counts exactly the documented fields', async () => {
  assert.deepEqual(await call('POST', CHECK), { status: 200, body: { latest: '0.8.0' } })
  assert.equal(captured.length, 1)
  const { event, distinct_id, properties } = captured[0].body
  assert.equal(event, 'update_checked')
  assert.equal(distinct_id, 'pmdr-update-check')
  assert.deepEqual(properties, {
    version: '0.7.0',
    os: 'darwin',
    from: 'app',
    first_this_week: true,
    first_this_month: false,
    $process_person_profile: false,
    $geoip_disable: true,
  })
})

test('the IP address, user agent and unknown fields are never passed on', async () => {
  await call('POST', { ...CHECK, os: 'my-hostname', project: 'secret-project' })
  const sent = JSON.stringify(captured)
  for (const secret of ['203.0.113.7', 'secret-agent', 'secret-project', 'my-hostname']) {
    assert.ok(!sent.includes(secret), secret)
  }
  assert.equal(captured[0].body.properties.os, 'other')
})

test('a malformed check is refused and not counted', async () => {
  const bad = [
    '{', 'null', {}, { ...CHECK, version: 'latest' }, { ...CHECK, version: '1.2.3 <script>' },
    { ...CHECK, from: 'web' }, { ...CHECK, firstThisWeek: 'yes' },
  ]
  for (const body of bad) assert.equal((await call('POST', body)).status, 400, JSON.stringify(body))
  assert.equal((await call('POST', 'x'.repeat(2000))).status, 413)
  assert.equal((await call('PUT', CHECK)).status, 405)
  assert.equal(captured.length, 0)
})

test('when npm is down the check fails and is not counted, so the retry is', async () => {
  npm = () => new Response('nope', { status: 503 })
  assert.equal((await call('POST', CHECK)).status, 502)
  npm = () => Response.json({ version: 42 })
  assert.equal((await call('POST', CHECK)).status, 502)
  assert.equal(captured.length, 0)
})

test('a failed count does not affect the answer', async () => {
  globalThis.fetch = async (url) => {
    if (String(url).startsWith('https://registry.npmjs.org/')) return npm()
    throw new Error('posthog is down')
  }
  assert.deepEqual(await call('POST', CHECK), { status: 200, body: { latest: '0.8.0' } })
})
