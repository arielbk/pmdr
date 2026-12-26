import { useEffect, useId, useRef, useState } from 'react'
import { AnimatePresence, MotionConfig, motion, useInView, useReducedMotion, useScroll, useTransform } from 'motion/react'
import { EASE_OUT, Reveal, Spine, useCompact, useMobile, usePhone, useStacked } from './thread'
import { TimerProvider, useTimer } from './store'
import { track } from './analytics'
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
function useNavState() {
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
  }, [])
  return s
}

function Nav({ m }) {
  const { mode, onBand, active } = useNavState()
  const scrolled = mode !== 'top'
  const linkColor = (id) => (active === id ? 'var(--text)' : onBand ? '#8A8C93' : undefined)
  return (
    <motion.nav className={`nav ${mode}`} initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={{ duration: 0.5 }}>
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
        {!m && <a href={DOCS} onClick={() => track('docs_opened')} style={{ color: onBand ? '#8A8C93' : undefined }}>Docs</a>}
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
  const phone = usePhone()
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
        {m && <p style={{ fontSize: 13, color: '#6e7078', marginTop: -32 }}>{phone ? 'Tap the box and drop your own thought.' : 'Tap the box to drop your own thought, or a line to jump to it.'}</p>}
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
 * visual arrives and then breathes very slowly, pausing while it's off screen.
 */
function Glow({ children, color = AMBER, w = 160, h = 140, x = 0, y = 0 }) {
  const ref = useRef(null)
  const arrived = useInView(ref, { once: true, margin: '0px 0px -20% 0px' })
  const near = useInView(ref, { margin: '80px 0px' })
  return (
    <div ref={ref} style={{ position: 'relative', maxWidth: '100%' }}>
      <div
        aria-hidden
        className={`glow${arrived && near ? ' on' : ''}`}
        style={{ left: `calc(50% + ${x}px)`, top: `calc(50% + ${y}px)`, width: w, height: h, marginLeft: -w / 2, marginTop: -h / 2, background: color }}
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
  const bandSpine = (top) => <Spine bg="var(--band)" track="#1d1f23" fill={SKY} nodes={[{ kind: 'ring', top, size: 20, color: SKY }]} />
  const h2 = (
    <Reveal as="h2" className="display" style={{ fontSize: m ? 42 : 72, lineHeight: m ? '46px' : '72px', letterSpacing: '-0.04em', textAlign: m ? 'left' : 'right' }}>
      {m ? <>Your notes<br />add up.</> : 'Your notes add up.'}<br />
      <span className="amber">{m ? <>Your agent<br />notices.</> : 'Your agent notices.'}</span>
    </Reveal>
  )
  const p = (
    <Reveal as="p" delay={0.12} y={8} style={{ color: 'var(--band-text)', fontSize: m ? 17 : 18, lineHeight: m ? '26px' : '28px', maxWidth: 400, textAlign: m ? 'left' : 'right' }}>
      Every note remembers when it came up. Over time, your agent sees where your days go, and helps you plan around it.
    </Reveal>
  )
  return (
    <div id="agent" className="band">
      {m ? (
        // Stacked, the payoff comes first: what the agent said, then the notes it came from.
        <MRow pt={112} pb={120} gap={24} spine={bandSpine(125)}>
          {h2}{p}<Insight m /><StampedNotes m />
        </MRow>
      ) : (
        <DRow
          left={<>{h2}{p}</>} lStyle={{ flexDirection: 'column', alignItems: 'flex-end', justifyContent: 'flex-start', gap: 28, padding: '180px 56px 180px 0' }}
          spine={bandSpine(206)}
          right={<><StampedNotes /><Insight /></>} rStyle={{ flexDirection: 'column', padding: '190px 0 180px 56px' }}
        />
      )}
    </div>
  )
}

// A few days of notes. The times line up in amber, so the pattern shows before it's read.
const STAMPED = [
  { t: 'Pulled into Slack again', day: 'Tue', at: '14:20' },
  { t: 'Call the dentist back', day: 'Wed', at: '15:05' },
  { t: 'Demo moved to Thursday', day: 'Wed', at: '16:40' },
  { t: 'Lost an hour to a staging bug', day: 'Thu', at: '14:50' },
]

function StampedNotes({ m }) {
  const ref = useRef(null)
  const on = useInView(ref, { once: true, margin: '0px 0px -20% 0px' })
  const stamp = { flexShrink: 0, fontSize: m ? 13 : 14 }
  return (
    <div ref={ref} style={{ width: '100%', maxWidth: 480, paddingTop: m ? 8 : 0 }}>
      {m && <p style={{ fontSize: 14, lineHeight: '20px', color: 'var(--muted)', paddingBottom: 8 }}>What it noticed</p>}
      {STAMPED.map((n, i) => (
        <motion.div key={n.t}
          initial={{ opacity: 0, y: 6 }} animate={on ? { opacity: 1, y: 0 } : {}}
          transition={{ duration: 0.45, ease: EASE_OUT, delay: 0.1 + i * 0.08 }}
          style={{ display: 'flex', alignItems: 'baseline', lineHeight: m ? '22px' : '24px', padding: m ? '12px 0' : '16px 0', borderTop: i ? '1px solid #22252b' : undefined }}>
          <span className="mono" style={{ ...stamp, width: m ? 34 : 44, color: 'var(--muted)' }}>{n.day}</span>
          <span className="mono" style={{ ...stamp, width: m ? 54 : 76, color: AMBER }}>{n.at}</span>
          <span style={{ fontSize: m ? 16 : 18, minWidth: 0 }}>{n.t}</span>
        </motion.div>
      ))}
    </div>
  )
}

/** What the notes add up to. On desktop a line runs down from the column of times into it. */
function Insight({ m }) {
  const ref = useRef(null)
  const on = useInView(ref, { once: true, margin: '0px 0px -20% 0px' })
  const delay = m ? 0.1 : 0.7
  return (
    <div ref={ref} style={{ width: '100%', maxWidth: 480 }}>
      {!m && (
        <motion.div aria-hidden
          style={{ width: 2, height: 48, marginLeft: 64, background: `linear-gradient(transparent, ${AMBER} 40%, ${SKY})`, originY: 0 }}
          initial={{ scaleY: 0 }} animate={on ? { scaleY: 1 } : {}} transition={{ duration: 0.4, ease: EASE_OUT, delay: 0.45 }}
        />
      )}
      <motion.div
        initial={{ opacity: 0, y: 10 }} animate={on ? { opacity: 1, y: 0 } : {}}
        transition={{ duration: 0.6, ease: EASE_OUT, delay }}
        style={{ background: '#17191d', boxShadow: '0 0 0 1px #22395A', borderRadius: 16, padding: m ? 18 : '22px 24px', display: 'flex', gap: m ? 12 : 14, alignItems: 'flex-start' }}>
        <motion.svg width={m ? 18 : 20} height={m ? 18 : 20} viewBox="0 0 18 18" aria-hidden style={{ flexShrink: 0 }}
          animate={on ? { rotate: 360 } : {}} transition={{ duration: 1.2, ease: EASE_OUT, delay }}>
          <circle cx="9" cy="9" r="7" fill="none" stroke="#2F4A63" strokeWidth="2" />
          <circle cx="9" cy="9" r="7" transform="rotate(-90 9 9)" fill="none" stroke={SKY} strokeWidth="2" strokeLinecap="round" strokeDasharray="44" strokeDashoffset="14" />
        </motion.svg>
        <div style={{ display: 'flex', flexDirection: 'column', gap: m ? 6 : 8, minWidth: 0 }}>
          <span style={{ fontSize: 14, lineHeight: m ? '18px' : '20px', color: 'var(--muted)' }}>Your agent, Thursday evening</span>
          <span style={{ fontSize: m ? 18 : 22, lineHeight: m ? '26px' : '30px', fontWeight: 300, letterSpacing: m ? undefined : '-0.01em' }}>
            Afternoons keep getting pulled apart. I’ve put tomorrow’s deep work at 9:00 and kept the afternoon for calls.
          </span>
        </div>
      </motion.div>
    </div>
  )
}

/* ───────────────────────── Toolkit ───────────────────────── */

// The skills in /skills, in plain words. Picking one shows what your agent would bring you with it.
const SKILLS = [
  { name: 'Watch my notes', does: 'Gets what it can ready while you focus.', reply: 'You wondered if you’d replied to Sam. You hadn’t. A draft is waiting for your break.' },
  { name: 'Plan my day', does: 'Turns your notes into today’s plan.', reply: 'Call the dentist when they open at 9:00, then the proposal from 9:30.' },
  { name: 'Spot my patterns', does: 'A weekly look at what to change.', reply: 'Most of what interrupts you is Slack. Try checking it once, at 14:00, on a break.' },
  { name: 'Yours', does: 'Describe it, and your agent writes it.', reply: 'Tell me how you want notes like this handled and I’ll write the skill.', own: true },
]

/**
 * On desktop, pointing at a skill swaps the chat beside the list. On phones there is no
 * beside, so a tap opens the example under the skill itself.
 */
function SkillList({ m, skill, setSkill }) {
  return (
    <Reveal delay={0.15} y={8} style={{ width: '100%', maxWidth: 500, paddingTop: 12 }}>
      <div onMouseLeave={m ? undefined : () => setSkill(null)}>
        {SKILLS.map((k) => m ? (
          <SkillDisclosure key={k.name} k={k} open={skill === k.name}
            toggle={() => setSkill((s) => (s === k.name ? null : k.name))} />
        ) : (
          <button
            key={k.name}
            className="skill-row"
            onMouseEnter={() => setSkill(k.name)}
            onFocus={() => setSkill(k.name)}
            onClick={() => setSkill(k.name)}
            data-on={skill === k.name || undefined}
          >
            <span style={{ width: 150, flexShrink: 0, fontSize: 15, lineHeight: '20px', color: k.own ? AMBER : SKY }}>{k.name}</span>
            <span style={{ fontSize: 14, lineHeight: '20px', color: 'var(--muted)' }}>{k.does}</span>
          </button>
        ))}
      </div>
    </Reveal>
  )
}

function SkillDisclosure({ k, open, toggle }) {
  const id = useId()
  return (
    <div className="skill-item">
      <button onClick={toggle} aria-expanded={open} aria-controls={id}
        style={{ display: 'flex', alignItems: 'center', gap: 16, width: '100%', textAlign: 'left', padding: '14px 0' }}>
        <span style={{ flex: 1, minWidth: 0, display: 'flex', flexDirection: 'column', gap: 2 }}>
          <span style={{ fontSize: 16, lineHeight: '22px', color: k.own ? AMBER : SKY }}>{k.name}</span>
          <span style={{ fontSize: 15, lineHeight: '20px', color: 'var(--muted)' }}>{k.does}</span>
        </span>
        <motion.svg width="14" height="14" viewBox="0 0 14 14" aria-hidden style={{ flexShrink: 0, color: 'var(--muted)' }}
          initial={false} animate={{ rotate: open ? 180 : 0 }} transition={{ duration: 0.25, ease: EASE_OUT }}>
          <path d="M3 5l4 4 4-4" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" />
        </motion.svg>
      </button>
      <div id={id}>
        <AnimatePresence initial={false}>
          {open && (
            <motion.div style={{ overflow: 'hidden' }}
              initial={{ height: 0, opacity: 0 }} animate={{ height: 'auto', opacity: 1 }} exit={{ height: 0, opacity: 0 }}
              transition={{ duration: 0.28, ease: EASE_OUT }}>
              <p style={{ margin: '0 0 16px', padding: '12px 14px', borderRadius: 12, background: '#1c1f25', fontSize: 15, lineHeight: '22px' }}>{k.reply}</p>
            </motion.div>
          )}
        </AnimatePresence>
      </div>
    </div>
  )
}

/** You ask once; your agent sets pmdr up. Hovering a skill swaps in what it would bring you. */
function SetupChat({ m, skill }) {
  const ref = useRef(null)
  const on = useInView(ref, { once: true, margin: '0px 0px -25% 0px' })
  const shown = SKILLS.find((k) => k.name === skill)
  return (
    <div ref={ref} style={{ width: m ? '100%' : 440, display: 'flex', flexDirection: 'column', gap: 12 }}>
      {/* Named and tinted, so a skim can tell the ask from the answer. */}
      <Reveal y={10} style={{ alignSelf: 'flex-end', maxWidth: m ? 250 : 280, display: 'flex', flexDirection: 'column', alignItems: 'flex-end' }}>
        {/* A skill's example isn't an answer to this, so it steps back while one is showing. */}
        <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'flex-end', gap: 6, opacity: shown ? 0.35 : 1, transition: 'opacity .2s' }}>
        <span style={{ fontSize: 13, lineHeight: '18px', color: 'var(--muted)', paddingRight: 4 }}>You</span>
        <span style={{ padding: '10px 14px', borderRadius: '16px 16px 4px 16px', background: '#24405a', fontSize: 15, lineHeight: '22px' }}>
          Set up pmdr for me. I’d rather hear about things on my breaks.
        </span>
        </div>
      </Reveal>
      <AgentMessage label={shown && !shown.own ? `Your agent · ${shown.name}` : 'Your agent'} on={on} delay={0.5} style={{ maxWidth: 400 }}>
        <AnimatePresence mode="popLayout" initial={false}>
          <motion.div key={shown?.name ?? 'setup'}
            initial={{ opacity: 0, y: 6 }} animate={{ opacity: 1, y: 0 }}
            exit={{ opacity: 0, transition: { duration: 0.12 } }}
            transition={{ duration: 0.3, ease: EASE_OUT }}>
            {shown ? shown.reply : (
              <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
                <span>Done. I’ll get what you drop ready, and hold it until your next break.</span>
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
      Set up by your agent.<br /><span className="sky">Around how you work.</span>
    </Reveal>
  )
  const intro = (
    <Reveal as="p" delay={0.1} y={8} className="body" style={{ maxWidth: 420 }}>
      pmdr comes with skills for your agent. It asks how you work, then sets up the ones that fit.
    </Reveal>
  )
  const list = <SkillList m={m} skill={skill} setSkill={setSkill} />
  const spine = (nodes) => <Spine fill={`linear-gradient(${SKY}, ${AMBER})`} nodes={nodes} />
  if (m) {
    return (
      <MRow pt={112} pb={112} spine={spine([{ kind: 'ring', top: 122, size: 20, color: SKY }])}>
        {h2}{intro}<div style={{ height: 4 }} /><SetupChat m />{list}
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

const NPM = 'npm i -g @pmdr/cli && pmdr setup'
const DOCS = 'https://github.com/arielbk/pmdr#readme'
const ANALYTICS = 'https://github.com/arielbk/pmdr/blob/main/apps/site/src/analytics.js'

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
      onClick={() => navigator.clipboard?.writeText(NPM).then(() => { setCopied(true); track('install_command_copied') }, () => {})}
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
function Waitlist({ m }) {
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
      if (res.ok && !website) track('waitlist_joined')
    } catch {
      setState('error')
    }
  }
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 10, maxWidth: 420 }}>
      <p style={{ fontSize: 15, lineHeight: '22px', color: 'var(--muted)' }}>
        {m ? 'A Mac download is on the way.' : 'Not a terminal person? A Mac download is on the way.'}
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
  const install = (
    <Reveal delay={0.18} y={6} style={{ display: 'flex', flexDirection: 'column', alignItems: 'flex-start', gap: 10 }}>
      {m && <p style={{ fontSize: 15, lineHeight: '22px', color: 'var(--muted)' }}>Or, at your computer, install it now:</p>}
      <NpmPill />
      <p style={{ color: 'var(--faint)', fontSize: 14, lineHeight: '20px' }}>
        Free. Menu bar app for macOS 14+, CLI anywhere Node 20.12+ runs.
      </p>
    </Reveal>
  )
  const waitlist = <Reveal delay={0.24} y={4} style={{ paddingTop: m ? 0 : 12 }}><Waitlist m={m} /></Reveal>
  const rest = (
    <>
      <Reveal as="p" delay={0.1} y={8} style={{ fontSize: m ? 17 : 18, lineHeight: '28px', color: 'var(--muted)', maxWidth: 400 }}>
        Drop it and get back to work. pmdr keeps the rest.
      </Reveal>
      {/* Nobody runs npm on a phone, so there the email comes first. */}
      {m ? <>{waitlist}{install}</> : <>{install}{waitlist}</>}
      <p style={{ fontSize: 13, lineHeight: '20px', color: 'var(--faint)', paddingTop: 12 }}>
        This page counts visits anonymously, without cookies. <a href={ANALYTICS} style={{ textDecoration: 'underline', textUnderlineOffset: 3 }}>See what’s measured</a>
      </p>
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
