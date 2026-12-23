/**
 * The hero's faux desktop: one doc you're writing, the capture box over it, and a story line
 * under the screen that tells the whole loop in three beats.
 *
 *   ⌥⇧ Space, drop it.  →  It's kept.  →  Your agent picks it up.
 *
 * Everything on screen is a pure function of one clock, `time` (ms into the loop): `beatAt`
 * says what the scene looks like at that moment, and a rAF loop advances it. Pausing, jumping
 * to a beat and the reduced-motion still frame are all the same thing: pick a time, draw it.
 * Smooth bits (lines being written, the story-line tracks) read the clock as motion values, so
 * only discrete changes (a typed character, the box opening) re-render.
 *
 * The agent never takes the stage: it shows up as a result, one sky line under your note in
 * pmdr's own list, the next time you look. The capture box is live: click it (or press
 * ⌥⇧ Space) and type, and your thought is the one the agent picks up. Notes dropped with "/" anywhere on the page land here the same way.
 *
 * The scene runs on its own timer store, so the demo's note coming and going each loop never
 * touches the notes the rest of the page shares.
 */
import { useCallback, useEffect, useLayoutEffect, useRef, useState } from 'react'
import { AnimatePresence, motion, useInView, useMotionValue, useMotionValueEvent, useReducedMotion, useTransform } from 'motion/react'
import { EASE_OUT, useMobile, usePhone, useStacked } from './thread'
import { TimerProvider, useTimer } from './store'
import { CapturePanel, MenuBarItem, Popover } from './bezel'

const AMBER = '#F0B34A'
const SKY = '#9CC3E0'
const INK = '#EDEDEA'

const PROJECT = 'Proposal'
const THOUGHT = 'Call the dentist back'

/** The story line. Amber is you, sky is the agent. d: beat length in ms. phone: one line each, and no keys to press. */
const BEATS = [
  { d: 3400, accent: AMBER, text: '⌥⇧ Space, drop it.', parts: ['', '⌥⇧ Space', ', drop it.'], phone: ['', 'Drop it.', ''] },
  { d: 2600, accent: AMBER, text: 'It’s kept.', parts: ['It’s ', 'kept.', ''] },
  { d: 5000, accent: SKY, text: 'Your agent picks it up.', parts: ['Your agent ', 'picks it up.', ''], phone: ['Agent’s ', 'on it.', ''] },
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

// Back to the doc once it's kept: the next paragraph writes on.
const PARA = { lines: [96, 88, 54], from: START[1] + 450, to: START[2] + 150 }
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
  // look: later, the box is open on today's notes. done: your agent's line is under your note.
  const b = { i, cap: i === 0, text: '', pill: false, para: t >= PARA.from, writing: -1, look: false, list: false, done: false }
  if (i === 0) b.text = TYPED + THOUGHT.slice(TYPED.length, TYPED.length + KEYS.filter((k) => k <= ms).length)
  if (i === 1) b.pill = ms >= 120 && ms < 2000
  b.writing = PARA.spans.findIndex(([a, z]) => t >= a && t < z)
  if (i === 2) {
    b.look = ms >= 400
    b.list = ms >= 700
    b.done = ms >= 1600
  }
  return b
}

/* ───────────────────────── The clock ───────────────────────── */

/** The script's ms run at this rate: 0.75 plays the 11s script over ~14.7s, which reads at a calmer pace. */
const PACE = 0.75

function useWalkthrough(playing, reduce) {
  const time = useMotionValue(reduce ? restAt(2) : 0)

  useEffect(() => {
    if (!playing) return
    let id
    let last = null
    const loop = (ts) => {
      // Clamp the step so a backgrounded tab doesn't skip a beat on return.
      if (last != null) time.set((time.get() + Math.min(ts - last, 100) * PACE) % TOTAL)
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


function Walkthrough({ page }) {
  const m = useMobile()
  const stacked = useStacked()
  const phone = usePhone()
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
  const open = beat.cap || beat.look
  useEffect(() => { if (!open) setLog(false) }, [open])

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

  // ⌥⇧ Space, as the story line says, while the hero is on screen. Captures, so it runs before
  // (and stops) the page-wide capture box, which answers the same keys further down.
  useEffect(() => {
    if (!inView || m) return
    const onKey = (e) => {
      if (!e.altKey || !e.shiftKey || e.code !== 'Space' || e.metaKey || e.ctrlKey) return
      if (e.target.closest?.('input, textarea, [contenteditable="true"]')) return
      e.preventDefault()
      e.stopPropagation()
      goLive()
    }
    window.addEventListener('keydown', onKey, true)
    return () => window.removeEventListener('keydown', onKey, true)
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
    <Screen m={stacked} phone={phone} height={phone ? PHONE.h : stacked ? 640 : height} w={w} beat={beat} menu={menu} setMenu={setMenu} log={log} setLog={setLog}
      live={live} draft={draft} setDraft={setDraft} goLive={goLive} submit={submit} cancel={cancel} kept={kept} />
  )
  const story = <StoryLine m={m} phone={phone} w={w} jump={jump} />
  const onPointerDownCapture = (e) => { if (!e.target.closest('[data-story]')) hold() }

  return (
    <div ref={root} onPointerDownCapture={onPointerDownCapture}
      style={stacked ? { display: 'flex', flexDirection: 'column', gap: m ? 20 : 28, width: '100%', maxWidth: 760 } : { flex: '1 1 0', minWidth: 0, display: 'flex', flexDirection: 'column', gap: 28 }}>
      {phone ? <Bleed>{screen}</Bleed> : stacked ? <Scaled>{screen}</Scaled> : <Fit height={height}>{screen}</Fit>}
      {story}
    </div>
  )
}

/** Stacked, the desktop is cropped to the interesting middle and scaled to fit (never up); it all still works. */
function Scaled({ children }) {
  const outer = useRef(null)
  const [scale, setScale] = useState(1)
  useLayoutEffect(() => {
    const el = outer.current
    const ro = new ResizeObserver(() => setScale(Math.min(1, el.offsetWidth / 760)))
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
 * On a phone the whole desktop would be too small to read, so it's a smaller one seen closer:
 * the doc fills it, the box nearly spans it, and it runs past the page's margins to both edges.
 */
const PHONE = { w: 520, h: 480, boxX: 20, boxY: 168 }
function Bleed({ children }) {
  const outer = useRef(null)
  const [scale, setScale] = useState(() => window.innerWidth / PHONE.w)
  useLayoutEffect(() => {
    const el = outer.current
    const ro = new ResizeObserver(() => setScale(el.offsetWidth / PHONE.w))
    ro.observe(el)
    return () => ro.disconnect()
  }, [])
  return (
    <div ref={outer} style={{ marginInline: -20, height: PHONE.h * scale, overflow: 'hidden', boxShadow: '0 -1px #23252b, 0 1px #23252b', position: 'relative' }}>
      <div style={{ position: 'absolute', left: 0, top: 0, transform: `scale(${scale})`, transformOrigin: '0 0' }}>{children}</div>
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
 * On desktop the screen runs to the viewport edge. When the column is too narrow to show the
 * whole doc (it ends at x 752), the desktop scales down rather than cutting it off.
 */
const FIT_WIDTH = 800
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

function Screen({ m, phone, height, w, beat, menu, setMenu, log, setLog, live, draft, setDraft, goLive, submit, cancel, kept }) {
  const t = useTimer()
  const clock = useClock()
  const boxX = phone ? PHONE.boxX : BOX_X
  const boxY = phone ? PHONE.boxY : BOX_Y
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
        position: 'relative', width: phone ? PHONE.w : m ? 800 : '100%', height, overflow: 'clip',
        borderRadius: m ? 0 : '20px 0 0 20px', boxShadow: m ? 'none' : '0 0 0 1px #23252b',
        backgroundImage: 'radial-gradient(ellipse 120% 90% at 70% 0%, #1e2128 0%, #121418 55%, #0e0f12 100%)',
      }}
    >
      {/* Menu bar */}
      <div style={{ position: 'absolute', inset: '0 0 auto 0', height: 30, zIndex: 6, background: '#0b0c0fcc', display: 'flex', alignItems: 'center', justifyContent: 'space-between', padding: phone ? '0 20px' : `0 ${m ? 40 : 140}px 0 ${m ? 38 : 18}px`, fontSize: 13 }}>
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

      <Doc w={w} beat={beat} phone={phone} />

      {/* The capture box: the demo typing, you, or later, open on today's notes */}
      <AnimatePresence>
        {(beat.cap || beat.look || live) && (
          <motion.div key="capture"
            initial={{ opacity: 0 }} animate={{ opacity: 1, scale: 1, transition: { duration: 0.15 } }}
            exit={{ opacity: 0, scale: 0.98, transition: { duration: 0.14 } }}
            ref={box}
            style={{ position: 'absolute', left: boxX, top: boxY, zIndex: 5 }}>
            {live ? (
              <CapturePanel value={draft} onChange={setDraft} onSubmit={submit} onCancel={cancel}
                expanded={log} onToggle={() => setLog((x) => !x)} />
            ) : (
              <div onClick={(e) => { if (!e.target.closest('button')) goLive() }} style={{ cursor: 'text' }}>
                <CapturePanel demo value={beat.text} expanded={log || beat.list} onToggle={() => setLog((x) => !x)}
                  annotate={(n) => beat.done && n.id === kept?.id && <AgentLine mine={kept.mine} />} />
              </div>
            )}
          </motion.div>
        )}
      </AnimatePresence>
      <AnimatePresence>
        {beat.pill && !live && (
          <motion.div key="kept" initial={{ opacity: 0, y: 4 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0, transition: { duration: 0.25 } }}
            transition={{ duration: 0.2, ease: EASE_OUT }}
            style={{ position: 'absolute', left: boxX, top: boxY + 8, zIndex: 5 }}>
            <Kept count={t.count} />
          </motion.div>
        )}
      </AnimatePresence>
    </motion.div>
  )
}

// The doc fills the screen; the box sits over its middle, as the real panel does.
const DOC_W = 720
const BOX_X = 32 + (DOC_W - 480) / 2
const BOX_Y = 240

const Bar = ({ w, h = 6, r = 3 }) => <div style={{ width: w, height: h, borderRadius: r, background: '#3a3c42', flexShrink: 0 }} />

/** The proposal being written. Once your thought is kept, the next paragraph grows under a caret. */
function Doc({ w, beat, phone }) {
  const line = (width, k) => <div key={k} style={{ width: `${width}%`, height: 9, borderRadius: 5, background: '#2a2c32', flexShrink: 0 }} />
  return (
    <div style={{ position: 'absolute', ...(phone ? { left: 0, top: 30, width: PHONE.w } : { left: 32, top: 62, width: DOC_W, borderRadius: 12 }), height: 600, zIndex: 1, background: '#17181c', boxShadow: '0 0 0 1px #2a2c32, 0 24px 60px #00000080' }}>
      <div style={{ height: 44, display: 'flex', alignItems: 'center', gap: 8, padding: '0 16px', borderBottom: '1px solid #222429' }}>
        <Bar w={12} h={12} r={6} /><Bar w={12} h={12} r={6} /><Bar w={12} h={12} r={6} />
        <span style={{ flex: 1, textAlign: 'center', color: '#8a8c93', fontSize: 13, fontFamily: 'Inter, system-ui' }}>{PROJECT}</span>
      </div>
      <div style={{ padding: phone ? '32px 36px' : '48px 96px', display: 'flex', flexDirection: 'column', gap: 14 }}>
        <p style={{ fontSize: 26, lineHeight: '32px', fontWeight: 600, fontFamily: 'Inter, system-ui', color: INK }}>{PROJECT}</p>
        <div style={{ height: 8 }} />
        {[100, 94, 98, 60].map(line)}
        <div style={{ height: 14 }} />
        {(phone ? [97, 42] : [97, 91, 99, 42]).map(line)}
        <motion.div initial={false} animate={{ opacity: beat.para ? 1 : 0 }} transition={{ duration: 0.3, ease: EASE_OUT }}
          style={{ display: 'flex', flexDirection: 'column', gap: 14, marginTop: 28 }}>
          {PARA.lines.map((width, li) => <DocLine key={li} li={li} width={width} w={w} caret={beat.writing === li} />)}
        </motion.div>
      </div>
    </div>
  )
}

/**
 * A line writing on. The full-width bar slides in from behind its own left edge, so nothing is laid
 * out per frame and its round end stays round; the caret slides along just ahead of it.
 */
function DocLine({ li, width, w, caret }) {
  const written = (t) => {
    if (t < PARA.from) return 1 // hidden then; full, so the loop's end fades out whole
    const [a, b] = PARA.spans[li]
    return Math.min(1, Math.max(0, (t - a) / (b - a)))
  }
  const bar = useTransform(w.time, (t) => `translateX(${(written(t) - 1) * 100}%)`)
  const tip = useTransform(w.time, (t) => `translateX(${written(t) * 100}%)`)
  return (
    <div style={{ position: 'relative', width: `${width}%`, height: 9 }}>
      <div style={{ height: 9, borderRadius: 5, overflow: 'hidden' }}>
        <motion.div style={{ height: 9, borderRadius: 5, background: '#2a2c32', transform: bar, willChange: 'transform' }} />
      </div>
      {caret && (
        <motion.div style={{ position: 'absolute', inset: 0, display: 'flex', alignItems: 'center', transform: tip, willChange: 'transform' }}>
          <span style={{ width: 1.5, height: 16, marginLeft: 3, borderRadius: 1, background: AMBER, flexShrink: 0 }} />
        </motion.div>
      )}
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

/** Your agent's result, under your note in pmdr's own list. A check, a few words, sky. */
function AgentLine({ mine }) {
  return (
    <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6, fontSize: 12, lineHeight: '16px', color: SKY }}>
      <svg width="12" height="12" viewBox="0 0 12 12" aria-hidden style={{ flexShrink: 0 }}>
        <motion.path d="M2.5 6.2 L5 8.5 L9.5 3.5" fill="none" stroke={SKY} strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round"
          initial={{ pathLength: 0 }} animate={{ pathLength: 1 }} transition={{ duration: 0.4, ease: EASE_OUT, delay: 0.15 }} />
      </svg>
      {mine ? 'Picked up by your agent' : 'Your agent booked it · Fri 9:00'}
    </span>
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
function StoryLine({ m, phone, w, jump }) {
  const cur = w.beat.i
  return (
    <div data-story role="group" aria-label="The loop, in three beats"
      style={m
        ? { display: 'grid', gridTemplateColumns: 'repeat(3, minmax(0, 1fr))', gap: 16 }
        : { display: 'flex', flexWrap: 'wrap', gap: '16px 28px', paddingLeft: 4 }}>
      {BEATS.map((b, i) => {
        const current = i === cur
        const parts = (phone && b.phone) || b.parts
        const [pre, acc, post] = parts
        return (
          <button key={i} className={`story-beat${current ? ' is-current' : ''}`} onClick={() => jump(i)}
            aria-current={current ? 'step' : undefined} aria-label={parts.join('')}
            style={{ display: 'flex', flexDirection: 'column', justifyContent: 'space-between', gap: m ? 8 : 10, textAlign: 'left' }}>
            <span className="story-label" style={{ fontSize: m ? 15 : 20, lineHeight: m ? '20px' : '28px', textWrap: 'balance' }}>
              {pre}<span style={{ color: current ? b.accent : undefined, transition: 'color .2s ease-out' }}>{acc}</span>{post}
            </span>
            <Track w={w} i={i} current={current} />
          </button>
        )
      })}
    </div>
  )
}
