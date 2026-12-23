import { useEffect, useLayoutEffect, useRef, useState } from 'react'
import { AnimatePresence, motion, useInView, useReducedMotion } from 'motion/react'
import { EASE_OUT, useMobile, useStacked } from './thread'
import { NotesWindow, useTimer } from './store'
import { CapturePanel, FloatingTimer } from './bezel'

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

/* The hero's faux desktop and its walkthrough live in walkthrough.jsx. */
export { HeroScreen } from './walkthrough'

/* ───────────────────────── Global capture: ⌥⇧ Space (or /) anywhere ───────────────────────── */

const isCaptureKey = (e) => e.code === 'Space' && e.altKey && e.shiftKey && !e.ctrlKey && !e.metaKey
const isFloatingKey = (e) => e.code === 'KeyP' && e.altKey && e.shiftKey && !e.ctrlKey && !e.metaKey

/** The app's global hotkeys, scoped to the page: ⌥⇧ Space captures, ⌥⇧P toggles the floating timer. */
export function CaptureOverlay() {
  const t = useTimer()
  const [value, setValue] = useState('')
  const [expanded, setExpanded] = useState(false)
  const dialog = useRef(null)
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

  // Let the browser make the page inert and restore the opener on close.
  useLayoutEffect(() => {
    if (open) dialog.current.showModal()
  }, [open])

  const cycleFocus = (e) => {
    if (e.key !== 'Tab') return
    const controls = e.currentTarget.querySelectorAll('input, button, [tabindex="0"]')
    const first = controls[0]
    const last = controls[controls.length - 1]
    if (e.target === (e.shiftKey ? first : last)) {
      e.preventDefault()
      ;(e.shiftKey ? last : first).focus()
    }
  }

  return (
    <dialog
      ref={dialog}
      className="capture-dialog"
      aria-label="Capture a note"
      onKeyDown={cycleFocus}
      onCancel={(e) => { e.preventDefault(); setOpen(false) }}
      onPointerDown={(e) => { if (e.target === e.currentTarget) setOpen(false) }}
    >
      <AnimatePresence onExitComplete={() => { if (!open) dialog.current?.close() }}>
        {open && (
          <motion.div
            key="panel"
            initial={{ opacity: 0 }}
            animate={{ opacity: 1, transition: { duration: 0.15 } }}
            exit={{ opacity: 0, transition: { duration: 0.1 } }}
          >
            <CapturePanel
              autoFocus={false}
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
    </dialog>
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

// Four nags from your own head across one morning. The dentist comes back: an open loop
// keeps tapping until it's somewhere safe. Kept short: a nudge, not a wall of data.
const PINGS = [
  { c: AMBER, who: '10:12', t: 'Call the dentist back' },
  { c: AMBER, who: '10:31', t: 'Did I ever reply to Sam?' },
  { c: AMBER, who: '10:48', t: 'Dentist. Before they close.' },
  { c: AMBER, who: '11:05', t: 'Ooh, idea for the weekend' },
]
const OFFSETS = [0, 64, 24, 96]
const FADES = [1, 1, 0.8, 0.6]

/** The pings arrive once. Click one to let it go; a little later it's back, because they always are. */
export function PingStream() {
  const m = useMobile()
  const ref = useRef(null)
  const inView = useInView(ref, { amount: 0.4 })
  const reduce = useReducedMotion()
  const [ids, setIds] = useState([])
  const [first, setFirst] = useState(true)
  const [let_, setLet] = useState(0)

  useEffect(() => { if (inView && !ids.length && first) setIds([0, 1, 2, 3]) }, [inView])
  useEffect(() => {
    if (!ids.length) return
    const id = setTimeout(() => setFirst(false), 1200)
    return () => clearTimeout(id)
  }, [ids.length > 0])

  // Something you let go comes back on top after a beat.
  const missing = !first && ids.length < PINGS.length
  useEffect(() => {
    if (!inView || !missing) return
    const id = setTimeout(() => {
      setIds((cur) => {
        const back = PINGS.findIndex((_, i) => !cur.includes(i))
        return back < 0 ? cur : [back, ...cur]
      })
    }, 2600)
    return () => clearTimeout(id)
  }, [inView, missing, ids.length])

  const dismiss = (id) => { setIds((cur) => cur.filter((x) => x !== id)); setLet((n) => n + 1) }
  const firstDelays = [0, 0.14, 0.25, 0.34]

  return (
    <div ref={ref} style={{ display: 'flex', flexDirection: 'column', alignItems: 'flex-start', width: '100%' }}>
      {/* The stack keeps its full four-ping height, so the hint below never moves, even with every ping let go. */}
      <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'flex-start', gap: m ? 10 : 14, height: m ? 190 : 202, width: '100%' }}>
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
              <span style={{ overflow: 'hidden', textOverflow: 'ellipsis' }}>
                <span style={{ color: 'var(--muted)' }}>{p.who}</span>{'\u2002'}{p.t}
              </span>
            </motion.button>
          )
        })}
      </AnimatePresence>
      </div>
      <div style={{ height: 18, marginTop: m ? 14 : 18 }}>
        <AnimatePresence>
          {let_ > 0 && (
            <motion.span key="hint" initial={{ opacity: 0 }} animate={{ opacity: 1 }} style={{ display: 'block', fontSize: 13, lineHeight: '18px', color: '#6e7078' }}>
              {let_ === 1 ? 'Let it go. It’s kept.' : `${let_} let go. Feels good, right?`}
            </motion.span>
          )}
        </AnimatePresence>
      </div>
    </div>
  )
}

/* ───────────────────────── Step 1: pick one thing ───────────────────────── */

/** The floating timer's pill, held open: the project picker and controls are the real ones. */
export function TimerPill() {
  return <FloatingTimer pinned />
}

/* ───────────────────────── Step 2: get it out of your head ───────────────────────── */

const DEMO = 'Call the dentist back'

/**
 * The capture panel. In the app Enter saves and the panel goes away; here it stays put (a
 * panel blinking out mid-page reads as broken) and the line lifts out of the field instead.
 * The demo then opens today's notes (⌘/), the newest few only, so you can see where the thought went.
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
    <div ref={ref} onPointerDown={takeOver} style={{ position: 'relative', width: 480, maxWidth: '100%', minHeight: 156 }}>
      {/* Only the newest few notes: the point is where the line went, not a log to read. */}
      <NotesWindow limit={3}>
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
          // Finishing the demo while scrolling past must never steal focus.
          autoFocus={touched.current}
          onInputFocus={takeOver}
        />
      )}
      </NotesWindow>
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

/** A message from your agent: the ring, an optional who-and-when line, and what it says. */
export function AgentMessage({ label, children, on = true, delay = 0, style }) {
  return (
    <motion.div
      initial={{ opacity: 0, y: 10 }}
      animate={on ? { opacity: 1, y: 0 } : {}}
      transition={{ duration: 0.6, ease: EASE_OUT, delay }}
      style={{ background: '#17191d', boxShadow: '0 0 0 1px #26282e, 0 16px 32px #00000066', borderRadius: 16, padding: '16px 18px', display: 'flex', gap: 12, alignItems: 'flex-start', ...style }}
    >
      <motion.svg width="18" height="18" viewBox="0 0 18 18" style={{ flexShrink: 0, marginTop: 2 }}
        animate={on ? { rotate: 360 } : {}} transition={{ duration: 1.2, ease: EASE_OUT, delay }}>
        <circle cx="9" cy="9" r="7" fill="none" stroke="#2F4A63" strokeWidth="2" />
        <circle cx="9" cy="9" r="7" transform="rotate(-90 9 9)" fill="none" stroke="var(--sky)" strokeWidth="2" strokeLinecap="round" strokeDasharray="44" strokeDashoffset="14" />
      </motion.svg>
      <div style={{ display: 'flex', flexDirection: 'column', gap: 4, minWidth: 0 }}>
        {label && <span style={{ fontSize: 13, lineHeight: '18px', color: 'var(--dim)' }}>{label}</span>}
        <div style={{ fontSize: 15, lineHeight: '22px', color: 'var(--text)' }}>{children}</div>
      </div>
    </motion.div>
  )
}

/** Drop it, it goes to your agent, and by your break it comes back ready. */
export function Handoff() {
  const down = useStacked()
  const ref = useRef(null)
  const seen = useInView(ref, { once: true, margin: '0px 0px -20% 0px' })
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
    <div ref={ref} style={{ display: 'flex', flexDirection: 'column', alignItems: 'flex-start', gap: 28 }}>
    {/* One row needs a wide window, so below that it runs downwards, the arrow falling from the note's dot. */}
    <div style={{ display: 'flex', flexDirection: down ? 'column' : 'row', alignItems: down ? 'flex-start' : 'center', gap: down ? 8 : 14 }}>
      <motion.button
        onClick={send}
        whileHover={{ y: -1 }}
        whileTap={{ scale: 0.96 }}
        style={{ display: 'flex', alignItems: 'center', gap: 8, padding: '9px 14px', borderRadius: 999, background: '#17191d', boxShadow: '0 0 0 1px #2a2c32, 0 16px 32px #00000066', fontSize: 14, color: 'var(--muted)' }}
      >
        <span className="dot" style={{ width: 6, height: 6, background: 'var(--amber)' }} />
        Call the dentist back
      </motion.button>
      <div style={{ display: 'flex', flexDirection: down ? 'column' : 'row', alignItems: down ? 'flex-start' : 'center', gap: down ? 8 : 14 }}>
        <div style={{ position: 'relative', width: 40, height: 36, ...(down && { transform: 'rotate(90deg)', marginLeft: -3 }) }}>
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
      <AgentMessage on={seen} delay={reduce ? 0 : 1.4} label="Your agent, on your break" style={{ maxWidth: 400 }}>
        The dentist is open until 17:00 and you’re free at 16:30. Want me to put the call in?
      </AgentMessage>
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
