/**
 * The hero's faux desktop, played as a walkthrough: five chapters on a player-style bar.
 *
 * Everything on screen is a pure function of (chapter, ms into it): `beatAt` says what the
 * scene looks like at that moment, and a rAF clock advances the ms. That makes pausing,
 * jumping and the reduced-motion still frame the same thing: pick a point in time, draw it.
 * Smooth bits (lines being written, the chapter fill) read the clock as motion values, so
 * only discrete changes (a typed character, the panel opening) re-render.
 *
 * The scene runs on its own timer store, so restarting the session each loop never touches
 * the timer the rest of the page shares. Notes dropped with "/" and the ⌃⌥⌘P floating-timer
 * toggle are bridged in from the page so the hero still answers to them.
 */
import { useCallback, useEffect, useLayoutEffect, useRef, useState } from 'react'
import {
  AnimatePresence, motion, useInView, useMotionValue, useMotionValueEvent, useReducedMotion, useTransform,
} from 'motion/react'
import { EASE_OUT, useMobile } from './thread'
import { TimerProvider, useTimer } from './store'
import { CapturePanel, FloatingTimer, MenuBarItem, Popover } from './bezel'

const AMBER = '#F0B34A'
const SKY = '#9CC3E0'
const INK = '#EDEDEA'

const PROJECT = 'Project proposal'
const TIMER_PROJECT = 'Proposal' // the timer's short project name; the doc keeps its full title
const THOUGHT = 'Call the dentist back'

/** d: chapter length in ms. still: the moment drawn for it when motion is reduced. */
const CHAPTERS = [
  { label: 'Start a session', d: 4800, still: 4400 },
  { label: 'Get to work', d: 5200, still: 5200 },
  { label: 'Drop a thought', d: 5600, still: 2900 },
  { label: 'Back to it', d: 4600, still: 4600 },
  { label: 'Agent picks it up', d: 6400, still: 3000 },
]
const STILL = 2 // the reduced-motion frame, as in the design: mid-capture

/* ───────────────────────── The script ───────────────────────── */

// Keystroke times for the thought, at a human pace: a little uneven, a beat on each space.
const TYPE_AT = 1250
const KEYS = (() => {
  let t = 0
  return [...THOUGHT].map((ch, i) => (t += 46 + ((i * 37) % 5) * 10 + (ch === ' ' ? 50 : 0)))
})()
const RETURN_AT = 3300

/** The document: one paragraph already there, one written in chapter 2, one in chapter 4. */
const PARAS = [
  { ch: -1, lines: [100, 94, 98, 60] },
  { ch: 1, lines: [97, 91, 99, 42], from: 300, to: 4600 },
  { ch: 3, lines: [96, 88, 54], from: 400, to: 3900 },
]
// Each line gets a slice of its paragraph's window in proportion to its length: a steady hand.
for (const p of PARAS) {
  if (p.ch < 0) continue
  const total = p.lines.reduce((a, b) => a + b, 0)
  let at = p.from
  p.spans = p.lines.map((w) => {
    const len = ((p.to - p.from) * w) / total
    const span = [at, at + len]
    at += len
    return span
  })
}
const writingLine = (p, ms) => p.spans.findIndex(([a, b]) => ms >= a && ms < b)

/** What the scene shows at `ms` into chapter `c`. Plain data, compared by value. */
function beatAt(c, ms) {
  const b = {
    cursor: null, click: false, pop: false, timer: 'run', keys: 0, hint: false,
    cap: false, text: '', kept: c > 2, pill: false, writing: -1, agent: 0,
  }
  if (c === 0) {
    // The cursor goes up to the menu bar, opens pmdr, starts focus, and gets out of the way.
    b.timer = ms < 2600 ? 'idle' : 'run'
    b.pop = ms >= 1300 && ms < 3300
    if (ms >= 200 && ms < 3500) b.cursor = ms < 400 ? 'doc' : ms < 1700 ? 'item' : ms < 3400 ? 'start' : 'doc'
    b.click = (ms >= 1300 && ms < 1450) || (ms >= 2600 && ms < 2750)
  } else if (c === 1) {
    b.writing = writingLine(PARAS[1], ms)
  } else if (c === 2) {
    b.hint = ms >= 200 && ms < 4700
    b.keys = ms >= 600 && ms < 1000 ? (ms < 780 ? 1 : 2) : 0
    b.cap = ms >= 850 && ms < RETURN_AT
    b.text = THOUGHT.slice(0, KEYS.filter((k) => k <= ms - TYPE_AT).length)
    b.kept = ms >= RETURN_AT
    b.pill = ms >= RETURN_AT + 60 && ms < 4600
  } else if (c === 3) {
    b.writing = writingLine(PARAS[2], ms)
  } else {
    b.agent = ms < 500 ? 0 : ms < 1300 ? 1 : 2
  }
  return b
}

/* ───────────────────────── The clock ───────────────────────── */

function useWalkthrough(playing, reduce) {
  const first = reduce ? STILL : 0
  const [chapter, setChapter] = useState(first)
  const chap = useMotionValue(first)
  const elapsed = useMotionValue(reduce ? CHAPTERS[first].still : 0)

  useEffect(() => {
    if (!playing) return
    let id
    let last = null
    const loop = (ts) => {
      if (last != null) {
        let c = chap.get()
        // Clamp the step so a backgrounded tab doesn't skip a chapter on return.
        let e = elapsed.get() + Math.min(ts - last, 100)
        if (e >= CHAPTERS[c].d) {
          c = (c + 1) % CHAPTERS.length
          e = 0
          chap.set(c)
          setChapter(c)
        }
        elapsed.set(e)
      }
      last = ts
      id = requestAnimationFrame(loop)
    }
    id = requestAnimationFrame(loop)
    return () => cancelAnimationFrame(id)
  }, [playing, chap, elapsed])

  const jump = useCallback((i) => {
    elapsed.set(reduce ? CHAPTERS[i].still : 0)
    chap.set(i)
    setChapter(i)
  }, [reduce, chap, elapsed])

  // Turning reduced motion on mid-way lands on the still frame.
  useEffect(() => { if (reduce) jump(STILL) }, [reduce, jump])

  const [beat, setBeat] = useState(() => beatAt(chap.get(), elapsed.get()))
  const key = useRef(JSON.stringify(beat))
  const sync = () => {
    const b = beatAt(chap.get(), elapsed.get())
    const k = JSON.stringify(b)
    if (k !== key.current) { key.current = k; setBeat(b) }
  }
  useMotionValueEvent(elapsed, 'change', sync)
  useMotionValueEvent(chap, 'change', sync)

  return { chapter, chap, elapsed, beat, jump }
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

  // The menu-bar popover: opened by the script, or by you. Yours holds the walkthrough.
  const [menu, setMenu] = useState(null) // null | 'script' | 'user'
  // Today's notes, opened from the capture box's "N today". Also holds the walkthrough while open.
  const [log, setLog] = useState(false)
  const closeMenu = useCallback(() => setMenu(null), [])

  // Touching the scene holds the walkthrough; it picks up again after a quiet spell.
  const [held, setHeld] = useState(false)
  const holdTimer = useRef(null)
  useEffect(() => () => clearTimeout(holdTimer.current), [])
  const hold = () => {
    setHeld(true)
    clearTimeout(holdTimer.current)
    holdTimer.current = setTimeout(() => setHeld(false), 6000)
  }

  const playing = inView && !reduce && !held && menu !== 'user' && !log && !page.overlay
  const w = useWalkthrough(playing, reduce)
  const { beat } = w
  useEffect(() => { if (!beat.cap) setLog(false) }, [beat.cap])

  const jump = (i) => {
    clearTimeout(holdTimer.current)
    setHeld(false)
    w.jump(i)
  }

  // The session is on the proposal.
  useEffect(() => { t.dispatch({ type: 'add-project', name: TIMER_PROJECT }) }, [])

  // Keep the timer where the script says it is: idle before the click in chapter 1, running after.
  // Re-checked on every chapter, so a session you stopped mid-way comes back on the next one.
  useEffect(() => {
    if (beat.timer === 'idle') { if (!t.idle) t.dispatch({ type: 'stop' }) }
    else if (t.idle) { t.dispatch({ type: 'project', name: TIMER_PROJECT }); t.dispatch({ type: 'primary' }) }
  }, [beat.timer, w.chapter])

  useEffect(() => {
    if (beat.pop) setMenu((v) => v ?? 'script')
    else setMenu((v) => (v === 'script' ? null : v))
  }, [beat.pop])

  // Return keeps the thought, once; the time it was kept is what the agent sees later.
  const keptAt = useRef(null)
  useEffect(() => {
    if (!beat.kept || keptAt.current) return
    keptAt.current = Date.now()
    t.dispatch({ type: 'note', text: THOUGHT })
  }, [beat.kept])

  // Bridges from the page: notes you drop with "/" land here too; ⌃⌥⌘P shows and hides the timer.
  const lastAt = useRef(Math.max(0, ...page.notes.map((n) => n.at)))
  useEffect(() => {
    const fresh = page.notes.filter((n) => n.at > lastAt.current)
    if (!fresh.length) return
    lastAt.current = Math.max(...fresh.map((n) => n.at))
    fresh.forEach((n) => t.dispatch({ type: 'note', text: n.text }))
  }, [page.notes])
  const pageFloating = useRef(page.floating)
  useEffect(() => {
    if (pageFloating.current === page.floating) return
    pageFloating.current = page.floating
    t.dispatch({ type: 'floating', value: page.floating })
  }, [page.floating])
  const setFloating = (value) => { t.dispatch({ type: 'floating', value }); page.dispatch({ type: 'floating', value }) }

  const screen = (
    <Screen m={m} w={w} beat={beat} menu={menu} setMenu={setMenu} closeMenu={closeMenu}
      keptAt={keptAt.current} setFloating={setFloating} jump={jump} log={log} setLog={setLog} />
  )
  const onPointerDownCapture = (e) => { if (!e.target.closest('[data-chapters]')) hold() }

  if (!m) {
    return (
      <div ref={root} onPointerDownCapture={onPointerDownCapture} style={{ flex: '1 0 980px', minWidth: 0 }}>
        {screen}
      </div>
    )
  }
  return (
    <div ref={root} onPointerDownCapture={onPointerDownCapture} style={{ display: 'flex', flexDirection: 'column', gap: 16 }}>
      <Scaled>{screen}</Scaled>
      <MobileChapters w={w} jump={jump} />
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

/* ───────────────────────── The desktop ───────────────────────── */

function Screen({ m, w, beat, menu, setMenu, closeMenu, keptAt, setFloating, jump, log, setLog }) {
  const t = useTimer()
  const clock = useClock()
  const screenRef = useRef(null)
  const itemRef = useRef(null)
  const [nudge, setNudge] = useState(0) // bumps the menu-bar item when a thought lands
  useEffect(() => { setNudge((n) => n + 1) }, [t.count])

  // Where the menu-bar item sits, for the cursor. The screen runs to the viewport edge, so measure.
  const [itemX, setItemX] = useState(m ? 520 : 700)
  useLayoutEffect(() => {
    const s = screenRef.current
    const measure = () => {
      if (!itemRef.current) return
      const a = s.getBoundingClientRect()
      const b = itemRef.current.getBoundingClientRect()
      const k = a.width / s.offsetWidth || 1
      setItemX((b.left + b.width / 2 - a.left) / k)
    }
    measure()
    const ro = new ResizeObserver(measure)
    ro.observe(s)
    ro.observe(itemRef.current.parentElement) // the button remounts on each nudge; its wrapper doesn't
    return () => ro.disconnect()
  }, [m])
  const spots = { doc: [440, 330], item: [itemX - 2, 13], start: [itemX - 34, 344] }

  return (
    <motion.div
      ref={screenRef}
      initial={m ? { opacity: 0 } : { opacity: 0, x: 48 }}
      animate={{ opacity: 1, x: 0 }}
      transition={{ duration: 1, ease: EASE_OUT, delay: 0.15 }}
      style={{
        position: 'relative', width: m ? 800 : '100%', height: m ? 640 : 700, overflow: 'clip',
        borderRadius: m ? 0 : '20px 0 0 20px', boxShadow: m ? 'none' : '0 0 0 1px #23252b',
        backgroundImage: 'radial-gradient(ellipse 120% 90% at 70% 0%, #1e2128 0%, #121418 55%, #0e0f12 100%)',
      }}
    >
      {/* Menu bar */}
      <div style={{ position: 'absolute', inset: '0 0 auto 0', height: 30, zIndex: 5, background: '#0b0c0fcc', display: 'flex', alignItems: 'center', justifyContent: 'space-between', padding: `0 ${m ? 40 : 140}px 0 ${m ? 38 : 18}px`, fontSize: 13 }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 18 }}>
          <Bar w={12} h={12} /> <b style={{ fontWeight: 590 }}>Docs</b> <Bar w={28} /> <Bar w={28} /> <Bar w={34} />
        </div>
        <div style={{ display: 'flex', alignItems: 'center', gap: 18 }}>
          <div style={{ position: 'relative' }}>
            <motion.button
              ref={itemRef}
              key={nudge}
              onClick={() => setMenu((v) => (v ? null : 'user'))}
              initial={nudge > 1 ? { scale: 1.14 } : false}
              animate={{ scale: 1 }}
              transition={{ type: 'spring', duration: 0.45, bounce: 0.45 }}
              style={{ display: 'flex', alignItems: 'center', height: 22, padding: '0 7px', margin: '0 -7px', borderRadius: 5, background: menu ? '#ffffff1f' : 'transparent', transition: 'background-color .15s ease-out' }}
              aria-label="pmdr"
              aria-expanded={!!menu}
              data-popover-toggle
            >
              <MenuBarItem />
            </motion.button>
            <AnimatePresence>{menu && <Popover close={closeMenu} />}</AnimatePresence>
          </div>
          <Bar w={16} h={8} /> <Bar w={16} h={8} /> <span style={{ fontVariantNumeric: 'tabular-nums' }}>{clock}</span>
        </div>
      </div>

      <Doc w={w} beat={beat} />

      {/* ⌥ Space, then the capture box */}
      <AnimatePresence>
        {beat.hint && (
          <motion.div key="keys" initial={{ opacity: 0, y: 4 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0, transition: { duration: 0.2 } }}
            transition={{ duration: 0.25, ease: EASE_OUT }}
            style={{ position: 'absolute', left: 72, top: 290, zIndex: 2 }}>
            <Keycaps pressed={beat.keys} />
          </motion.div>
        )}
      </AnimatePresence>
      <AnimatePresence>
        {beat.cap && (
          <motion.div key="capture" initial={{ opacity: 0 }} animate={{ opacity: 1, transition: { duration: 0.15 } }} exit={{ opacity: 0, transition: { duration: 0.1 } }}
            style={{ position: 'absolute', left: 72, top: 344, zIndex: 4 }}>
            <CapturePanel demo large value={beat.text} expanded={log} onToggle={() => setLog((x) => !x)} />
          </motion.div>
        )}
      </AnimatePresence>
      <AnimatePresence>
        {beat.pill && (
          <motion.div key="kept" initial={{ opacity: 0, y: 4 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0, transition: { duration: 0.2 } }}
            transition={{ duration: 0.2, ease: EASE_OUT }}
            style={{ position: 'absolute', left: 72, top: 360, zIndex: 2 }}>
            <Kept count={t.count} />
          </motion.div>
        )}
      </AnimatePresence>

      {/* Floating timer: hover it, drag it, right-click it */}
      <AnimatePresence>
        {t.floating && (
          <FloatingTimer key="floating" dragRef={screenRef} onHide={() => setFloating(false)}
            style={{ left: m ? 470 : 520, top: m ? 460 : 450 }} />
        )}
      </AnimatePresence>
      <AnimatePresence>
        {!t.floating && (
          <motion.button key="hint" initial={{ opacity: 0 }} animate={{ opacity: 1, transition: { delay: 0.4 } }} exit={{ opacity: 0 }}
            onClick={() => setFloating(true)}
            style={{ position: 'absolute', right: m ? 60 : 160, bottom: m ? 28 : 12, fontSize: 12, color: '#6e7078' }}>
            <kbd className="kbd">⌃⌥⌘P</kbd> brings the timer back
          </motion.button>
        )}
      </AnimatePresence>

      <AnimatePresence>
        {beat.agent > 0 && <AgentCard key="agent" m={m} step={beat.agent} at={keptAt} />}
      </AnimatePresence>

      {!m && <Chapters w={w} jump={jump} />}
      <Cursor spot={beat.cursor && spots[beat.cursor]} click={beat.click} />
    </motion.div>
  )
}

const Bar = ({ w, h = 6, r = 3 }) => <div style={{ width: w, height: h, borderRadius: r, background: '#3a3c42', flexShrink: 0 }} />

/** The proposal being written. Lines grow under a caret as the chapter's clock runs. */
function Doc({ w, beat }) {
  return (
    <div style={{ position: 'absolute', left: 40, top: 72, width: 680, height: 660, background: '#17181c', borderRadius: 12, boxShadow: '0 0 0 1px #2a2c32, 0 24px 60px #00000080' }}>
      <div style={{ height: 44, display: 'flex', alignItems: 'center', gap: 8, padding: '0 16px', borderBottom: '1px solid #222429' }}>
        <Bar w={12} h={12} r={6} /><Bar w={12} h={12} r={6} /><Bar w={12} h={12} r={6} />
        <span style={{ flex: 1, textAlign: 'center', color: '#8a8c93', fontSize: 13, fontFamily: 'Inter, system-ui' }}>{PROJECT}</span>
      </div>
      <div style={{ padding: '56px 120px', display: 'flex', flexDirection: 'column', gap: 14 }}>
        <p style={{ fontSize: 26, lineHeight: '32px', fontWeight: 600, fontFamily: 'Inter, system-ui', color: INK }}>{PROJECT}</p>
        <div style={{ height: 8 }} />
        {PARAS.map((p, pi) => (
          <motion.div key={pi} initial={false} animate={{ opacity: w.chapter >= p.ch ? 1 : 0 }} transition={{ duration: 0.3, ease: EASE_OUT }}
            style={{ display: 'flex', flexDirection: 'column', gap: 14, marginTop: pi ? 14 : 0 }}>
            {p.lines.map((width, li) => (
              <DocLine key={li} p={p} li={li} width={width} w={w} caret={p.ch === w.chapter && beat.writing === li} />
            ))}
          </motion.div>
        ))}
      </div>
    </div>
  )
}

function DocLine({ p, li, width, w, caret }) {
  const pct = useTransform([w.chap, w.elapsed], ([c, e]) => {
    if (p.ch < 0 || c !== p.ch) return `${width}%`
    const [a, b] = p.spans[li]
    return `${width * Math.min(1, Math.max(0, (e - a) / (b - a)))}%`
  })
  return (
    <div style={{ display: 'flex', alignItems: 'center', height: 9 }}>
      <motion.div style={{ width: pct, height: 9, borderRadius: 5, background: '#2a2c32', flexShrink: 0 }} />
      {caret && <span style={{ width: 1.5, height: 16, marginLeft: 3, borderRadius: 1, background: AMBER, flexShrink: 0 }} />}
    </div>
  )
}

function Keycaps({ pressed }) {
  const key = (label, down, pad) => (
    <motion.span
      initial={false}
      animate={{
        y: down ? 1.5 : 0,
        backgroundColor: down ? '#26282E' : '#1C1E23',
        boxShadow: down ? '0 0 0 1px #44464D, 0 0.5px 0 #0B0C0F' : '0 0 0 1px #34363D, 0 2px 0 #0B0C0F',
      }}
      transition={{ duration: 0.08 }}
      style={{ display: 'block', borderRadius: 7, padding: `6px ${pad}px`, fontSize: 14, lineHeight: '16px', color: INK }}
    >
      {label}
    </motion.span>
  )
  return (
    <div style={{ display: 'flex', alignItems: 'center', gap: 6, padding: '6px 14px 6px 6px', background: '#0E0F12', borderRadius: 10, boxShadow: '0 0 0 1px #26282E', whiteSpace: 'nowrap' }}>
      {key('⌥', pressed >= 1, 10)}
      {key('Space', pressed >= 2, 12)}
      <span style={{ paddingLeft: 6, fontSize: 13, lineHeight: '16px', color: '#B4B6BC' }}>A thought comes up. Type it, hit return, keep working.</span>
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

/** Later: your agent reads what you dropped, with where you were when you dropped it. */
function AgentCard({ m, step, at }) {
  return (
    <motion.div
      initial={{ opacity: 0, y: -8 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0, transition: { duration: 0.2 } }}
      transition={{ duration: 0.3, ease: EASE_OUT }}
      style={{ position: 'absolute', top: 46, left: m ? 410 : 500, width: 340, zIndex: 4, borderRadius: 14, background: '#141518', boxShadow: '0 0 0 1px #2C2E34, 0 30px 70px #000000a0', padding: '14px 16px 16px', display: 'flex', flexDirection: 'column', gap: 12 }}
    >
      <div style={{ display: 'flex', alignItems: 'center', gap: 8, fontSize: 12, lineHeight: '16px', color: '#9A9CA3' }}>
        <span style={{ width: 8, height: 8, borderRadius: 4, background: SKY, flexShrink: 0 }} />
        <span style={{ color: INK, fontWeight: 590 }}>Your agent</span>
        <span>picked up a note</span>
      </div>
      <motion.div initial={false} animate={{ opacity: step >= 2 ? 1 : 0, y: step >= 2 ? 0 : 4 }} transition={{ duration: 0.25, ease: EASE_OUT }}
        style={{ boxShadow: `inset 2px 0 0 ${AMBER}`, paddingLeft: 12, display: 'flex', flexDirection: 'column', gap: 4 }}>
        <span style={{ fontSize: 15, lineHeight: '20px', color: INK }}>{THOUGHT}</span>
        <span style={{ fontSize: 12, lineHeight: '16px', color: '#7C7E85' }}>during {PROJECT} · {hm(at ?? Date.now())}</span>
      </motion.div>
    </motion.div>
  )
}

/** A macOS arrow. Its tip is the point it's at. */
function Cursor({ spot, click }) {
  const [x, y] = spot ?? [440, 330]
  const move = { duration: 0.75, ease: [0.45, 0, 0.2, 1] }
  return (
    <motion.div
      aria-hidden
      initial={false}
      animate={{ x, y, opacity: spot ? 1 : 0, scale: click ? 0.86 : 1 }}
      transition={{ x: move, y: move, opacity: { duration: 0.2 }, scale: { duration: 0.1 } }}
      style={{ position: 'absolute', left: 0, top: 0, zIndex: 10, pointerEvents: 'none', transformOrigin: '1px 1px' }}
    >
      <svg width="17" height="24" viewBox="0 0 17 24" style={{ display: 'block', filter: 'drop-shadow(0 1px 2px #00000080)' }}>
        <path d="M1 1v18.5l4.6-4.3 3 6.9 3-1.3-3-6.8h6.3z" fill="#111" stroke="#fff" strokeWidth="1.2" strokeLinejoin="round" />
      </svg>
    </motion.div>
  )
}

/* ───────────────────────── The chapter bar ───────────────────────── */

/** One chapter's fill: full behind, empty ahead, the current one tracks the clock. */
function Fill({ w, i }) {
  const scaleX = useTransform([w.chap, w.elapsed], ([c, e]) => (i < c ? 1 : i > c ? 0 : Math.min(1, e / CHAPTERS[i].d)))
  return (
    <div style={{ height: 3, borderRadius: 2, background: '#2A2C32', overflow: 'hidden' }}>
      <motion.div style={{ height: '100%', background: AMBER, borderRadius: 2, scaleX, transformOrigin: '0 50%' }} />
    </div>
  )
}

const state = (i, c) => (i < c ? 'past' : i === c ? 'current' : 'next')

function Chapters({ w, jump }) {
  return (
    <div data-chapters role="group" aria-label="Walkthrough chapters"
      style={{ position: 'absolute', left: 40, top: 604, width: 800, zIndex: 4, display: 'flex', gap: 10, padding: '14px 16px', borderRadius: 14, background: '#0E0F12E6', boxShadow: '0 0 0 1px #26282E' }}>
      {CHAPTERS.map((c, i) => (
        <button key={i} className={`wt-chapter is-${state(i, w.chapter)}`} onClick={() => jump(i)}
          aria-current={i === w.chapter ? 'step' : undefined}
          style={{ flex: '1 1 0', minWidth: 0, display: 'flex', flexDirection: 'column', gap: 8, textAlign: 'left' }}>
          <Fill w={w} i={i} />
          <span className="wt-label">{i + 1}{'\u2002'}{c.label}</span>
        </button>
      ))}
    </div>
  )
}

/** Under the scaled screen on phones: the bar at real size, with the current chapter's name. */
function MobileChapters({ w, jump }) {
  return (
    <div data-chapters role="group" aria-label="Walkthrough chapters" style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
      <div style={{ display: 'flex', gap: 6 }}>
        {CHAPTERS.map((c, i) => (
          <button key={i} onClick={() => jump(i)} aria-label={`${i + 1}. ${c.label}`} aria-current={i === w.chapter ? 'step' : undefined}
            style={{ flex: '1 1 0', padding: '10px 0' }}>
            <Fill w={w} i={i} />
          </button>
        ))}
      </div>
      <p className="wt-mobile-label" aria-live="polite">
        <span style={{ color: '#6A6C73' }}>{w.chapter + 1}/{CHAPTERS.length}</span>{'\u2002'}{CHAPTERS[w.chapter].label}
      </p>
    </div>
  )
}
