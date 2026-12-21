import { createContext, useContext, useEffect, useReducer } from 'react'

export const FOCUS = 25 * 60
export const BREAK = 5 * 60
export const GOAL = 8

/** Project palette, from apps/menubar ProjectColors.swift. */
const PALETTE = ['#F0B34A', '#9BC5E3', '#BCA6E5', '#99C8AF', '#E8A3A0', '#D9CF8C', '#8FD1CF', '#B8BAC0']
const PROJECTS = [
  { name: 'Proposal', color: PALETTE[0] },
  { name: 'Side project', color: PALETTE[3] },
  { name: 'Reading', color: PALETTE[4] },
]

const at = (minsAgo) => Date.now() - minsAgo * 60_000

/**
 * One timer for the whole page. The menu bar, the popover, the floating timer, the step-1 pill
 * and the nav all read from it, so pausing one pauses them all, like the real app.
 *
 * Mirrors the app's state machine (AppModel): idle → focus → break ready → break → idle.
 * A running break can't be paused, only skipped.
 */
const init = {
  status: 'running', // 'idle' | 'running' | 'paused'
  phase: 'focus', // 'focus' | 'break'
  breakReady: false,
  remaining: 18 * 60 + 42,
  tickAt: Date.now(),
  done: 2,
  project: PROJECTS[0].name,
  projects: PROJECTS,
  notes: [
    { id: 1, at: at(94), text: 'Send the invoice for March' },
    { id: 2, at: at(51), text: 'Renew the parking permit' },
    { id: 3, at: at(12), text: 'What if the weekly review wrote itself?' },
  ],
  floating: true,
  overlay: false,
}

const idle = (s) => ({ ...s, status: 'idle', phase: 'focus', breakReady: false, remaining: FOCUS })

function finish(s) {
  if (s.phase === 'focus') {
    return { ...s, status: 'paused', phase: 'break', breakReady: true, remaining: BREAK, done: s.done + 1 }
  }
  return idle(s)
}

function reducer(s0, a) {
  const s = a.type === 'tick' ? s0 : { ...s0, tickAt: Date.now() }
  switch (a.type) {
    case 'tick':
      if (s.status !== 'running') return s
      return s.remaining <= 1 ? { ...finish(s), tickAt: Date.now() } : { ...s, remaining: s.remaining - 1, tickAt: Date.now() }
    case 'primary':
    case 'toggle':
      if (s.status === 'idle') return { ...s, status: 'running', phase: 'focus', remaining: FOCUS }
      if (s.status === 'paused') return { ...s, status: 'running', breakReady: false }
      return s.phase === 'break' ? idle(s) : { ...s, status: 'paused' }
    case 'stop':
      return idle(s)
    case 'ff':
      if (s.status === 'idle') return s
      return { ...s, remaining: Math.min(s.remaining, 4), status: 'running', breakReady: false }
    case 'project':
      return { ...s, project: a.name }
    case 'add-project': {
      const name = a.name.trim()
      if (!name) return s
      if (s.projects.some((p) => p.name === name)) return { ...s, project: name }
      const color = PALETTE[s.projects.length % PALETTE.length]
      return { ...s, project: name, projects: [...s.projects, { name, color }] }
    }
    case 'note': {
      const text = a.text.trim()
      if (!text) return s
      return { ...s, notes: [...s.notes, { id: a.id ?? Date.now(), at: Date.now(), text }] }
    }
    case 'unnote':
      return { ...s, notes: s.notes.filter((n) => n.id !== a.id) }
    case 'floating':
      return { ...s, floating: a.value ?? !s.floating }
    case 'overlay':
      return { ...s, overlay: a.value }
    default:
      return s
  }
}

const Ctx = createContext(null)

export function TimerProvider({ children }) {
  const [state, dispatch] = useReducer(reducer, init)
  useEffect(() => {
    const id = setInterval(() => dispatch({ type: 'tick' }), 1000)
    return () => clearInterval(id)
  }, [])
  return <Ctx.Provider value={[state, dispatch]}>{children}</Ctx.Provider>
}

/**
 * Shows the components inside only the newest `limit` notes. Same timer, same dispatch;
 * it just keeps a demo's notes list to a handful however long the page has been open.
 */
export function NotesWindow({ limit, children }) {
  const [state, dispatch] = useContext(Ctx)
  const notes = [...state.notes].sort((a, b) => a.at - b.at).slice(-limit)
  return <Ctx.Provider value={[{ ...state, notes }, dispatch]}>{children}</Ctx.Provider>
}

/** The app's BezelPhase: what the dial and accents draw. */
function bezelPhase(s) {
  if (s.breakReady) return 'break'
  if (s.status === 'paused') return 'paused'
  if (s.status === 'idle') return 'idle'
  return s.phase
}

const ACCENT = { idle: '#7C7E85', focus: '#F0B34A', paused: '#6A6C73', break: '#9CC3E0' }

export function useTimer() {
  const [s, dispatch] = useContext(Ctx)
  const total = s.phase === 'focus' ? FOCUS : BREAK
  const bezel = bezelPhase(s)
  const idle = s.status === 'idle'
  const primary = s.breakReady ? 'start-break' : idle ? 'start' : s.status === 'paused' ? 'resume' : s.phase === 'break' ? 'skip' : 'pause'
  return {
    ...s,
    running: s.status === 'running',
    idle,
    paused: s.status === 'paused',
    total,
    bezel,
    /** Fraction remaining, like the app's `1 - progress`. */
    frac: idle ? 1 : s.remaining / total,
    accent: ACCENT[bezel],
    /** Menu-bar title: empty when idle. */
    title: idle ? '' : fmt(s.remaining),
    /** The floating timer and popover show the full block when idle. */
    time: idle ? fmt(FOCUS) : fmt(s.remaining),
    primary,
    primaryTitle: { start: 'Start focus', pause: 'Pause', resume: 'Resume', skip: 'Skip break', 'start-break': 'Start break' }[primary],
    stopTitle: s.breakReady ? 'Skip break' : 'Stop',
    projectLabel: s.project ?? 'No project',
    projectColor: s.projects.find((p) => p.name === s.project)?.color,
    count: s.notes.length,
    dispatch,
  }
}

/** The app's TitleFormatter: `M:SS`, no leading zero on minutes. */
export const fmt = (s) => `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`

export const clockTime = (ms) => new Date(ms).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })
