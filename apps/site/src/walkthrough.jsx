/**
 * The hero's faux desktop: a doc on the left, an agent's terminal on the right, and a story
 * line under the screen that tells the whole loop in three beats.
 *
 *   ⌥ Space, drop it.  →  It's kept.  →  Your agent picks it up.
 *
 * Everything on screen is a pure function of one clock, `time` (ms into the loop): `beatAt`
 * says what the scene looks like at that moment, and a rAF loop advances it. Pausing, jumping
 * to a beat and the reduced-motion still frame are all the same thing: pick a time, draw it.
 * Smooth bits (lines being written, the story-line tracks) read the clock as motion values, so
 * only discrete changes (a typed character, a window coming forward) re-render.
 *
 * The capture box is live: click it (or press ⌥ Space) and type, and your thought is the one
 * the agent picks up. Notes dropped with "/" anywhere on the page land here the same way.
 *
 * The scene runs on its own timer store, so the demo's note coming and going each loop never
 * touches the notes the rest of the page shares.
 */
import { useCallback, useEffect, useLayoutEffect, useRef, useState } from 'react'
import { AnimatePresence, motion, useInView, useMotionValue, useMotionValueEvent, useReducedMotion, useTransform } from 'motion/react'
import { EASE_OUT, useMobile } from './thread'
import { TimerProvider, useTimer } from './store'
import { CapturePanel, MenuBarItem, Popover } from './bezel'

const AMBER = '#F0B34A'
const SKY = '#9CC3E0'
const INK = '#EDEDEA'
const DIM = '#5E6067'

const PROJECT = 'Proposal'
const THOUGHT = 'Call the dentist back'
const ASK = 'anything I should deal with?'

/** The story line. Amber is you, sky is the agent. d: beat length in ms. */
const BEATS = [
  { d: 3400, accent: AMBER, text: '⌥ Space, drop it.', parts: ['', '⌥ Space', ', drop it.'] },
  { d: 2200, accent: AMBER, text: 'It’s kept.', parts: ['It’s ', 'kept.', ''] },
  { d: 6000, accent: SKY, text: 'Your agent picks it up.', parts: ['Your agent ', 'picks it up.', ''] },
]
const START = BEATS.reduce((a, b, i) => [...a, i ? a[i - 1] + BEATS[i - 1].d : 0], [])
const TOTAL = START.at(-1) + BEATS.at(-1).d
const beatIndex = (t) => BEATS.findLastIndex((_, i) => t >= START[i])
/** A beat's resting frame: just before it ends, with everything in it shown. Reduced motion lands here. */
const restAt = (i) => START[i] + BEATS[i].d - 300

/* ───────────────────────── The script ───────────────────────── */

// The box opens mid-sentence; the rest is typed at a human pace, a beat on each space.
const TYPED = 'Call '
const KEYS = (() => {
  let t = 350
  return [...THOUGHT.slice(TYPED.length)].map((ch, i) => (t += 80 + ((i * 37) % 5) * 14 + (ch === ' ' ? 60 : 0)))
})()

// The doc keeps being written through "kept" and the agent: you never left it.
const PARA = { lines: [96, 88, 54], from: START[1] + 500, to: TOTAL - 600 }
{
  const total = PARA.lines.reduce((a, b) => a + b, 0)
  let at = PARA.from
  PARA.spans = PARA.lines.map((w) => {
    const len = ((PARA.to - PARA.from) * w) / total
    const span = [at, at + len]
    at += len
    return span
  })
}

/** What the scene shows at `t` ms into the loop. Plain data, compared by value. */
function beatAt(t) {
  const i = beatIndex(t)
  const ms = t - START[i]
  const b = { i, cap: i === 0, text: '', pill: false, para: t >= PARA.from, writing: -1, ask: 0, agent: 0 }
  if (i === 0) b.text = TYPED + THOUGHT.slice(TYPED.length, TYPED.length + KEYS.filter((k) => k <= ms).length)
  if (i === 1) b.pill = ms >= 120 && ms < 2000
  b.writing = PARA.spans.findIndex(([a, z]) => t >= a && t < z)
  if (i === 2) {
    b.ask = Math.max(0, Math.min(ASK.length, Math.floor((ms - 350) / 30)))
    b.agent = ms < 1500 ? 1 : ms < 2200 ? 2 : ms < 3000 ? 3 : 4
  }
  return b
}

/* ───────────────────────── The clock ───────────────────────── */

function useWalkthrough(playing, reduce) {
  const time = useMotionValue(reduce ? restAt(2) : 0)

  useEffect(() => {
    if (!playing) return
    let id
    let last = null
    const loop = (ts) => {
      // Clamp the step so a backgrounded tab doesn't skip a beat on return.
      if (last != null) time.set((time.get() + Math.min(ts - last, 100)) % TOTAL)
      last = ts
      id = requestAnimationFrame(loop)
    }
    id = requestAnimationFrame(loop)
    return () => cancelAnimationFrame(id)
  }, [playing, time])

  const jump = useCallback((i) => time.set(reduce ? restAt(i) : START[i]), [reduce, time])

  // Turning reduced motion on mid-way lands on the still frame: the whole story, in beat 3.
  useEffect(() => { if (reduce) jump(2) }, [reduce, jump])

  const [beat, setBeat] = useState(() => beatAt(time.get()))
  const key = useRef(JSON.stringify(beat))
  useMotionValueEvent(time, 'change', (t) => {
    const b = beatAt(t)
    const k = JSON.stringify(b)
    if (k !== key.current) { key.current = k; setBeat(b) }
  })

  return { time, beat, jump }
}

/* ───────────────────────── Entry ───────────────────────── */

export function HeroScreen() {
  const page = useTimer()
  return (
    <TimerProvider>
      <Walkthrough page={page} />
    </TimerProvider>
  )
}

function useClock() {
  const [now, setNow] = useState(() => new Date())
  useEffect(() => {
    const id = setInterval(() => setNow(new Date()), 5000)
    return () => clearInterval(id)
  }, [])
  const day = now.toLocaleDateString('en-US', { weekday: 'short' })
  return `${day} ${now.getHours()}:${String(now.getMinutes()).padStart(2, '0')}`
}

const hm = (ms) => { const d = new Date(ms); return `${d.getHours()}:${String(d.getMinutes()).padStart(2, '0')}` }

function Walkthrough({ page }) {
  const m = useMobile()
  const reduce = !!useReducedMotion()
  const t = useTimer() // the scene's own timer
  const root = useRef(null)
  const inView = useInView(root, { amount: 0.3 })

  const [menu, setMenu] = useState(false) // the menu-bar popover; open, it holds the loop
  const [log, setLog] = useState(false) // today's notes, from the box's "N today"; also holds
  const [live, setLive] = useState(false) // you're typing in the box
  const [draft, setDraft] = useState('')

  // Touching the scene holds the loop; it picks up again after a quiet spell.
  const [held, setHeld] = useState(false)
  const holdTimer = useRef(null)
  useEffect(() => () => clearTimeout(holdTimer.current), [])
  const hold = () => {
    setHeld(true)
    clearTimeout(holdTimer.current)
    holdTimer.current = setTimeout(() => setHeld(false), 6000)
  }
  const release = () => { clearTimeout(holdTimer.current); setHeld(false) }

  const playing = inView && !reduce && !held && !menu && !log && !live && !page.overlay
  const w = useWalkthrough(playing, reduce)
  const { beat } = w
  useEffect(() => { if (!beat.cap) setLog(false) }, [beat.cap])

  const jump = (i) => { release(); setLive(false); w.jump(i) }

  // A session is already running when the loop opens. One you stopped comes back on the next loop.
  useEffect(() => {
    if (beat.i === 0 && t.idle) t.dispatch({ type: 'primary' })
  }, [beat.i])

  // The kept thought, once per loop: the demo's, or yours. The demo's goes again when the loop
  // comes round, so the count reads 3 → 4 every time; yours stays.
  const [kept, setKept] = useState(null) // { id, at, text, mine }
  const keep = (text, mine) => {
    if (kept && !kept.mine) t.dispatch({ type: 'unnote', id: kept.id })
    const id = Date.now()
    t.dispatch({ type: 'note', id, text })
    setKept({ id, at: id, text, mine })
  }
  useEffect(() => {
    if (beat.i === 0) {
      if (kept && !kept.mine) t.dispatch({ type: 'unnote', id: kept.id })
      setKept(null)
    } else if (!kept) keep(THOUGHT, false)
  }, [beat.i])

  // Your own thought: type it in the box, hit return, and it's the one the agent picks up.
  const goLive = () => { release(); setDraft(''); setLive(true); w.jump(0) }
  const cancel = () => setLive(false)
  const submit = (v) => {
    const text = v.trim()
    if (!text) return cancel()
    keep(text, true)
    setLive(false)
    release()
    w.jump(1)
  }

  // ⌥ Space, as the story line says, while the hero is on screen.
  useEffect(() => {
    if (!inView || m) return
    const onKey = (e) => {
      if (!e.altKey || e.code !== 'Space' || e.metaKey || e.ctrlKey) return
      if (e.target.closest?.('input, textarea, [contenteditable="true"]')) return
      e.preventDefault()
      goLive()
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  })

  // Notes dropped with "/" elsewhere on the page land here the same way.
  const lastAt = useRef(Math.max(0, ...page.notes.map((n) => n.at)))
  useEffect(() => {
    const fresh = page.notes.filter((n) => n.at > lastAt.current)
    if (!fresh.length) return
    lastAt.current = Math.max(...fresh.map((n) => n.at))
    keep(fresh.at(-1).text, true)
    setLive(false)
    w.jump(1)
  }, [page.notes])

  const height = useFitHeight()
  const screen = (
    <Screen m={m} height={m ? 640 : height} w={w} beat={beat} menu={menu} setMenu={setMenu} log={log} setLog={setLog}
      live={live} draft={draft} setDraft={setDraft} goLive={goLive} submit={submit} cancel={cancel} kept={kept} />
  )
  const story = <StoryLine m={m} w={w} jump={jump} />
  const onPointerDownCapture = (e) => { if (!e.target.closest('[data-story]')) hold() }

  return (
    <div ref={root} onPointerDownCapture={onPointerDownCapture}
      style={m ? { display: 'flex', flexDirection: 'column', gap: 20 } : { flex: '1 1 0', minWidth: 0, display: 'flex', flexDirection: 'column', gap: 28 }}>
      {m ? <Scaled>{screen}</Scaled> : <Fit height={height}>{screen}</Fit>}
      {story}
    </div>
  )
}

/** On mobile the desktop is cropped to the interesting middle and scaled to fit; it all still works. */
function Scaled({ children }) {
  const outer = useRef(null)
  const [scale, setScale] = useState(1)
  useLayoutEffect(() => {
    const el = outer.current
    const ro = new ResizeObserver(() => setScale(el.offsetWidth / 760))
    ro.observe(el)
    return () => ro.disconnect()
  }, [])
  return (
    <div ref={outer} style={{ width: '100%', height: 640 * scale, overflow: 'hidden', borderRadius: 16, boxShadow: '0 0 0 1px #23252b', position: 'relative' }}>
      <div style={{ position: 'absolute', left: -20 * scale, top: 0, transform: `scale(${scale})`, transformOrigin: '0 0' }}>{children}</div>
    </div>
  )
}

/**
 * The screen's height in design px: as tall as the design (700), but short enough that the
 * story line under it is in the first screenful. Shorter screens crop the doc's foot, not the story.
 */
const HERO_TOP = 136 // .hero's padding-top
const BELOW = 28 + 38 + 32 // gap, story line, a little air
function useFitHeight() {
  const get = () => Math.round(Math.min(700, Math.max(500, window.innerHeight - HERO_TOP - BELOW)))
  const [h, setH] = useState(get)
  useEffect(() => {
    const on = () => setH(get())
    window.addEventListener('resize', on)
    return () => window.removeEventListener('resize', on)
  }, [])
  return h
}

/**
 * On desktop the screen runs to the viewport edge. When the column is too narrow to show both
 * windows (the terminal ends at x 936), the whole desktop scales down rather than cutting it off.
 */
const FIT_WIDTH = 960
function Fit({ height, children }) {
  const outer = useRef(null)
  const [width, setWidth] = useState(FIT_WIDTH)
  useLayoutEffect(() => {
    const el = outer.current
    const ro = new ResizeObserver(() => setWidth(el.offsetWidth))
    ro.observe(el)
    return () => ro.disconnect()
  }, [])
  const scale = Math.min(1, width / FIT_WIDTH)
  return (
    <div ref={outer} style={{ width: '100%', height: height * scale, position: 'relative' }}>
      <div style={{ position: 'absolute', left: 0, top: 0, width: width / scale, transform: `scale(${scale})`, transformOrigin: '0 0' }}>{children}</div>
    </div>
  )
}

/* ───────────────────────── The desktop ───────────────────────── */

function Screen({ m, height, w, beat, menu, setMenu, log, setLog, live, draft, setDraft, goLive, submit, cancel, kept }) {
  const t = useTimer()
  const clock = useClock()
  const [nudge, setNudge] = useState(0) // bumps the menu-bar item when a thought lands
  useEffect(() => { setNudge((n) => n + 1) }, [t.count])
  const closeMenu = useCallback(() => setMenu(false), [setMenu])

  // Clicking away from an empty box puts the demo back. (Not on blur: Safari doesn't focus
  // buttons on click, so the box's own "N today" would count as away.)
  const box = useRef(null)
  useEffect(() => {
    if (!live) return
    const onDown = (e) => { if (!draft.trim() && !box.current?.contains(e.target)) cancel() }
    document.addEventListener('pointerdown', onDown)
    return () => document.removeEventListener('pointerdown', onDown)
  }, [live, draft, cancel])

  return (
    <motion.div
      initial={m ? { opacity: 0 } : { opacity: 0, x: 48 }}
      animate={{ opacity: 1, x: 0 }}
      transition={{ duration: 1, ease: EASE_OUT, delay: 0.15 }}
      style={{
        position: 'relative', width: m ? 800 : '100%', height, overflow: 'clip',
        borderRadius: m ? 0 : '20px 0 0 20px', boxShadow: m ? 'none' : '0 0 0 1px #23252b',
        backgroundImage: 'radial-gradient(ellipse 120% 90% at 70% 0%, #1e2128 0%, #121418 55%, #0e0f12 100%)',
      }}
    >
      {/* Menu bar */}
      <div style={{ position: 'absolute', inset: '0 0 auto 0', height: 30, zIndex: 6, background: '#0b0c0fcc', display: 'flex', alignItems: 'center', justifyContent: 'space-between', padding: `0 ${m ? 40 : 140}px 0 ${m ? 38 : 18}px`, fontSize: 13 }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 18 }}>
          <Bar w={12} h={12} /> <b style={{ fontWeight: 590 }}>Docs</b> <Bar w={28} /> <Bar w={28} /> <Bar w={34} />
        </div>
        <div style={{ display: 'flex', alignItems: 'center', gap: 18 }}>
          <div style={{ position: 'relative' }}>
            <motion.button
              key={nudge}
              onClick={() => setMenu((v) => !v)}
              initial={nudge > 1 ? { scale: 1.14 } : false}
              animate={{ scale: 1 }}
              transition={{ type: 'spring', duration: 0.45, bounce: 0.45 }}
              style={{ display: 'flex', alignItems: 'center', height: 22, padding: '0 7px', margin: '0 -7px', borderRadius: 5, background: menu ? '#ffffff1f' : 'transparent', transition: 'background-color .15s ease-out' }}
              aria-label="pmdr"
              aria-expanded={menu}
              data-popover-toggle
            >
              <MenuBarItem />
            </motion.button>
            <AnimatePresence>{menu && <Popover close={closeMenu} />}</AnimatePresence>
          </div>
          <Bar w={16} h={8} /> <Bar w={16} h={8} /> <span style={{ fontVariantNumeric: 'tabular-nums' }}>{clock}</span>
        </div>
      </div>

      <Doc m={m} w={w} beat={beat} />
      <Terminal m={m} beat={beat} kept={kept} />

      {/* The capture box: the demo typing, or you */}
      <AnimatePresence>
        {(beat.cap || live) && (
          <motion.div key="capture"
            initial={{ opacity: 0 }} animate={{ opacity: 1, scale: 1, transition: { duration: 0.15 } }}
            exit={{ opacity: 0, scale: 0.98, transition: { duration: 0.14 } }}
            ref={box}
            style={{ position: 'absolute', left: 56, top: 296, zIndex: 5 }}>
            {live ? (
              <CapturePanel value={draft} onChange={setDraft} onSubmit={submit} onCancel={cancel}
                expanded={log} onToggle={() => setLog((x) => !x)} />
            ) : (
              <div onClick={(e) => { if (!e.target.closest('button')) goLive() }} style={{ cursor: 'text' }}>
                <CapturePanel demo value={beat.text} expanded={log} onToggle={() => setLog((x) => !x)} />
              </div>
            )}
          </motion.div>
        )}
      </AnimatePresence>
      <AnimatePresence>
        {beat.pill && !live && (
          <motion.div key="kept" initial={{ opacity: 0, y: 4 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0, transition: { duration: 0.25 } }}
            transition={{ duration: 0.2, ease: EASE_OUT }}
            style={{ position: 'absolute', left: 56, top: 304, zIndex: 5 }}>
            <Kept count={t.count} />
          </motion.div>
        )}
      </AnimatePresence>
    </motion.div>
  )
}

const Bar = ({ w, h = 6, r = 3 }) => <div style={{ width: w, height: h, borderRadius: r, background: '#3a3c42', flexShrink: 0 }} />

/** The proposal being written. Its last paragraph grows under a caret, beat after beat. */
function Doc({ m, w, beat }) {
  const line = (width, k) => <div key={k} style={{ width: `${width}%`, height: 9, borderRadius: 5, background: '#2a2c32', flexShrink: 0 }} />
  return (
    <div style={{ position: 'absolute', left: 32, top: 62, width: m ? 340 : 480, height: 600, zIndex: 1, background: '#17181c', borderRadius: 12, boxShadow: '0 0 0 1px #2a2c32, 0 24px 60px #00000080' }}>
      <div style={{ height: 44, display: 'flex', alignItems: 'center', gap: 8, padding: '0 16px', borderBottom: '1px solid #222429' }}>
        <Bar w={12} h={12} r={6} /><Bar w={12} h={12} r={6} /><Bar w={12} h={12} r={6} />
        <span style={{ flex: 1, textAlign: 'center', color: '#8a8c93', fontSize: 13, fontFamily: 'Inter, system-ui' }}>{PROJECT}</span>
      </div>
      <div style={{ padding: m ? '40px' : '48px 56px', display: 'flex', flexDirection: 'column', gap: 14 }}>
        <p style={{ fontSize: 26, lineHeight: '32px', fontWeight: 600, fontFamily: 'Inter, system-ui', color: INK }}>{PROJECT}</p>
        <div style={{ height: 8 }} />
        {[100, 94, 98, 60].map(line)}
        <div style={{ height: 14 }} />
        {[97, 91, 99, 42].map(line)}
        <motion.div initial={false} animate={{ opacity: beat.para ? 1 : 0 }} transition={{ duration: 0.3, ease: EASE_OUT }}
          style={{ display: 'flex', flexDirection: 'column', gap: 14, marginTop: 28 }}>
          {PARA.lines.map((width, li) => <DocLine key={li} li={li} width={width} w={w} caret={beat.writing === li} />)}
        </motion.div>
      </div>
    </div>
  )
}

function DocLine({ li, width, w, caret }) {
  const pct = useTransform(w.time, (t) => {
    if (t < PARA.from) return `${width}%` // hidden then; full, so the loop's end fades out whole
    const [a, b] = PARA.spans[li]
    return `${width * Math.min(1, Math.max(0, (t - a) / (b - a)))}%`
  })
  return (
    <div style={{ display: 'flex', alignItems: 'center', height: 9 }}>
      <motion.div style={{ width: pct, height: 9, borderRadius: 5, background: '#2a2c32', flexShrink: 0 }} />
      {caret && <span style={{ width: 1.5, height: 16, marginLeft: 3, borderRadius: 1, background: AMBER, flexShrink: 0 }} />}
    </div>
  )
}

function Kept({ count }) {
  return (
    <div style={{ display: 'flex', alignItems: 'center', gap: 8, height: 32, padding: '0 14px 0 12px', borderRadius: 16, background: '#141518', boxShadow: '0 0 0 1px #2C2E34, 0 12px 30px #00000080', fontSize: 13, color: INK, whiteSpace: 'nowrap' }}>
      <svg width="12" height="12" viewBox="0 0 12 12" aria-hidden><path d="M2.5 6.3 5 8.6 9.6 3.6" fill="none" stroke={AMBER} strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" /></svg>
      Kept
      <span style={{ color: '#7C7E85' }}>· {count} today</span>
    </div>
  )
}

/* ───────────────────────── The agent ───────────────────────── */

const MONO = '"Geist Mono", ui-monospace, monospace'

/**
 * Your agent's terminal, beside the doc rather than over it. It doesn't come forward or ask
 * for you: it reads what you dropped while you keep writing, and it's there when you look.
 */
function Terminal({ m, beat, kept }) {
  const reduce = useReducedMotion()
  const forward = beat.i === 2
  const step = beat.agent
  const reveal = (n) => ({
    initial: false,
    animate: { opacity: step >= n ? 1 : 0, y: step >= n || reduce ? 0 : 4 },
    transition: { duration: step >= n ? 0.28 : 0.2, ease: EASE_OUT },
  })
  const text = kept?.text ?? THOUGHT
  const reply = kept?.mine
    ? 'You dropped this mid-focus. Want me to put it on today’s list, or keep it for your weekly review?'
    : 'You dropped this mid-focus. They open at 9 tomorrow. Want me to put a call on your calendar for 9:15?'
  const typing = forward && beat.ask < ASK.length

  return (
    <motion.div
      initial={false}
      animate={{ opacity: forward ? 1 : 0.8 }}
      transition={{ duration: 0.45, ease: EASE_OUT }}
      style={{ position: 'absolute', left: m ? 384 : 544, top: 230, width: m ? 388 : 392, zIndex: 3, borderRadius: 12, overflow: 'clip', background: '#0C0D10', boxShadow: '0 0 0 1px #2A2C32, 0 30px 80px #000000A0' }}
    >
      <div style={{ height: 36, display: 'flex', alignItems: 'center', gap: 8, padding: '0 14px', borderBottom: '1px solid #1E2026' }}>
        <Bar w={11} h={11} r={6} /><Bar w={11} h={11} r={6} /><Bar w={11} h={11} r={6} />
        <span style={{ flex: 1, textAlign: 'center', color: '#6A6C73', fontFamily: MONO, fontSize: 12, lineHeight: '16px' }}>agent — ~/proposal</span>
      </div>
      <div style={{ padding: '20px 20px 26px', display: 'flex', flexDirection: 'column', gap: 16 }}>
        <p style={{ fontFamily: MONO, fontSize: 13, lineHeight: '20px', color: INK, display: 'flex', alignItems: 'center', whiteSpace: 'pre' }}>
          <span style={{ color: '#6A6C73' }}>&gt; </span>{forward ? ASK.slice(0, beat.ask) : ''}
          {(!forward || typing) && <span style={{ width: 7, height: 15, background: typing ? '#B4B6BC' : '#4A4C53', marginLeft: 1 }} />}
        </p>
        <motion.p {...reveal(2)} style={{ fontFamily: MONO, fontSize: 13, lineHeight: '20px', color: SKY }}>
          ⏺ <span style={{ color: '#B4B6BC' }}>pmdr notes --today --json</span>
        </motion.p>
        <motion.div {...reveal(3)} style={{ boxShadow: `inset 2px 0 0 ${AMBER}`, paddingLeft: 12, display: 'flex', flexDirection: 'column', gap: 4 }}>
          <span style={{ fontSize: 15, lineHeight: '20px', color: INK, overflowWrap: 'anywhere' }}>{text}</span>
          <span style={{ fontFamily: MONO, fontSize: 12, lineHeight: '16px', color: '#7C7E85' }}>during {PROJECT} · {hm(kept?.at ?? Date.now())}</span>
        </motion.div>
        <motion.p {...reveal(4)} style={{ fontSize: 14, lineHeight: '21px', color: '#B4B6BC' }}>{reply}</motion.p>
      </div>
    </motion.div>
  )
}

/* ───────────────────────── The story line ───────────────────────── */

/** One beat's hairline: full and dim behind, empty ahead, the current one fills in its accent. */
function Track({ w, i, current }) {
  const scaleX = useTransform(w.time, (t) => {
    const c = beatIndex(t)
    return i < c ? 1 : i > c ? 0 : Math.min(1, (t - START[i]) / BEATS[i].d)
  })
  return (
    <div style={{ height: 2, borderRadius: 1, background: '#23252B', overflow: 'hidden' }}>
      <motion.div style={{ height: '100%', borderRadius: 1, background: current ? BEATS[i].accent : '#4A4C53', scaleX, transformOrigin: '0 50%' }} />
    </div>
  )
}

/** All three beats, always on one line, so arriving mid-loop you still read the whole story. */
function StoryLine({ m, w, jump }) {
  const cur = w.beat.i
  return (
    <div data-story role="group" aria-label="The loop, in three beats"
      style={{ display: 'flex', flexWrap: m ? 'wrap' : 'nowrap', gap: m ? '12px 20px' : 28, paddingLeft: m ? 0 : 4 }}>
      {BEATS.map((b, i) => {
        const current = i === cur
        const [pre, acc, post] = b.parts
        return (
          <button key={i} className={`story-beat${current ? ' is-current' : ''}`} onClick={() => jump(i)}
            aria-current={current ? 'step' : undefined} aria-label={b.text}
            style={{ display: 'flex', flexDirection: 'column', gap: m ? 8 : 10, textAlign: 'left' }}>
            <span className="story-label" style={{ fontSize: m ? 17 : 20, lineHeight: m ? '24px' : '28px' }}>
              {pre}<span style={{ color: current ? b.accent : undefined, transition: 'color .2s ease-out' }}>{acc}</span>{post}
            </span>
            <Track w={w} i={i} current={current} />
          </button>
        )
      })}
    </div>
  )
}
