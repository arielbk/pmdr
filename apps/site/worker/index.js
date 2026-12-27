// POST /api/waitlist { email } → stores the address once.
// No IPs, no user agents: the list holds the email and when it was added, nothing more.
//
// /api/version is pmdr's update check, see version.js. Everything else is static assets.

import { handleVersion } from './version.js'

const SCHEMA = `CREATE TABLE IF NOT EXISTS waitlist (
  email TEXT PRIMARY KEY,
  created_at TEXT NOT NULL DEFAULT (datetime('now'))
)`

const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/

const json = (body, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } })

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url)
    if (url.pathname === '/api/version') return handleVersion(request, ctx)
    if (url.pathname !== '/api/waitlist') return json({ error: 'not found' }, 404)
    if (request.method !== 'POST') return json({ error: 'method not allowed' }, 405)

    const length = Number(request.headers.get('content-length') ?? 0)
    if (length > 1024) return json({ error: 'too large' }, 413)

    let body
    try {
      body = await request.json()
    } catch {
      return json({ error: 'invalid json' }, 400)
    }

    // Honeypot: a field people never see. Bots that fill it get a quiet success.
    if (body?.website) return json({ ok: true })

    const email = String(body?.email ?? '').trim().toLowerCase()
    if (email.length > 254 || !EMAIL.test(email)) return json({ error: 'invalid email' }, 400)

    // The table creates itself, so a fresh database (cf deploy provisions one) needs no
    // migration step. Both statements run in one round trip.
    await env.DB.batch([
      env.DB.prepare(SCHEMA),
      env.DB.prepare('INSERT OR IGNORE INTO waitlist (email) VALUES (?)').bind(email),
    ])
    return json({ ok: true })
  },
}
