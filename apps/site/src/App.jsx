import { cloneElement, useEffect, useLayoutEffect, useRef, useState } from 'react'
import { AnimatePresence, MotionConfig, motion, useInView, useReducedMotion, useScroll, useTransform } from 'motion/react'
import { EASE_OUT, Reveal, Spine, useCompact, useMobile, useStacked } from './thread'
import { TimerProvider, useTimer } from './store'
import { AgentMessage, CaptureField, CaptureOverlay, Check, Handoff, HeroScreen, LetGo, PingStream, TimerPill } from './widgets'

const AMBER = '#F0B34A'
const SKY = '#9CC3E0'

export default function App() {
  return (
    <MotionConfig reducedMotion="user">
      <TimerProvider>
        <Page />
        <CaptureOverlay />
      </TimerProvider>
    </MotionConfig>
  )
}

function Page() {
  const m = useMobile()
  return (
    <>
      <Nav m={m} />
      <Hero m={m} />
      <Seen m={m} />
      <Step m={m} n={1} color={AMBER} fill={AMBER} title="Pick one thing."
        body="Start a 25-minute session on one task. Anything you drop knows what you were doing."
        visual={<TimerPill />} visualPad={112} glow={{ w: 150, h: 140 }} />
      <Step m={m} n={2} flip color={AMBER} fill={`linear-gradient(${AMBER}, ${SKY})`} title="Drop everything else."
        body="Something else comes up mid-session? Type one line. It’s kept, and you’re straight back to your one thing."
        visual={<CaptureField />} visualPad={119} glow={{ w: 220, h: 140, y: -60 }} />
      <Step m={m} n={3} color={SKY} fill={SKY} title="Your agent picks up the rest."
        body="Hand it to an agent mid-task and you’re pulled in anyway. Drop it here instead. By your break, it’s ready."
        visual={<Handoff />} visualPad={128} glow={{ color: SKY, w: 160, h: 130, x: -80, y: -50 }} last />
      <AgentBand m={m} />
      <Toolkit m={m} />
      <Close m={m} />
    </>
  )
}

/* Layout: desktop rows are left · spine · right inside a 1440 column; mobile puts the
   spine on the left edge and stacks everything to its right. */

function DRow({ id, left, right, spine, lStyle, rStyle, style }) {
  return (
    <section id={id} className="row" style={style}>
      <div className="col-l" style={lStyle}>{left}</div>
      {spine}
      <div className="col-r" style={rStyle}>{right}</div>
    </section>
  )
}

function MRow({ id, spine, pt, pb, gap = 20, children, style }) {
  return (
    <section id={id} className="mrow" style={style}>
      {spine}
      <div style={{ paddingTop: pt, paddingBottom: pb, display: 'flex', flexDirection: 'column', gap, minWidth: 0 }}>{children}</div>
    </section>
  )
}

/* ───────────────────────── Nav ───────────────────────── */

function Logo() {
  const t = useTimer()
  const [spin, setSpin] = useState(0)
  return (
    <motion.button
      aria-label="pmdr"
      onClick={() => setSpin((s) => s + 1)}
      animate={{ rotate: spin * 360 }}
      transition={{ type: 'spring', duration: 0.9, bounce: 0.3 }}
      style={{ display: 'grid' }}
    >
      <svg width="18" height="18" viewBox="0 0 18 18">
        <circle cx="9" cy="9" r="7.5" fill="none" stroke="#2A2C32" strokeWidth="1.5" />
        <circle cx="9" cy="9" r="7.5" transform="rotate(-90 9 9)" fill="none" strokeWidth="1.5" strokeLinecap="round"
          pathLength="1" strokeDasharray="1" strokeDashoffset={1 - t.frac} stroke={t.accent} />
      </svg>
    </motion.button>
  )
}

/**
 * Which section is under the nav. The scrim takes that section's colour, the matching
 * link lights up.
 */
function useNavState(ref) {
  const [s, setS] = useState({ mode: 'top', onBand: false, active: null })
  useEffect(() => {
    // Three modes:
    //   top    — near the top it's part of the page: no scrim, it scrolls away with everything else.
    //   hidden — once scrolled past, it stays out of the way while you read down.
    //   pinned — a real scroll up slides it in with the scrim; scrolling down slides it back out.
    // The anchor tracks the turning point, so small moves (trackpad jitter, iOS bounce) don't flip it.
    const OFF = 160 // clears the bar plus the scrim that hangs below it
    const NUDGE = 8
    let y0 = Math.max(0, window.scrollY)
    let mode = y0 < OFF ? 'top' : 'hidden'
    let anchor = y0
    const on = () => {
      const y = Math.max(0, window.scrollY)
      if (mode === 'top') {
        if (y >= OFF) { mode = 'hidden'; anchor = y }
      } else if (mode === 'hidden') {
        anchor = Math.max(anchor, y)
        if (y <= 0) mode = 'top'
        else if (anchor - y > NUDGE) { mode = 'pinned'; anchor = y }
      } else {
        anchor = Math.min(anchor, y)
        if (y <= 0) mode = 'top'
        else if (y - anchor > NUDGE) { mode = 'hidden'; anchor = y }
      }
      ref.current?.style.setProperty('--top-y', `${-Math.min(y, OFF)}px`)
      const probe = 48
      const band = document.getElementById('agent')?.getBoundingClientRect()
      const how = document.getElementById('how')?.getBoundingClientRect()
      const onBand = !!band && band.top <= probe && band.bottom > probe
      const active = onBand ? 'agent' : how && how.top <= probe + 120 && band && band.top > probe ? 'how' : null
      setS((p) => (p.mode === mode && p.onBand === onBand && p.active === active ? p : { mode, onBand, active }))
    }
    on()
    window.addEventListener('scroll', on, { passive: true })
    window.addEventListener('resize', on)
    return () => { window.removeEventListener('scroll', on); window.removeEventListener('resize', on) }
  }, [ref])
  return s
}

function Nav({ m }) {
  const ref = useRef(null)
  const { mode, onBand, active } = useNavState(ref)
  const scrolled = mode !== 'top'
  const linkColor = (id) => (active === id ? 'var(--text)' : onBand ? '#8A8C93' : undefined)
  return (
    <motion.nav ref={ref} className={`nav ${mode}`} initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={{ duration: 0.5 }}>
      <div className="scrim" aria-hidden>
        <div className="scrim-blur" />
        <div className="scrim-tint" style={{ '--c': '16 18 22', opacity: onBand ? 0 : 1 }} />
        <div className="scrim-tint" style={{ '--c': '0 0 0', opacity: onBand ? 1 : 0 }} />
      </div>
      <div className="brand">
        <Logo /> pmdr
      </div>
      <div className="nav-links">
        {!m && <a href="#how" style={{ color: linkColor('how') }} aria-current={active === 'how' ? 'location' : undefined}>How it works</a>}
        {!m && <a href="#agent" style={{ color: linkColor('agent') }} aria-current={active === 'agent' ? 'location' : undefined}>Your agent</a>}
        {!m && <a href={DOCS} style={{ color: onBand ? '#8A8C93' : undefined }}>Docs</a>}
        <motion.a href="#get" className="pill-btn" whileTap={{ scale: 0.97 }}
          animate={{ backgroundColor: scrolled ? '#F0B34A' : '#22242a', color: scrolled ? '#101216' : '#ededea' }}
          transition={{ duration: 0.3, ease: EASE_OUT }}
          style={{ fontWeight: scrolled ? 590 : 510 }}>
          Get pmdr
        </motion.a>
      </div>
    </motion.nav>
  )
}

/* ───────────────────────── Hero ───────────────────────── */

function Hero({ m }) {
  const rise = (delay, y = 16) => ({
    initial: { opacity: 0, y },
    animate: { opacity: 1, y: 0 },
    transition: { duration: 0.8, ease: EASE_OUT, delay },
  })
  const t = useTimer()
  const stacked = useStacked()
  const tight = useCompact() && !stacked
  const copy = (
    <div style={{ width: m ? '100%' : tight ? 360 : 440, flexShrink: 0, display: 'flex', flexDirection: 'column', gap: m ? 24 : 36 }}>
      <h1 className="display" style={{ fontSize: m ? 64 : tight ? 84 : 104, lineHeight: m ? '62px' : tight ? '82px' : '100px', letterSpacing: '-0.045em' }}>
        <motion.span style={{ display: 'block' }} {...rise(0.05, 22)}><LetGo text="Let it go." /></motion.span>
        <motion.span style={{ display: 'block' }} className="amber" {...rise(0.17, 22)}>It’s kept.</motion.span>
      </h1>
      <motion.p {...rise(0.3, 10)} style={{ fontSize: m ? 17 : 18, lineHeight: '28px', color: 'var(--muted)', maxWidth: 400 }}>
        Mid-task, a thought shows up. Hold it and it nags. Chase it and you lose the thread. Drop it in pmdr instead. Your agent takes it from there.
      </motion.p>
      <motion.div {...rise(0.38, 6)} style={{ display: 'flex', alignItems: 'center', gap: 16 }}>
        <motion.a href="#get" className="cta" whileHover={{ y: -1 }} whileTap={{ scale: 0.97 }}>Get pmdr</motion.a>
        {!m && (
          <button onClick={() => t.dispatch({ type: 'overlay', value: true })} style={{ fontSize: 13, color: '#6e7078' }}>
            or press <kbd className="kbd">/</kbd> to try it
          </button>
        )}
      </motion.div>
    </div>
  )
  // Too narrow to sit the demo beside the copy at a readable size: copy, then the demo under it.
  if (stacked) {
    return (
      <section style={{ padding: m ? '120px 20px 72px' : '152px 48px 120px', display: 'flex', flexDirection: 'column', gap: m ? 48 : 64 }}>
        {copy}
        <HeroScreen />
        {m && <p style={{ fontSize: 13, color: '#6e7078', marginTop: -32 }}>Tap the box to drop your own thought, or a line to jump to it.</p>}
      </section>
    )
  }
  // Copy sits on the 1440 column; the screen breaks out and runs to the viewport edge.
  return (
    <section className="hero">
      {copy}
      <HeroScreen />
      <ScrollCue />
    </section>
  )
}

/**
 * The hero runs past the fold on most laptops, so nothing hints there's more below.
 * A quiet link pinned near the bottom of the viewport, under the copy column; it fades
 * out as soon as you start scrolling.
 */
function ScrollCue() {
  const reduce = useReducedMotion()
  const { scrollY } = useScroll()
  const opacity = useTransform(scrollY, [0, 160], [1, 0])
  return (
    <motion.div className="scroll-cue" style={{ opacity }}>
    <motion.a href="#how" initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={{ delay: 1.2, duration: 0.6, ease: EASE_OUT }}>
      See how it works
      <motion.svg width="12" height="12" viewBox="0 0 12 12" aria-hidden
        animate={reduce ? undefined : { y: [0, 4, 0] }}
        transition={reduce ? undefined : { duration: 1.8, repeat: Infinity, ease: 'easeInOut', repeatDelay: 0.6 }}>
        <path d="M6 2v8M2.5 6.5 6 10l3.5-3.5" fill="none" stroke="currentColor" strokeWidth="1.4" strokeLinecap="round" strokeLinejoin="round" />
      </motion.svg>
    </motion.a>
    </motion.div>
  )
}

/* ───────────────────────── Seen ───────────────────────── */

function Seen({ m }) {
  const h2 = (
    <Reveal as="h2" className="display" style={{ fontSize: m ? 40 : 56, lineHeight: m ? '44px' : '58px', letterSpacing: '-0.035em', textAlign: m ? 'left' : 'right' }}>
      Your head is a bad<br />place to keep things.
    </Reveal>
  )
  const p = (
    <Reveal as="p" delay={0.1} y={8} className="body" style={{ textAlign: m ? 'left' : 'right', maxWidth: 400 }}>
      A call to make, a reply you owe. Each one nags until it’s written down, and most places to write things down need a system kept up.
    </Reveal>
  )
  // The nav's "How it works" lands on this section's top edge, so the heading sits clear of
  // the nav (and its scrim) with the section's own breathing room above it.
  if (m) {
    return (
      <MRow id="how" pt={96} pb={96} spine={<Spine fadeTop={80} fill={AMBER} nodes={[{ kind: 'ring', top: 111, size: 14, color: AMBER }]} />}>
        {h2}{p}<div style={{ height: 16 }} /><PingStream />
      </MRow>
    )
  }
  return (
    <DRow
      id="how"
      lStyle={{ flexDirection: 'column', alignItems: 'flex-end', gap: 24, padding: '160px 56px 160px 0' }}
      left={<>{h2}{p}</>}
      spine={<Spine fadeTop={120} fill={AMBER} nodes={[{ kind: 'ring', top: 182, size: 14, color: AMBER }]} />}
      rStyle={{ padding: '150px 0 160px 56px' }}
      right={<PingStream />}
    />
  )
}

/* ───────────────────────── Steps ───────────────────────── */

/**
 * A soft light behind a step's visual: a blurred ellipse (not a radial gradient, so
 * there are no edges), centred on the visual and nudged by x. It brightens as the
 * visual arrives and then breathes very slowly.
 */
function Glow({ children, color = AMBER, w = 160, h = 140, x = 0, y = 0 }) {
  const ref = useRef(null)
  const on = useInView(ref, { once: true, margin: '0px 0px -20% 0px' })
  return (
    <div ref={ref} style={{ position: 'relative', maxWidth: '100%' }}>
      <motion.div
        aria-hidden
        style={{ position: 'absolute', left: `calc(50% + ${x}px)`, top: `calc(50% + ${y}px)`, width: w, height: h, marginLeft: -w / 2, marginTop: -h / 2, borderRadius: '50%', background: color, filter: 'blur(28px)', pointerEvents: 'none' }}
        initial={{ opacity: 0, scale: 0.7 }}
        animate={on ? { opacity: [0, 0.1, 0.07, 0.1], scale: [0.7, 1, 1.06, 1] } : {}}
        transition={{ duration: 7, times: [0, 0.15, 0.6, 1], ease: 'easeInOut', repeat: Infinity, repeatType: 'mirror', delay: 0.2 }}
      />
      <div style={{ position: 'relative' }}>{children}</div>
    </div>
  )
}

function Step({ m, n, flip, color, fill, title, body, visual, visualPad, glow, last }) {
  if (m) {
    return (
      <MRow pt={72} pb={last ? 120 : 72} gap={12}
        spine={<Spine fill={fill} nodes={[{ kind: 'num', label: n, top: 80, size: 24, color }]} />}>
        <Reveal as="h3" className="display" style={{ fontSize: 36, lineHeight: '40px', fontWeight: 300, letterSpacing: '-0.03em' }}>{title}</Reveal>
        <Reveal as="p" delay={0.08} y={6} className="body" style={{ maxWidth: 340 }}>{body}</Reveal>
        <div style={{ paddingTop: 20, width: '100%' }}><Glow {...glow}><Reveal delay={0.14} y={12}>{visual}</Reveal></Glow></div>
      </MRow>
    )
  }
  // Title on top, a short line under it, both hugging the spine.
  const text = (
    <>
      <Reveal as="h3" x={flip ? -10 : 10} y={0} className="display"
        style={{ fontSize: 44, lineHeight: '48px', fontWeight: 300, letterSpacing: '-0.03em', textAlign: flip ? 'left' : 'right' }}>
        {title}
      </Reveal>
      <Reveal as="p" delay={0.1} y={6} className="body" style={{ width: 360, textAlign: flip ? 'left' : 'right' }}>{body}</Reveal>
    </>
  )
  const textStyle = { flexDirection: 'column', alignItems: flip ? 'flex-start' : 'flex-end', gap: 14, paddingTop: 126, paddingBottom: last ? 200 : 120 }
  const visStyle = { alignItems: 'flex-start', paddingTop: visualPad }
  const vis = <Glow {...glow}><Reveal delay={0.15} y={12}>{visual}</Reveal></Glow>
  return (
    <DRow
      left={flip ? vis : text} lStyle={flip ? visStyle : textStyle}
      spine={<Spine fill={fill} nodes={[{ kind: 'num', label: n, top: 134, size: 24, color }]} />}
      right={flip ? text : vis} rStyle={flip ? textStyle : visStyle}
    />
  )
}

/* ───────────────────────── Agent band ───────────────────────── */

function AgentBand({ m }) {
  const forks = [
    { title: 'Drop what comes up.', body: 'Mostly it has nothing to do with the task. That’s fine. It’s the time and the interruption that count.', extra: <StampedNotes /> },
    { title: 'Notices your patterns.', titleColor: AMBER, width: 460, body: 'Over a few weeks your agent sees the shape of your days, and helps you plan around it.', extra: <Week /> },
  ]
  const bandSpine = (nodes) => <Spine bg="var(--band)" track="#1d1f23" fill={SKY} nodes={nodes} />
  const h2 = (
    <Reveal as="h2" className="display" style={{ fontSize: m ? 44 : 72, lineHeight: m ? '48px' : '72px', letterSpacing: '-0.04em', textAlign: m ? 'left' : 'right' }}>
      One place for<br />your agent to look.<br /><span className="amber">Context included.</span>
    </Reveal>
  )
  const p = (
    <Reveal as="p" delay={0.12} y={8} style={{ color: 'var(--band-text)', fontSize: m ? 17 : 18, lineHeight: '28px', maxWidth: 380 }}>
      Every note keeps when it came up and what it pulled you away from. One note is just a note.
      A few weeks of them show your agent where your days actually go.
    </Reveal>
  )
  return (
    <div id="agent" className="band">
      {m ? (
        <>
          <MRow pt={112} pb={24} spine={bandSpine([{ kind: 'ring', top: 127, size: 20, color: SKY }])}>
            {h2}{p}<div style={{ height: 16 }} /><NoteAnatomy m />
          </MRow>
          {forks.map((f, i) => (
            <MRow key={i} pt={40} pb={i === forks.length - 1 ? 120 : 40}
              spine={bandSpine([{ kind: 'dot', top: 52, size: 8, color: SKY }])}>
              <ForkCard side="r" m {...f} />
            </MRow>
          ))}
        </>
      ) : (
        <>
          <DRow
            left={h2} lStyle={{ padding: '180px 56px 40px 0' }}
            spine={bandSpine([{ kind: 'ring', top: 206, size: 20, color: SKY }])}
            right={<>{p}<NoteAnatomy /></>} rStyle={{ flexDirection: 'column', gap: 40, padding: '196px 0 40px 56px' }}
          />
          <DRow
            left={<ForkCard side="l" {...forks[0]} />} lStyle={{ padding: '64px 0' }}
            spine={bandSpine([{ kind: 'dot', top: 78, size: 8, color: SKY }, { kind: 'dot', top: 278, size: 8, color: SKY }])}
            right={<ForkCard side="r" {...forks[1]} />} rStyle={{ padding: '264px 0 160px' }}
          />
        </>
      )}
    </div>
  )
}

// What got dropped during one week of the proposal: rarely about the proposal, always stamped.
const STAMPED = [
  { t: 'Pulled into Slack again', at: 'Tue 14:20' },
  { t: 'Call the dentist back', at: 'Wed 15:05' },
  { t: 'Change of plan: demo moved to Thursday', at: 'Wed 16:40' },
  { t: 'Lost the afternoon to a staging bug', at: 'Thu 14:50' },
]

function StampedNotes({ on, align = 'flex-end' }) {
  return (
    <div style={{ display: 'flex', flexDirection: 'column', paddingTop: 8, width: '100%' }}>
      {STAMPED.map((n, i) => (
        <motion.div key={n.t}
          initial={{ opacity: 0, y: 6 }} animate={on ? { opacity: 1, y: 0 } : {}}
          transition={{ duration: 0.45, ease: EASE_OUT, delay: 0.45 + i * 0.08 }}
          style={{ display: 'flex', flexDirection: 'column', alignItems: align, gap: 2, padding: '10px 0', borderTop: i ? '1px solid #22252b' : undefined }}>
          <span style={{ fontSize: 16, lineHeight: '24px', color: 'var(--text)' }}>{n.t}</span>
          <span className="mono" style={{ fontSize: 12, lineHeight: '16px', color: 'var(--dim)' }}>{n.at} · during Proposal</span>
        </motion.div>
      ))}
    </div>
  )
}

/**
 * A branch off the thread. The connector grows out of the spine first, then the
 * content arrives moving away from it: cause, then effect, overlapping.
 */
function ForkCard({ side, m, title, titleColor = SKY, body, extra, width = 360 }) {
  const ref = useRef(null)
  const on = useInView(ref, { once: true, margin: '0px 0px -38% 0px' })
  // The connector belongs to the spine: it's out while the fill has reached this card and
  // retracts with it on the way back up. The huge top margin keeps it out once scrolled past.
  const reached = useInView(ref, { margin: '99999px 0px -38% 0px' })
  const away = side === 'l' ? 14 : -14
  const connector = (
    <motion.div
      style={{ width: m ? 20 : 72, height: 2, marginTop: m ? 15 : 17, marginLeft: m ? -20 : side === 'r' ? -8 : 0, marginRight: !m && side === 'l' ? -8 : 0, background: SKY, opacity: 0.7, flexShrink: 0, originX: side === 'l' ? 1 : 0 }}
      initial={{ scaleX: 0 }} animate={{ scaleX: reached ? 1 : 0 }} transition={{ duration: 0.45, ease: EASE_OUT }}
    />
  )
  const content = (
    <div style={{ width: m ? '100%' : width, minWidth: 0, display: 'flex', flexDirection: 'column', gap: 8, alignItems: side === 'l' ? 'flex-end' : 'flex-start', textAlign: side === 'l' ? 'right' : 'left' }}>
      <motion.p className="display" style={{ fontSize: m ? 28 : 32, lineHeight: m ? '32px' : '36px', letterSpacing: '-0.02em', color: titleColor }}
        initial={{ opacity: 0, x: away }} animate={on ? { opacity: 1, x: 0 } : {}} transition={{ duration: 0.6, ease: EASE_OUT, delay: 0.2 }}>
        {title}
      </motion.p>
      <motion.p style={{ fontSize: 16, lineHeight: '24px' }}
        initial={{ opacity: 0, x: away * 0.6 }} animate={on ? { opacity: 1, x: 0 } : {}} transition={{ duration: 0.6, ease: EASE_OUT, delay: 0.28 }}>
        {body}
      </motion.p>
      <motion.div style={{ paddingTop: 4, alignSelf: 'stretch' }} initial={{ opacity: 0 }} animate={on ? { opacity: 1 } : {}} transition={{ duration: 0.5, delay: 0.38 }}>
        {extra && cloneElement(extra, { on, m, align: side === 'l' ? 'flex-end' : 'flex-start' })}
      </motion.div>
    </div>
  )
  return (
    <div ref={ref} style={{ display: 'flex', gap: m ? 8 : 20, alignItems: 'flex-start', minWidth: 0 }}>
      {side === 'l' ? <>{content}{connector}</> : <>{connector}{content}</>}
    </div>
  )
}

// How much of each focus block held. Mornings hold; afternoons get split.
const DAYS = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri']
const PM = [0.3, 0.15, 0.5, 0.2, 0.25]

function Week({ on, m }) {
  const [hover, setHover] = useState(null)
  const bar = (frac, d, row) => (
    <div key={d} onMouseEnter={() => setHover(d)}
      style={{ flex: 1, height: 22, borderRadius: 6, background: '#24262C', overflow: 'hidden', opacity: hover !== null && hover !== d ? 0.4 : 1, transition: 'opacity .2s' }}>
      <motion.div
        style={{ height: '100%', width: `${frac * 100}%`, background: SKY, borderRadius: frac < 1 ? '6px 0 0 6px' : 6, originX: 0 }}
        initial={{ scaleX: 0 }}
        animate={on ? { scaleX: 1 } : {}}
        transition={{ duration: 0.6, ease: EASE_OUT, delay: 0.5 + row * 0.25 + d * 0.06 }}
      />
    </div>
  )
  const gap = m ? 6 : 10
  const label = { width: m ? 76 : 84, flexShrink: 0, fontSize: 13, lineHeight: '16px', color: 'var(--band-text)' }
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 16, paddingTop: 12, width: '100%' }}>
      <div onMouseLeave={() => setHover(null)}
        style={{ background: '#0F1013', borderRadius: 16, boxShadow: '0 0 0 1px #22395A', padding: m ? '16px' : '20px 22px', display: 'flex', flexDirection: 'column', gap: 10 }}>
        <div style={{ display: 'flex', alignItems: 'center', gap }}>
          <span style={label}>Mornings</span>{DAYS.map((_, d) => bar(1, d, 0))}
        </div>
        <div style={{ display: 'flex', alignItems: 'center', gap }}>
          <span style={label}>Afternoons</span>{PM.map((f, d) => bar(f, d, 1))}
        </div>
        <div style={{ display: 'flex', gap, paddingLeft: (m ? 76 : 84) + gap }}>
          {DAYS.map((d, i) => (
            <span key={d} className="mono" style={{ flex: 1, fontSize: 11, lineHeight: '14px', color: hover === i ? 'var(--text)' : 'var(--dim)', transition: 'color .2s' }}>{d}</span>
          ))}
        </div>
      </div>
      <motion.div
        initial={{ opacity: 0, y: 10 }}
        animate={on ? { opacity: 1, y: 0 } : {}}
        transition={{ duration: 0.6, ease: EASE_OUT, delay: 1.3 }}
        style={{ background: '#16171B', borderRadius: 16, padding: '16px 18px', display: 'flex', gap: 12, alignItems: 'flex-start' }}
      >
        <motion.svg width="18" height="18" viewBox="0 0 18 18" style={{ flexShrink: 0, marginTop: 2 }}
          animate={on ? { rotate: 360 } : {}} transition={{ duration: 1.2, ease: EASE_OUT, delay: 1.3 }}>
          <circle cx="9" cy="9" r="7" fill="none" stroke="#2F4A63" strokeWidth="2" />
          <circle cx="9" cy="9" r="7" transform="rotate(-90 9 9)" fill="none" stroke={SKY} strokeWidth="2" strokeLinecap="round" strokeDasharray="44" strokeDashoffset="14" />
        </motion.svg>
        <div style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
          <span style={{ fontSize: 13, lineHeight: '18px', color: 'var(--dim)' }}>Your agent, Thursday evening</span>
          <span style={{ fontSize: 16, lineHeight: '24px' }}>
            Afternoons keep getting pulled apart. I’ve put tomorrow’s deep work at 9:00 and kept the afternoon for calls.
          </span>
        </div>
      </motion.div>
    </div>
  )
}

/* ───────────────────────── Toolkit ───────────────────────── */

// Placeholder skills. Hovering one shows what your agent would bring you with it.
const SKILLS = [
  { name: 'Watch my notes', does: 'Gets what it can ready while you focus.', reply: 'You wondered if you’d replied to Sam. You hadn’t. A draft is waiting for your break.' },
  { name: 'Plan my day', does: 'Turns yesterday’s notes into this morning.', reply: 'Call the dentist when they open at 9:00, then the proposal from 9:30.' },
  { name: 'Spot my patterns', does: 'Reads the weeks, not just the day.', reply: 'Third errand that came up during the proposal this week. Batch them on Friday?' },
  { name: 'Yours', does: 'Tell your agent how you work. It writes one.', reply: 'Tell me how you want notes like this handled and I’ll write the skill.', own: true },
]

const CALLOUTS = [
  { label: 'When it came up', depth: 20, color: AMBER },
  { label: 'What you were doing', depth: 44, color: '#5A5C63' },
  { label: 'Which project', depth: 20, color: '#5A5C63' },
]

/** The note, with each field labelled from below. Callouts are pinned to the centre of their chip. */
function NoteAnatomy({ m }) {
  const wrap = useRef(null)
  const chips = useRef([])
  const [xs, setXs] = useState([51, 182, 314])
  const ref = useRef(null)
  const on = useInView(ref, { once: true, margin: '0px 0px -25% 0px' })
  useLayoutEffect(() => {
    const measure = () => {
      const base = wrap.current?.getBoundingClientRect().left ?? 0
      setXs(chips.current.map((c) => (c ? c.getBoundingClientRect().left - base + c.offsetWidth / 2 : 0)))
    }
    measure()
    const ro = new ResizeObserver(measure)
    if (wrap.current) ro.observe(wrap.current)
    return () => ro.disconnect()
  }, [])
  return (
    <div ref={ref} style={{ width: m ? '100%' : 440 }}>
      <div ref={wrap}>
        <Reveal y={16}>
          <div style={{ background: '#17191d', boxShadow: '0 0 0 1px #26282e', borderRadius: 16, padding: m ? 18 : '22px 24px', display: 'flex', flexDirection: 'column', gap: 14 }}>
            <p style={{ fontSize: m ? 20 : 22, lineHeight: '28px', fontWeight: 300, letterSpacing: '-0.01em' }}>Call the dentist back</p>
            <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
              <span ref={(el) => (chips.current[0] = el)} className="tag mono" style={{ color: AMBER, fontSize: 12 }}>10:14</span>
              <span ref={(el) => (chips.current[1] = el)} className="tag">During: Proposal</span>
              <span ref={(el) => (chips.current[2] = el)} className="tag">Home</span>
            </div>
          </div>
        </Reveal>
      </div>
      {m ? (
        <div style={{ display: 'flex', flexDirection: 'column', gap: 8, paddingTop: 16 }}>
          {CALLOUTS.map((c) => (
            <span key={c.label} style={{ display: 'flex', alignItems: 'center', gap: 10, fontSize: 13, color: 'var(--muted)' }}>
              <i style={{ width: 12, height: 1, background: c.color }} />{c.label}
            </span>
          ))}
        </div>
      ) : (
        <div style={{ position: 'relative', height: 84 }}>
          {CALLOUTS.map((c, i) => (
            <div key={c.label}>
              <motion.div
                style={{ position: 'absolute', left: xs[i], top: 0, width: 1, height: c.depth, background: c.color, originY: 0 }}
                initial={{ scaleY: 0 }} animate={on ? { scaleY: 1 } : {}}
                transition={{ duration: 0.4, ease: EASE_OUT, delay: 0.5 + i * 0.12 }}
              />
              <motion.span
                style={{ position: 'absolute', left: xs[i], top: c.depth + 6, fontSize: 13, lineHeight: '18px', color: 'var(--muted)', whiteSpace: 'pre' }}
                initial={{ opacity: 0, y: -4 }} animate={on ? { opacity: 1, y: 0 } : {}}
                transition={{ duration: 0.4, ease: EASE_OUT, delay: 0.7 + i * 0.12 }}
              >
                {c.label}
              </motion.span>
            </div>
          ))}
        </div>
      )}
    </div>
  )
}

function SkillList({ m, skill, setSkill }) {
  return (
    <Reveal delay={0.15} y={8} style={{ width: '100%', maxWidth: 500, paddingTop: 12 }}>
      <div onMouseLeave={() => setSkill(null)}>
        {SKILLS.map((k) => (
          <button
            key={k.name}
            className="skill-row"
            onMouseEnter={() => setSkill(k.name)}
            onFocus={() => setSkill(k.name)}
            onClick={() => setSkill((s) => (s === k.name ? null : k.name))}
            data-on={skill === k.name || undefined}
            // On phones the name sits over its line, so the description gets the full width.
            style={m ? { flexDirection: 'column', alignItems: 'flex-start', gap: 2 } : undefined}
          >
            <span style={{ width: m ? 'auto' : 150, flexShrink: 0, fontSize: 15, lineHeight: '20px', color: k.own ? AMBER : SKY }}>{k.name}</span>
            <span style={{ fontSize: 14, lineHeight: '20px', color: 'var(--muted)' }}>{k.does}</span>
          </button>
        ))}
      </div>
    </Reveal>
  )
}

/** You ask once; your agent sets pmdr up. Hovering a skill swaps in what it would bring you. */
function SetupChat({ m, skill }) {
  const ref = useRef(null)
  const on = useInView(ref, { once: true, margin: '0px 0px -25% 0px' })
  const shown = SKILLS.find((k) => k.name === skill)
  return (
    <div ref={ref} style={{ width: m ? '100%' : 440, display: 'flex', flexDirection: 'column', gap: 12 }}>
      <Reveal y={10} style={{ alignSelf: 'flex-end', maxWidth: 300, padding: '10px 14px', borderRadius: 16, background: '#22252b', fontSize: 15, lineHeight: '22px' }}>
        Set up pmdr for me. I’d rather hear about things on my breaks.
      </Reveal>
      <AgentMessage on={on} delay={0.5} style={{ maxWidth: 400 }}>
        <AnimatePresence mode="popLayout" initial={false}>
          <motion.div key={shown?.name ?? 'setup'}
            initial={{ opacity: 0, y: 6 }} animate={{ opacity: 1, y: 0 }}
            exit={{ opacity: 0, transition: { duration: 0.12 } }}
            transition={{ duration: 0.3, ease: EASE_OUT }}>
            {shown ? shown.reply : (
              <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
                <span>Done. I’ll check what you drop each hour, get what I can ready, and hold it until your next break.</span>
                <span className="mono" style={{ display: 'flex', flexDirection: 'column', gap: 4, fontSize: 12, lineHeight: '16px', color: SKY }}>
                  <span>+ watch-my-notes</span><span>+ plan-my-day</span>
                </span>
              </div>
            )}
          </motion.div>
        </AnimatePresence>
      </AgentMessage>
    </div>
  )
}

function Toolkit({ m }) {
  const [skill, setSkill] = useState(null)
  const h2 = (
    <Reveal as="h2" className="display" style={{ fontSize: m ? 36 : 48, lineHeight: m ? '40px' : '52px', letterSpacing: '-0.035em' }}>
      The context.<br /><span className="sky">And the tools.</span>
    </Reveal>
  )
  const intro = (
    <Reveal as="p" delay={0.1} y={8} className="body" style={{ maxWidth: 420 }}>
      pmdr comes with agent skills. Your agent sets them up around how you work.
    </Reveal>
  )
  const list = <SkillList m={m} skill={skill} setSkill={setSkill} />
  const spine = (nodes) => <Spine fill={`linear-gradient(${SKY}, ${AMBER})`} nodes={nodes} />
  if (m) {
    return (
      <MRow pt={112} pb={112} spine={spine([{ kind: 'ring', top: 122, size: 20, color: SKY }])}>
        {h2}{intro}{list}<div style={{ height: 24 }} /><SetupChat m skill={skill} />
      </MRow>
    )
  }
  return (
    <DRow
      left={<SetupChat skill={skill} />} lStyle={{ justifyContent: 'flex-end', padding: '176px 56px 120px 0' }}
      spine={spine([{ kind: 'ring', top: 196, size: 20, color: SKY }])}
      right={<>{h2}{intro}{list}</>} rStyle={{ flexDirection: 'column', gap: 20, padding: '180px 0 120px 56px' }}
    />
  )
}

/* ───────────────────────── Close ───────────────────────── */

const NPM = 'npm i -g @arielbk/pmdr && pmdr setup'
const DOCS = 'https://github.com/arielbk/pmdr#readme'

function NpmPill() {
  const [copied, setCopied] = useState(false)
  useEffect(() => {
    if (!copied) return
    const id = setTimeout(() => setCopied(false), 1600)
    return () => clearTimeout(id)
  }, [copied])
  return (
    <motion.button
      className="npm-pill mono"
      onClick={() => navigator.clipboard?.writeText(NPM).then(() => setCopied(true), () => {})}
      whileTap={{ scale: 0.97 }}
      aria-label={`Copy ${NPM}`}
    >
      {/* Only ever breaks before the &&, so a narrow screen gets two whole commands. */}
      <span style={{ textAlign: 'left' }}>
        <span style={{ whiteSpace: 'nowrap' }}><span style={{ color: 'var(--faint)' }}>$ </span>{NPM.split(' && ')[0]}</span>{' '}
        <span style={{ whiteSpace: 'nowrap' }}>&amp;&amp; {NPM.split(' && ')[1]}</span>
      </span>
      <span style={{ width: 14, height: 14, display: 'grid', placeItems: 'center' }}>
        <AnimatePresence mode="popLayout" initial={false}>
          {copied ? (
            <motion.span key="ok" initial={{ opacity: 0, scale: 0.5 }} animate={{ opacity: 1, scale: 1 }} exit={{ opacity: 0, scale: 0.5 }}
              transition={{ type: 'spring', duration: 0.3, bounce: 0.3 }} style={{ display: 'grid' }}>
              <Check draw />
            </motion.span>
          ) : (
            <motion.svg key="copy" width="14" height="14" viewBox="0 0 14 14" initial={{ opacity: 0, scale: 0.5 }} animate={{ opacity: 1, scale: 1 }} exit={{ opacity: 0, scale: 0.5 }}
              transition={{ type: 'spring', duration: 0.3, bounce: 0.3 }}>
              <rect x="4.5" y="4.5" width="8" height="8" rx="2" fill="none" stroke="currentColor" strokeWidth="1.3" />
              <path d="M9.5 2.5 V2 a1 1 0 0 0-1-1 H2.5 a1 1 0 0 0-1 1 v6 a1 1 0 0 0 1 1 H3" fill="none" stroke="currentColor" strokeWidth="1.3" />
            </motion.svg>
          )}
        </AnimatePresence>
      </span>
    </motion.button>
  )
}

/**
 * For people without Node: the signed Mac download isn't out yet, so take an email and
 * send one note when it is. Posts to the Worker at /api/waitlist.
 */
function Waitlist() {
  const [email, setEmail] = useState('')
  const [state, setState] = useState('idle') // idle | sending | done | error
  const submit = async (e) => {
    e.preventDefault()
    if (state === 'sending') return
    setState('sending')
    const website = e.currentTarget.elements.website.value
    try {
      const res = await fetch('/api/waitlist', {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ email, website }),
      })
      setState(res.ok ? 'done' : 'error')
    } catch {
      setState('error')
    }
  }
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 10, maxWidth: 420 }}>
      <p style={{ fontSize: 15, lineHeight: '22px', color: 'var(--muted)' }}>
        Not a terminal person? A Mac download is on the way.
      </p>
      <AnimatePresence mode="popLayout" initial={false}>
        {state === 'done' ? (
          <motion.p key="done" initial={{ opacity: 0, y: 6 }} animate={{ opacity: 1, y: 0 }} transition={{ duration: 0.3, ease: EASE_OUT }}
            role="status" style={{ display: 'flex', alignItems: 'center', gap: 8, fontSize: 15, lineHeight: '22px', color: 'var(--text)', minHeight: 44 }}>
            <Check draw /> You’re on the list. One email when it’s ready.
          </motion.p>
        ) : (
          <motion.form key="form" onSubmit={submit} exit={{ opacity: 0, transition: { duration: 0.12 } }} className="waitlist">
            <label htmlFor="waitlist-email" className="sr-only">Email</label>
            <input id="waitlist-email" type="email" required autoComplete="email" placeholder="you@example.com"
              value={email} onChange={(e) => { setEmail(e.target.value); if (state === 'error') setState('idle') }} />
            {/* Honeypot: hidden from people, tempting to bots. */}
            <input name="website" tabIndex={-1} autoComplete="off" aria-hidden className="sr-only" />
            <motion.button type="submit" whileTap={{ scale: 0.97 }} disabled={state === 'sending'}>
              {state === 'sending' ? 'Adding…' : 'Notify me'}
            </motion.button>
          </motion.form>
        )}
      </AnimatePresence>
      {/* One caption slot, like the one under the install command: privacy, or the error in its place. */}
      {state === 'error' ? (
        <p role="alert" style={{ fontSize: 14, lineHeight: '20px', color: 'var(--amber)' }}>That didn’t go through. Check the address and try again.</p>
      ) : state !== 'done' && (
        <p style={{ fontSize: 14, lineHeight: '20px', color: 'var(--faint)' }}>One email when it ships. Never shared.</p>
      )}
    </div>
  )
}

function Close({ m }) {
  const h2 = (
    <Reveal as="h2" className="display" style={{ fontSize: m ? 52 : 80, lineHeight: m ? '54px' : '80px', letterSpacing: '-0.045em', textAlign: m ? 'left' : 'right' }}>
      Have the idea.<br /><LetGo className="amber" text="Let it go." />
    </Reveal>
  )
  const rest = (
    <>
      <Reveal as="p" delay={0.1} y={8} style={{ fontSize: m ? 17 : 18, lineHeight: '28px', color: 'var(--muted)', maxWidth: 400 }}>
        Drop it and get back to work. pmdr keeps the rest.
      </Reveal>
      <Reveal delay={0.18} y={6} style={{ display: 'flex', flexDirection: 'column', alignItems: 'flex-start', gap: 10 }}>
        <NpmPill />
        <p style={{ color: 'var(--faint)', fontSize: 14, lineHeight: '20px' }}>
          Free. Menu bar app for macOS 14+, CLI anywhere Node 18+ runs.
        </p>
      </Reveal>
      <Reveal delay={0.24} y={4} style={{ paddingTop: 12 }}>
        <Waitlist />
      </Reveal>
    </>
  )
  if (m) {
    return (
      <MRow id="get" pt={96} pb={140} gap={24} style={{ scrollMarginTop: 40 }} spine={<Spine length={123} fill={AMBER} nodes={[{ kind: 'end', top: 111, size: 24, color: AMBER }]} />}>
        {h2}{rest}
      </MRow>
    )
  }
  return (
    <DRow
      id="get"
      style={{ paddingBottom: 220, scrollMarginTop: 40 }}
      left={h2} lStyle={{ padding: '120px 56px 0 0' }}
      spine={<Spine length={172} fill={AMBER} nodes={[{ kind: 'end', top: 148, size: 24, color: AMBER }]} />}
      right={rest} rStyle={{ flexDirection: 'column', gap: 20, padding: '132px 0 0 56px' }}
    />
  )
}
