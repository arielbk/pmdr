import { useEffect, useLayoutEffect, useRef, useState } from 'react'
import { AnimatePresence, motion, useInView, useReducedMotion } from 'motion/react'
import { EASE_OUT, useMobile } from './thread'
import { useTimer } from './store'
import { CapturePanel, FloatingTimer, MenuBarItem, Popover } from './bezel'

const AMBER = '#F0B34A'
const SKY = '#9CC3E0'

export function Ring({ size, r, stroke, frac, track = '#2a2c32', color = 'var(--amber)' }) {
  const c = 2 * Math.PI * r
  const mid = size / 2
  return (
    <svg width={size} height={size} viewBox={`0 0 ${size} ${size}`} style={{ flexShrink: 0, display: 'block' }}>
      <circle cx={mid} cy={mid} r={r} fill="none" stroke={track} strokeWidth={stroke} />
      <motion.circle
        cx={mid} cy={mid} r={r} fill="none" strokeWidth={stroke} strokeLinecap="round"
        transform={`rotate(-90 ${mid} ${mid})`}
        strokeDasharray={c}
        initial={false}
        animate={{ strokeDashoffset: c * (1 - frac), stroke: color }}
        transition={{ duration: 0.9, ease: 'linear', stroke: { duration: 0.4 } }}
      />
    </svg>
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

/* ───────────────────────── Hero screen ───────────────────────── */

const PHRASES = ['Book the car service for Friday', 'Reply to Sam with the staging creds', 'What if the invoices sent themselves?']

/** The demo capture: panel opens, a thought gets typed, Enter, and the panel is gone, like the app. */
function useCaptureLoop(active, reduce, dispatch) {
  const [st, setSt] = useState({ open: false, text: '' })
  useEffect(() => {
    if (!active) { setSt((s) => ({ ...s, open: false })); return }
    if (reduce) { setSt({ open: true, text: PHRASES[0] }); return }
    let dead = false
    const sleep = (ms) => new Promise((r) => setTimeout(r, ms))
    ;(async () => {
      let i = 0
      await sleep(1300)
      while (!dead) {
        const p = PHRASES[i % PHRASES.length]
        setSt({ open: true, text: '' })
        await sleep(520)
        for (let c = 1; c <= p.length && !dead; c++) {
          setSt((s) => ({ ...s, text: p.slice(0, c) }))
          await sleep(34 + Math.random() * 46 + (p[c - 1] === ' ' ? 40 : 0))
        }
        await sleep(650)
        if (dead) break
        setSt((s) => ({ ...s, open: false }))
        dispatch({ type: 'note', text: p })
        await sleep(4200)
        i++
      }
    })()
    return () => { dead = true }
  }, [active, reduce, dispatch])
  return st
}

/**
 * The faux desktop. On mobile it's cropped to the interesting middle and scaled to fit,
 * and everything inside keeps working.
 */
export function HeroScreen() {
  const m = useMobile()
  const outer = useRef(null)
  const [scale, setScale] = useState(1)
  useLayoutEffect(() => {
    if (!m) { setScale(1); return }
    const el = outer.current
    const ro = new ResizeObserver(() => setScale(el.offsetWidth / 760))
    ro.observe(el)
    return () => ro.disconnect()
  }, [m])

  const screen = <Screen m={m} />
  if (!m) return screen
  return (
    <div ref={outer} style={{ width: '100%', height: 640 * scale, overflow: 'hidden', borderRadius: 16, boxShadow: '0 0 0 1px #23252b', position: 'relative' }}>
      <div style={{ position: 'absolute', left: -20 * scale, top: 0, transform: `scale(${scale})`, transformOrigin: '0 0' }}>{screen}</div>
    </div>
  )
}

function Screen({ m }) {
  const ref = useRef(null)
  const inView = useInView(ref, { amount: 0.3 })
  const reduce = useReducedMotion()
  const t = useTimer()
  const [menu, setMenu] = useState(false)
  const cap = useCaptureLoop(inView && !menu && !t.overlay, reduce, t.dispatch)
  const clock = useClock()
  const [nudge, setNudge] = useState(0) // bumps the menubar item when a thought lands

  useEffect(() => { setNudge((n) => n + 1) }, [t.count])

  return (
    <motion.div
      ref={ref}
      initial={m ? { opacity: 0 } : { opacity: 0, x: 48 }}
      animate={{ opacity: 1, x: 0 }}
      transition={{ duration: 1, ease: EASE_OUT, delay: 0.15 }}
      style={{
        position: 'relative', width: m ? 800 : undefined, flex: m ? undefined : '1 0 980px', height: m ? 640 : 700, overflow: 'clip',
        borderRadius: m ? 0 : '20px 0 0 20px', boxShadow: m ? 'none' : '0 0 0 1px #23252b',
        backgroundImage: 'radial-gradient(ellipse 120% 90% at 70% 0%, #1e2128 0%, #121418 55%, #0e0f12 100%)',
      }}
    >
      {/* Menu bar */}
      <div style={{ position: 'absolute', inset: '0 0 auto 0', height: 30, zIndex: 5, background: '#0b0c0fcc', display: 'flex', alignItems: 'center', justifyContent: 'space-between', padding: `0 ${m ? 40 : 140}px 0 ${m ? 38 : 18}px`, fontSize: 13 }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 18 }}>
          <Bar w={12} h={12} /> <b style={{ fontWeight: 590 }}>Writer</b> <Bar w={28} /> <Bar w={28} /> <Bar w={34} />
        </div>
        <div style={{ display: 'flex', alignItems: 'center', gap: 18 }}>
          <div style={{ position: 'relative' }}>
            <motion.button
              key={nudge}
              onClick={() => setMenu((v) => !v)}
              initial={nudge > 1 ? { scale: 1.14 } : false}
              animate={{ scale: 1 }}
              transition={{ type: 'spring', duration: 0.45, bounce: 0.45 }}
              style={{ display: 'flex', alignItems: 'center', height: 22, padding: '0 7px', margin: '0 -7px', borderRadius: 5, background: menu ? '#ffffff1f' : 'transparent' }}
              aria-label="pmdr"
              aria-expanded={menu}
              data-popover-toggle
            >
              <MenuBarItem />
            </motion.button>
            <AnimatePresence>{menu && <Popover close={() => setMenu(false)} />}</AnimatePresence>
          </div>
          <Bar w={16} h={8} /> <Bar w={16} h={8} /> <span style={{ fontVariantNumeric: 'tabular-nums' }}>{clock}</span>
        </div>
      </div>

      {/* Work window */}
      <div style={{ position: 'absolute', left: 40, top: 72, width: 680, height: 660, background: '#17181c', borderRadius: 12, boxShadow: '0 0 0 1px #2a2c32, 0 24px 60px #00000080' }}>
        <div style={{ height: 44, display: 'flex', alignItems: 'center', gap: 8, padding: '0 16px', borderBottom: '1px solid #222429' }}>
          <Bar w={12} h={12} r={6} /><Bar w={12} h={12} r={6} /><Bar w={12} h={12} r={6} />
          <span style={{ flex: 1, textAlign: 'center', color: '#8a8c93', fontSize: 13, fontFamily: 'Inter, system-ui' }}>Lease letter</span>
        </div>
        <div style={{ padding: '56px 120px', display: 'flex', flexDirection: 'column', gap: 14 }}>
          <p style={{ fontSize: 20, lineHeight: '24px', fontFamily: 'Inter, system-ui', marginBottom: 8 }}>Dear Ms. Okafor,</p>
          {['100%', '94%', '98%', '60%'].map((w, i) => <Line key={i} w={w} />)}
          <div style={{ height: 14 }} />
          {['97%', '91%', '99%', '42%'].map((w, i) => <Line key={i} w={w} />)}
        </div>
      </div>

      {/* Demo capture panel: centred, a third of the way up, gone the moment Enter lands */}
      <AnimatePresence>
        {cap.open && (
          <motion.div
            key="capture"
            initial={{ opacity: 0 }}
            animate={{ opacity: 1, transition: { duration: 0.15 } }}
            exit={{ opacity: 0, transition: { duration: 0.1 } }}
            style={{ position: 'absolute', left: '50%', marginLeft: -240, top: m ? 190 : 200, width: 480, zIndex: 2 }}
          >
            <CapturePanel demo value={cap.text} />
          </motion.div>
        )}
      </AnimatePresence>

      {/* Floating timer: hover it, drag it, right-click it */}
      <AnimatePresence>
        {t.floating && (
          <FloatingTimer key="floating" dragRef={ref} onHide={() => t.dispatch({ type: 'floating', value: false })}
            style={{ left: m ? 470 : 560, top: m ? 460 : 480 }} />
        )}
      </AnimatePresence>
      <AnimatePresence>
        {!t.floating && (
          <motion.button key="hint" initial={{ opacity: 0 }} animate={{ opacity: 1, transition: { delay: 0.4 } }} exit={{ opacity: 0 }}
            onClick={() => t.dispatch({ type: 'floating', value: true })}
            style={{ position: 'absolute', right: m ? 60 : 160, bottom: 28, fontSize: 12, color: '#6e7078' }}>
            <kbd className="kbd">⌃⌥⌘P</kbd> brings the timer back
          </motion.button>
        )}
      </AnimatePresence>
    </motion.div>
  )
}

const Bar = ({ w, h = 6, r = 3 }) => <div style={{ width: w, height: h, borderRadius: r, background: '#3a3c42', flexShrink: 0 }} />
const Line = ({ w }) => <div style={{ width: w, height: 9, borderRadius: 5, background: '#2a2c32' }} />

/* ───────────────────────── Global capture: ⌃⌥⌘N (or /) anywhere ───────────────────────── */

const isCaptureKey = (e) => e.code === 'KeyN' && e.ctrlKey && e.altKey && e.metaKey
const isFloatingKey = (e) => e.code === 'KeyP' && e.ctrlKey && e.altKey && e.metaKey

/** The app's global hotkeys, scoped to the page: ⌃⌥⌘N captures, ⌃⌥⌘P toggles the floating timer. */
export function CaptureOverlay() {
  const t = useTimer()
  const [value, setValue] = useState('')
  const [expanded, setExpanded] = useState(false)
  const open = t.overlay
  const setOpen = (v) => {
    t.dispatch({ type: 'overlay', value: v })
    if (v) setExpanded(false) // each summon starts collapsed
  }

  useEffect(() => {
    const on = (e) => {
      const typing = ['INPUT', 'TEXTAREA'].includes(e.target.tagName)
      if ((isCaptureKey(e) || (e.key === '/' && !e.metaKey && !typing)) && !open) { e.preventDefault(); setOpen(true) }
      if (isFloatingKey(e)) { e.preventDefault(); t.dispatch({ type: 'floating' }) }
    }
    window.addEventListener('keydown', on)
    return () => window.removeEventListener('keydown', on)
  })

  return (
    <>
    {open && <div onPointerDown={() => setOpen(false)} style={{ position: 'fixed', inset: 0, zIndex: 80 }} />}
    <AnimatePresence>
      {open && (
        <motion.div
          key="panel"
          initial={{ opacity: 0 }}
          animate={{ opacity: 1, transition: { duration: 0.15 } }}
          exit={{ opacity: 0, transition: { duration: 0.1 } }}
          style={{ position: 'fixed', zIndex: 81, top: 'calc(33.3vh - 48px)', left: '50%', width: 'min(480px, calc(100vw - 32px))', transform: 'translateX(-50%)' }}
        >
          <CapturePanel
            value={value}
            onChange={setValue}
            onSubmit={(v) => { setOpen(false); t.dispatch({ type: 'note', text: v }); setValue('') }}
            onCancel={() => setOpen(false)}
            expanded={expanded}
            onToggle={() => setExpanded((x) => !x)}
          />
        </motion.div>
      )}
    </AnimatePresence>
    </>
  )
}

export function Ticker({ value }) {
  return (
    <span style={{ display: 'inline-block', position: 'relative', overflow: 'hidden', verticalAlign: 'bottom' }}>
      <AnimatePresence mode="popLayout" initial={false}>
        <motion.span key={value} style={{ display: 'inline-block' }}
          initial={{ y: 12, opacity: 0 }} animate={{ y: 0, opacity: 1 }} exit={{ y: -12, opacity: 0 }}
          transition={{ duration: 0.3, ease: EASE_OUT }}>
          {value}
        </motion.span>
      </AnimatePresence>
    </span>
  )
}

/* ───────────────────────── Seen: the ping stream ───────────────────────── */

const PINGS = [
  { c: SKY, t: 'Agent · PR is ready for your review' },
  { c: AMBER, t: 'Idea · what if the invoices sent themselves?' },
  { c: SKY, t: 'Agent · I need your input to continue' },
  { c: AMBER, t: 'Remember · book the car service' },
  { c: SKY, t: 'Agent · tests are failing on main' },
  { c: AMBER, t: 'Reply · Sam asked for the staging creds' },
  { c: SKY, t: 'Agent · deploy finished, 2 warnings' },
  { c: AMBER, t: 'Idea · let teammates see when I’m in focus' },
  { c: SKY, t: 'Agent · 3 files changed, want a look?' },
  { c: AMBER, t: 'Remember · water the plants' },
]
const OFFSETS = [0, 64, 24, 96, 40]
const FADES = [1, 1, 0.8, 0.6, 0.4]

/** Pings keep arriving. Click one to let it go. */
export function PingStream() {
  const m = useMobile()
  const ref = useRef(null)
  const inView = useInView(ref, { amount: 0.4 })
  const reduce = useReducedMotion()
  const [ids, setIds] = useState([])
  const nextId = useRef(5)
  const [first, setFirst] = useState(true)
  const [let_, setLet] = useState(0)

  useEffect(() => { if (inView && !ids.length && first) setIds([0, 1, 2, 3, 4]) }, [inView])
  useEffect(() => {
    if (!ids.length) return
    const id = setTimeout(() => setFirst(false), 1200)
    return () => clearTimeout(id)
  }, [ids.length > 0])

  useEffect(() => {
    if (!inView || reduce || !ids.length) return
    const id = setInterval(() => {
      setIds((cur) => {
        let n = nextId.current
        while (cur.includes(n % PINGS.length)) n++
        nextId.current = n + 1
        return [n % PINGS.length, ...cur].slice(0, 5)
      })
    }, 2600)
    return () => clearInterval(id)
  }, [inView, reduce, ids.length > 0])

  const dismiss = (id) => { setIds((cur) => cur.filter((x) => x !== id)); setLet((n) => n + 1) }
  const firstDelays = [0, 0.14, 0.25, 0.34, 0.41]

  return (
    <div ref={ref} style={{ display: 'flex', flexDirection: 'column', alignItems: 'flex-start', gap: m ? 10 : 14, minHeight: m ? 260 : 300, width: '100%' }}>
      <AnimatePresence mode="popLayout" initial={false}>
        {ids.map((id, i) => {
          const p = PINGS[id]
          return (
            <motion.button
              key={id}
              layout
              className="ping"
              onClick={() => dismiss(id)}
              whileHover={{ x: 4 }}
              whileTap={{ scale: 0.97 }}
              style={{ marginLeft: (OFFSETS[i] ?? 0) * (m ? 0.35 : 1), maxWidth: '100%', fontSize: m ? 14 : 15 }}
              initial={{ opacity: 0, y: -14, scale: 0.96 }}
              animate={{ opacity: FADES[i] ?? 0.4, y: 0, scale: 1 }}
              exit={{ opacity: 0, x: 80, y: -24, rotate: 4, scale: 0.9, transition: { duration: 0.4, ease: [0.4, 0, 1, 1] } }}
              transition={{ duration: 0.6, ease: EASE_OUT, delay: first && !reduce ? firstDelays[i] ?? 0 : 0, layout: { duration: 0.55, ease: EASE_OUT } }}
            >
              <span className="dot" style={{ background: p.c }} />
              <span style={{ overflow: 'hidden', textOverflow: 'ellipsis' }}>{p.t}</span>
            </motion.button>
          )
        })}
      </AnimatePresence>
      <AnimatePresence>
        {let_ > 0 && (
          <motion.span key="hint" initial={{ opacity: 0 }} animate={{ opacity: 1 }} style={{ fontSize: 13, color: '#6e7078', marginTop: 4 }}>
            {let_ === 1 ? 'Let it go. It’s kept.' : `${let_} let go. Feels good, right?`}
          </motion.span>
        )}
      </AnimatePresence>
    </div>
  )
}

/* ───────────────────────── Step 1: pick one thing ───────────────────────── */

/** The floating timer's pill, held open: the project picker and controls are the real ones. */
export function TimerPill() {
  return <FloatingTimer pinned />
}

/* ───────────────────────── Step 2: get it out of your head ───────────────────────── */

const DEMO = 'Book the car service for Friday'

/**
 * The capture panel. In the app Enter saves and the panel goes away; here it stays put (a
 * panel blinking out mid-page reads as broken) and the line lifts out of the field instead.
 * The demo then opens today's notes (⌘/) so you can see where the thought went.
 */
export function CaptureField() {
  const ref = useRef(null)
  const inView = useInView(ref, { once: true, amount: 0.8 })
  const reduce = useReducedMotion()
  const t = useTimer()
  const [value, setValue] = useState('')
  const [saved, setSaved] = useState(null) // { id, text } of the line lifting out
  const [expanded, setExpanded] = useState(false)
  const [demo, setDemo] = useState(true)
  const touched = useRef(false)
  const timers = useRef([])
  useEffect(() => () => timers.current.forEach(clearTimeout), [])
  const later = (fn, ms) => timers.current.push(setTimeout(fn, ms))

  const submit = (text, reveal) => {
    if (!text.trim()) return
    t.dispatch({ type: 'note', text })
    setSaved({ id: Date.now(), text })
    setValue('')
    if (reveal) later(() => setExpanded(true), 600)
  }

  useEffect(() => {
    if (!inView) return
    if (reduce) { setDemo(false); return }
    let dead = false
    const sleep = (ms) => new Promise((r) => setTimeout(r, ms))
    ;(async () => {
      await sleep(500)
      for (let c = 1; c <= DEMO.length; c++) {
        if (dead || touched.current) return
        setValue(DEMO.slice(0, c))
        await sleep(40 + Math.random() * 50)
      }
      await sleep(700)
      if (dead || touched.current) return
      setDemo(false)
      submit(DEMO, true)
    })()
    return () => { dead = true }
  }, [inView, reduce])

  const takeOver = () => {
    if (touched.current) return
    touched.current = true
    if (demo) { setDemo(false); setValue('') }
  }

  return (
    <div ref={ref} onPointerDown={takeOver} style={{ position: 'relative', width: 480, maxWidth: '100%', minHeight: 200 }}>
      {demo ? (
        <CapturePanel demo value={value} expanded={expanded} onToggle={() => setExpanded((x) => !x)} />
      ) : (
        <CapturePanel
          value={value}
          onChange={setValue}
          onSubmit={(v) => submit(v, false)}
          onCancel={() => setValue('')}
          expanded={expanded}
          onToggle={() => setExpanded((x) => !x)}
          onInputFocus={takeOver}
        />
      )}
      {/* The saved line, lifting out of the field: 16 padding + 14 ring + 12 gap. */}
      <AnimatePresence>
        {saved && (
          <motion.span
            key={saved.id}
            aria-hidden
            initial={{ opacity: 1, y: 0 }}
            animate={{ opacity: 0, y: -10, filter: 'blur(2px)' }}
            transition={{ duration: 0.4, ease: EASE_OUT }}
            onAnimationComplete={() => setSaved((s) => (s?.id === saved.id ? null : s))}
            style={{ position: 'absolute', left: 42, right: 90, top: 0, height: 48, lineHeight: '48px', fontSize: 15, color: '#EDEDEA', whiteSpace: 'pre', overflow: 'hidden', pointerEvents: 'none' }}
          >
            {saved.text}
          </motion.span>
        )}
      </AnimatePresence>
    </div>
  )
}

export function Check({ color = 'var(--amber)', draw = false, delay = 0 }) {
  return (
    <svg width="12" height="12" viewBox="0 0 12 12" style={{ flexShrink: 0 }}>
      <motion.path
        d="M2.5 6.2 L5 8.5 L9.5 3.5" fill="none" stroke={color} strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round"
        initial={draw ? { pathLength: 0 } : false}
        animate={draw ? { pathLength: 1 } : undefined}
        transition={{ duration: 0.4, ease: EASE_OUT, delay }}
      />
    </svg>
  )
}

/* ───────────────────────── Step 3: hand it to your agent ───────────────────────── */

export function Handoff() {
  const reduce = useReducedMotion()
  const [flying, setFlying] = useState([]) // one dot per click, each on its own trip
  const [arrived, setArrived] = useState(0)
  const nextId = useRef(0)
  const clicked = nextId.current > 0
  const send = () => {
    if (reduce) { nextId.current++; setArrived((n) => n + 1); return }
    const id = nextId.current++
    setFlying((f) => [...f, id])
  }
  const land = (id) => {
    setFlying((f) => f.filter((x) => x !== id))
    setArrived((n) => n + 1)
  }
  const dot = { position: 'absolute', top: 15, left: 0, width: 6, height: 6, background: 'var(--amber)' }
  return (
    <div style={{ display: 'flex', alignItems: 'center', gap: 14, flexWrap: 'wrap' }}>
      <motion.button
        onClick={send}
        whileHover={{ y: -1 }}
        whileTap={{ scale: 0.96 }}
        style={{ display: 'flex', alignItems: 'center', gap: 8, padding: '9px 14px', borderRadius: 999, background: '#17191d', boxShadow: '0 0 0 1px #2a2c32, 0 16px 32px #00000066', fontSize: 14, color: 'var(--muted)' }}
      >
        <span className="dot" style={{ width: 6, height: 6, background: 'var(--amber)' }} />
        Book the car service for Friday
      </motion.button>
      <div style={{ display: 'flex', alignItems: 'center', gap: 14 }}>
        <div style={{ position: 'relative', width: 40, height: 36 }}>
          <svg width="40" height="36" viewBox="0 0 40 36">
            <motion.path d="M0 18 H36 M32 14 L36 18 L32 22" fill="none" stroke="var(--sky)" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round"
              initial={{ pathLength: 0 }} whileInView={{ pathLength: 1 }} viewport={{ once: true }}
              transition={{ duration: 0.5, ease: EASE_OUT, delay: 0.3 }} />
          </svg>
          {/* Until the first click, a slow ambient trip shows what the arrow means. */}
          {!reduce && !clicked && (
            <motion.span className="dot" style={dot}
              animate={{ x: [0, 32], opacity: [0, 1, 1, 0] }}
              transition={{ duration: 0.9, ease: 'easeInOut', times: [0, 0.2, 0.8, 1], delay: 1.2, repeat: Infinity, repeatDelay: 2.2 }} />
          )}
          {flying.map((id) => (
            <motion.span key={id} className="dot" style={dot}
              initial={{ x: 0, opacity: 0 }}
              animate={{ x: [0, 32], opacity: [0, 1, 1, 0] }}
              transition={{ duration: 0.5, ease: 'easeInOut', times: [0, 0.2, 0.8, 1] }}
              onAnimationComplete={() => land(id)} />
          ))}
        </div>
        <div style={{ position: 'relative', padding: '9px 14px', borderRadius: 999, background: '#1b2b3b', color: 'var(--sky)', fontSize: 14, fontWeight: 510, display: 'flex', gap: 8, alignItems: 'center' }}>
          {/* A ring on its own layer, so each arrival can restart it without touching the count. */}
          {!reduce && (clicked ? arrived > 0 : true) && (
            <motion.span
              key={clicked ? arrived : 'ambient'}
              aria-hidden
              animate={{ boxShadow: ['0 0 0 0px #9cc3e000', '0 0 0 6px #9cc3e033', '0 0 0 10px #9cc3e000'] }}
              transition={clicked ? { duration: 0.6, times: [0, 0.2, 1] } : { duration: 0.95, times: [0, 0.15, 1], delay: 1.85, repeat: Infinity, repeatDelay: 2.15 }}
              style={{ position: 'absolute', inset: 0, borderRadius: 999, pointerEvents: 'none' }}
            />
          )}
          Your agent
          <AnimatePresence>
            {arrived > 0 && (
              <motion.span key="n" initial={{ opacity: 0, scale: 0.5, width: 0 }} animate={{ opacity: 1, scale: 1, width: 'auto' }}
                className="mono" style={{ fontSize: 11, background: '#2a4560', borderRadius: 999, padding: '1px 6px', color: 'var(--text)' }}>
                <Ticker value={arrived} />
              </motion.span>
            )}
          </AnimatePresence>
        </div>
      </div>
    </div>
  )
}

/* ───────────────────────── Letters that let go ───────────────────────── */

/** Click the words and they drift off, then settle back. */
export function LetGo({ text, className, style }) {
  const reduce = useReducedMotion()
  const [gen, setGen] = useState(0)
  const [away, setAway] = useState(false)
  const chars = [...text]
  const seeds = useRef(chars.map(() => [Math.random(), Math.random(), Math.random()]))

  const go = () => {
    if (away || reduce) return
    seeds.current = chars.map(() => [Math.random(), Math.random(), Math.random()])
    setAway(true)
    setGen((g) => g + 1)
    setTimeout(() => setAway(false), 1500)
  }

  return (
    <span className={className} onClick={go} style={{ display: 'block', cursor: 'pointer', ...style }} aria-label={text} role="button">
      {chars.map((ch, i) => {
        const [a, b, c] = seeds.current[i]
        return (
          <motion.span
            key={`${gen}-${i}`}
            aria-hidden
            style={{ display: 'inline-block', whiteSpace: 'pre' }}
            animate={away ? { y: -60 - a * 140, x: (b - 0.5) * 80, rotate: (c - 0.5) * 60, opacity: 0 } : { y: 0, x: 0, rotate: 0, opacity: 1 }}
            transition={away
              ? { duration: 0.9 + a * 0.5, ease: [0.4, 0, 0.6, 1], delay: i * 0.025 }
              : { type: 'spring', duration: 0.8, bounce: 0.3, delay: (chars.length - i) * 0.02 }}
          >
            {ch}
          </motion.span>
        )
      })}
    </span>
  )
}
