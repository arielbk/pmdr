// Anonymous visit counts for pmdr.app. This file is everything the page measures.
//
// No cookies, nothing stored in the browser, no recordings, no click tracking. PostHog (EU)
// gets page views, time and scroll depth on leaving, load speed, script errors, and the
// events named in App.jsx. Each carries the usual browser details: referrer, browser, OS,
// screen size, language and timezone. Never the waitlist email.
//
// Nothing loads off pmdr.app, or when the browser asks not to be tracked.

const KEY = 'phc_n7bZcWdDKx9PSvJgEaf3yqZ3EavWGQn7PSiEnZYDNRhj' // PostHog's public, write-only project key. Empty means off.
const HOST = 'https://eu.i.posthog.com'

// Checked here because cookieless mode ignores PostHog's own respect_dnt.
const optedOut = navigator.doNotTrack === '1' || navigator.globalPrivacyControl === true
const on = KEY !== '' && location.hostname === 'pmdr.app' && !optedOut

async function load() {
  // Its own chunk, so the page never waits for it.
  const { default: posthog, extensionClasses } = await import('./posthog')
  posthog.init(KEY, {
    api_host: HOST,
    defaults: '2026-08-30',
    extensionClasses,
    cookieless_mode: 'always',
    person_profiles: 'never',
    capture_pageview: true, // one page, so no history tracking
    capture_pageleave: true,
    capture_performance: { web_vitals: true, web_vitals_attribution: false, network_timing: false },
    capture_exceptions: true,
    autocapture: false,
    rageclick: false,
    capture_dead_clicks: false,
    capture_heatmaps: false,
    disable_session_recording: true,
    disable_surveys: true,
    advanced_disable_flags: true,
    disable_external_dependency_loading: true,
  })
  return posthog
}

// Analytics must never break the page, so a failed load is ignored.
const client = on ? load().catch(() => null) : null

export const track = (event) => client?.then((posthog) => posthog?.capture(event))
