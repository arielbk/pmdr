/**
 * Web reflections of the macOS app's Bezel surfaces. The app (apps/menubar) is the source of
 * truth: geometry, colours, copy and interactions are ported from its SwiftUI views and named
 * after them so the two can be compared side by side.
 */
import { useEffect, useRef, useState } from 'react'
import { AnimatePresence, animate, motion, useDragControls, useReducedMotion } from 'motion/react'
import { useMobile } from './thread'
import { clockTime, useTimer } from './store'

const INK = '#EDEDEA'
const AMBER = '#F0B34A'
const MOON = '#9CC3E0'
/** Animation.smooth(duration:) is a critically damped spring. */
const smooth = (duration) => ({ type: 'spring', bounce: 0, duration })

/* ───────────────────────── Live progress ───────────────────────── */

/** The dial redraws between the 1 Hz ticks, like BezelDial's TimelineView. */
function useLiveFrac(t) {
  const reduce = useReducedMotion()
  const live = t.running && !reduce
  const [, force] = useState(0)
  useEffect(() => {
    if (!live) return
    let id
    let last = 0
    const loop = (ts) => {
      if (ts - last > 33) { last = ts; force((n) => n + 1) }
      id = requestAnimationFrame(loop)
    }
    id = requestAnimationFrame(loop)
    return () => cancelAnimationFrame(id)
  }, [live])
  if (!live) return t.frac
  const left = t.remaining - (Date.now() - t.tickAt) / 1000
  return Math.min(1, Math.max(0, left / t.total))
}

/** Animates a number the way SwiftUI interpolates a frame. */
function useAnimatedNumber(target, transition) {
  const [v, setV] = useState(target)
  const cur = useRef(target)
  useEffect(() => {
    if (!transition) { cur.current = target; setV(target); return }
    const c = animate(cur.current, target, { ...transition, onUpdate: (x) => { cur.current = x; setV(x) } })
    return () => c.stop()
  }, [target])
  return v
}

/* ───────────────────────── BezelDial (Design/Bezel.swift) ───────────────────────── */

function tickColor(phase, remaining, compact) {
  if (!compact) {
    if (phase === 'idle') return '#64666E'
    if (phase === 'paused') return remaining ? '#61636B' : '#42454C'
    return remaining ? '#777A82' : '#45474F'
  }
  if (phase === 'idle') return '#45474E'
  if (phase === 'paused') return remaining ? '#45474D' : '#2A2C31'
  if (phase === 'break') return remaining ? '#4E5560' : '#2A2D33'
  return remaining ? '#5E6067' : '#2E3036'
}

/** A clockwise arc from noon. 25 ticks for focus, 5 for a break; three densities by size. */
export function BezelDial({ d }) {
  const t = useTimer()
  const live = useLiveFrac(t)
  const phase = t.bezel
  const compact = d <= 96
  const hover = d <= 64
  const radius = d / 2 - (compact ? 2 : 5)
  const c = d / 2
  const fraction = phase === 'idle' ? 0 : live
  const moon = compact && phase === 'break'
  const pt = (turn, r) => [c + r * Math.sin(turn * 2 * Math.PI), c - r * Math.cos(turn * 2 * Math.PI)]
  const track = compact ? (moon ? '#23262C' : '#2A2C32') : '#41434B'
  const count = phase === 'break' ? 5 : 25
  const outer = radius - (hover ? 4 : compact ? 5 : 8)
  const circ = 2 * Math.PI * radius
  const [mx, my] = pt(fraction, radius)
  const hollow = phase === 'idle' || phase === 'paused'
  return (
    <svg width={d} height={d} viewBox={`0 0 ${d} ${d}`} style={{ overflow: 'visible', display: 'block', flexShrink: 0 }} aria-hidden>
      <circle cx={c} cy={c} r={radius} fill="none" stroke={track} strokeWidth="1" />
      {Array.from({ length: count }, (_, i) => {
        const major = count === 5 || i % 5 === 0
        const len = major ? (hover ? 4.5 : compact ? 5 : 7) : hover ? 2.5 : compact ? 2.75 : 4
        const turn = i / count
        const [x1, y1] = pt(turn, outer - len)
        const [x2, y2] = pt(turn, outer)
        return <line key={i} x1={x1} y1={y1} x2={x2} y2={y2} stroke={tickColor(phase, turn < fraction, compact)} strokeWidth={major ? 1.3 : 1} strokeLinecap="round" />
      })}
      {fraction > 0 && (
        <circle cx={c} cy={c} r={radius} fill="none" stroke={t.accent} strokeWidth={moon ? 1.25 : 1.5} strokeLinecap="round"
          strokeDasharray={circ} strokeDashoffset={circ * (1 - fraction)} transform={`rotate(-90 ${c} ${c})`} />
      )}
      <circle cx={mx} cy={my} r={hover ? 2.5 : compact ? 2.75 : 3.5}
        fill={hollow ? '#141518' : t.accent}
        stroke={hollow ? t.accent : 'none'}
        strokeWidth={phase === 'paused' ? 1.5 : compact ? 1.1 : 1.2} />
    </svg>
  )
}

/* ───────────────────────── Menu bar item (BrandIcon.swift) ───────────────────────── */

/** Template ring + monospaced M:SS. Dimmed with pause bars when paused, ring only when idle. */
export function MenuBarItem() {
  const t = useTimer()
  const dimmed = t.paused
  const hairline = t.phase === 'break' && !dimmed
  const circ = 2 * Math.PI * 6
  return (
    <span style={{ display: 'flex', alignItems: 'center', gap: 5, color: INK }}>
      <svg width="16" height="16" viewBox="0 0 16 16" aria-hidden style={{ display: 'block' }}>
        {t.idle ? (
          <circle cx="8" cy="8" r="6" fill="none" stroke="currentColor" strokeWidth="1.2" />
        ) : (
          <>
            <circle cx="8" cy="8" r="6" fill="none" stroke="currentColor" strokeOpacity="0.28" strokeWidth={hairline ? 0.8 : 1.5} />
            {t.frac > 0 && (
              <circle cx="8" cy="8" r="6" fill="none" stroke="currentColor" strokeLinecap="round"
                strokeOpacity={dimmed ? 0.55 : 1} strokeWidth={dimmed ? 1.5 : hairline ? 1 : 2}
                strokeDasharray={circ} strokeDashoffset={circ * (1 - t.frac)} transform="rotate(-90 8 8)"
                style={{ transition: 'stroke-dashoffset 1s linear' }} />
            )}
            {dimmed && (
              <>
                <rect x="5.9" y="5.5" width="1.4" height="5" rx="0.5" fill="currentColor" />
                <rect x="8.7" y="5.5" width="1.4" height="5" rx="0.5" fill="currentColor" />
              </>
            )}
          </>
        )}
      </svg>
      {t.title && (
        <span style={{ fontSize: 13, fontWeight: 510, fontVariantNumeric: 'tabular-nums', opacity: dimmed ? 0.55 : 1 }}>{t.title}</span>
      )}
    </span>
  )
}

/* ───────────────────────── Native menus ───────────────────────── */

/** A dark NSMenu. items: { label, onSelect, checked, dot, disabled } or 'sep'. */
function MacMenu({ items, onClose, style }) {
  const ref = useRef(null)
  useEffect(() => {
    const down = (e) => { if (!ref.current?.contains(e.target)) onClose() }
    const key = (e) => { if (e.key === 'Escape') onClose() }
    document.addEventListener('pointerdown', down, true)
    window.addEventListener('keydown', key)
    return () => { document.removeEventListener('pointerdown', down, true); window.removeEventListener('keydown', key) }
  }, [onClose])
  return (
    <motion.div
      ref={ref}
      role="menu"
      initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0, transition: { duration: 0.15 } }} transition={{ duration: 0.05 }}
      onPointerDown={(e) => e.stopPropagation()}
      style={{
        position: 'absolute', zIndex: 20, minWidth: 180, padding: 5, borderRadius: 10, fontSize: 13, color: INK,
        background: 'rgb(36 37 42 / 0.86)', backdropFilter: 'blur(30px) saturate(1.8)', WebkitBackdropFilter: 'blur(30px) saturate(1.8)',
        boxShadow: 'inset 0 0 0 0.5px rgb(255 255 255 / 0.16), 0 0 0 0.5px rgb(0 0 0 / 0.6), 0 10px 30px rgb(0 0 0 / 0.5)',
        cursor: 'default', textAlign: 'left', whiteSpace: 'nowrap', ...style,
      }}
    >
      {items.map((it, i) =>
        it === 'sep' ? (
          <div key={i} style={{ height: 1, background: 'rgb(255 255 255 / 0.1)', margin: '5px 10px' }} />
        ) : (
          <button key={i} role="menuitem" className="menu-item" disabled={it.disabled}
            onClick={() => { onClose(); it.onSelect?.() }}
            style={{ display: 'flex', alignItems: 'center', gap: 6, width: '100%', height: 22, padding: '0 12px 0 22px', borderRadius: 5, position: 'relative', opacity: it.disabled ? 0.35 : 1 }}>
            {it.checked && <span style={{ position: 'absolute', left: 7, fontSize: 11 }}>✓</span>}
            {it.dot && <span style={{ width: 8, height: 8, borderRadius: 4, background: it.dot, flexShrink: 0 }} />}
            {it.label}
          </button>
        ),
      )}
    </motion.div>
  )
}

/** The project Menu both the popover and the floating timer use. */
function projectItems(t, onNew) {
  return [
    ...t.projects.map((p) => ({ label: p.name, dot: p.color, checked: p.name === t.project, onSelect: () => t.dispatch({ type: 'project', name: p.name }) })),
    'sep',
    { label: 'None', checked: t.project == null, onSelect: () => t.dispatch({ type: 'project', name: null }) },
    { label: 'New project…', onSelect: onNew },
  ]
}

const Dot = ({ color, size = 6 }) => <span style={{ width: size, height: size, borderRadius: size, background: color, flexShrink: 0 }} />

/* ───────────────────────── Glyphs (SF Symbols stand-ins) ───────────────────────── */

const PlayFill = ({ size = 11 }) => (
  <svg width={size * 0.82} height={size} viewBox="0 0 9 11" aria-hidden><path d="M1.2 1.1c0-.6.6-.9 1.1-.6l6 3.9c.5.3.5 1 0 1.3l-6 3.9c-.5.3-1.1 0-1.1-.6z" fill="currentColor" /></svg>
)
const ForwardEndFill = ({ size = 11 }) => (
  <svg width={size} height={size} viewBox="0 0 11 11" aria-hidden><path d="M1 1.6c0-.5.5-.8 1-.5l5.6 3.7c.4.3.4.9 0 1.2L2 9.9c-.5.3-1 0-1-.5z" fill="currentColor" /><rect x="8.4" y="1" width="1.6" height="9" rx=".8" fill="currentColor" /></svg>
)
const PauseBars = ({ w, h, gap, r = 1.2 }) => (
  <span style={{ display: 'flex', gap }} aria-hidden>
    <span style={{ width: w, height: h, borderRadius: r, background: 'currentColor' }} />
    <span style={{ width: w, height: h, borderRadius: r, background: 'currentColor' }} />
  </span>
)
const PrimaryGlyph = ({ t, size }) =>
  t.primary === 'pause' ? <PauseBars w={size === 11 ? 2.5 : 2.5} h={10} gap={3} /> : t.primary === 'skip' ? <ForwardEndFill size={size} /> : <PlayFill size={size} />

const Power = () => (
  <svg width="11" height="11" viewBox="0 0 12 12" fill="none" stroke="currentColor" strokeWidth="1.4" strokeLinecap="round" aria-hidden>
    <path d="M6 1v4.5" /><path d="M3.2 2.9a4.5 4.5 0 1 0 5.6 0" />
  </svg>
)

/* ───────────────────────── New project field ───────────────────────── */

const fieldStyle = {
  height: 22, padding: '0 7px', borderRadius: 5, fontSize: 13, color: INK, width: '100%',
  background: 'rgb(255 255 255 / 0.06)', boxShadow: 'inset 0 0 0 1px rgb(255 255 255 / 0.14)',
}
const smallButton = { height: 20, padding: '0 9px', borderRadius: 5, fontSize: 11, background: 'rgb(255 255 255 / 0.14)', color: INK }

function useNewProject(t, onDone) {
  const [name, setName] = useState('')
  const commit = () => { if (!name.trim()) return; t.dispatch({ type: 'add-project', name }); setName(''); onDone() }
  const cancel = () => { setName(''); onDone() }
  const keys = (e) => { if (e.key === 'Enter') { e.preventDefault(); commit() } if (e.key === 'Escape') { e.stopPropagation(); cancel() } }
  return { name, setName, commit, cancel, keys, title: t.idle ? 'Add' : 'Switch' }
}

/* ───────────────────────── Floating timer (FloatingTimerView.swift) ───────────────────────── */

const PUCK = 96
const PILL = 288

/**
 * The puck shows only the dial. Hover grows it into the pill (time, project picker, controls),
 * toward whichever side has room. Drag from anywhere that isn't a control. Right-click for the
 * app menu. Double-click is ours alone: it fast-forwards the block.
 *
 * `pinned` renders the pill open and in flow, for the "pick one thing" step.
 */
export function FloatingTimer({ pinned = false, dragRef, style, onHide }) {
  const t = useTimer()
  const m = useMobile()
  const reduce = useReducedMotion()
  const drag = useDragControls()
  const anchor = useRef(null)
  const [hovered, setHovered] = useState(false)
  const [tapped, setTapped] = useState(false)
  const [menu, setMenu] = useState(false)
  const [adding, setAdding] = useState(false)
  const [left, setLeft] = useState(false)
  const [ctx, setCtx] = useState(null)
  const expanded = pinned || hovered || tapped || menu || adding
  const dia = useAnimatedNumber(expanded ? 64 : 80, reduce ? null : smooth(0.26))
  const np = useNewProject(t, () => setAdding(false))

  // The shell picks the side with room for the controls as the puck moves, mid-drag
  // included (FloatingTimerPanelController.updateExpansion runs on every windowDidMove).
  const pickSide = () => {
    if (pinned || !dragRef?.current || !anchor.current) return
    const a = anchor.current.getBoundingClientRect()
    const b = dragRef.current.getBoundingClientRect()
    const scale = a.width / PUCK
    // The screen runs off the page edge, so the visible edge is whichever comes first.
    const edge = Math.min(b.right, document.documentElement.clientWidth)
    setLeft(edge - a.right < (PILL - PUCK) * scale + 8)
  }
  const isControl = (e) => e.target.closest('button, input, [role="menu"]')
  const side = left ? 'right' : 'left'

  return (
    <motion.div
      ref={anchor}
      drag={!pinned}
      dragListener={false}
      dragControls={drag}
      dragConstraints={dragRef}
      dragElastic={0.12}
      dragTransition={{ power: 0.25, timeConstant: 220 }}
      onDrag={pickSide}
      onDragTransitionEnd={pickSide}
      initial={pinned ? false : { opacity: 0, y: 16, scale: 0.96 }}
      animate={{ opacity: 1, y: 0, scale: 1 }}
      exit={{ opacity: 0, scale: 0.9, transition: { duration: 0.18 } }}
      transition={{ duration: 0.6, delay: 0.1 }}
      style={{ position: pinned ? 'relative' : 'absolute', width: pinned ? PILL : PUCK, height: PUCK, zIndex: 3, touchAction: 'none', ...style }}
    >
      <motion.div
        className="glass"
        initial={false}
        animate={{ width: expanded ? PILL : PUCK }}
        transition={reduce ? { duration: 0 } : smooth(0.26)}
        onHoverStart={() => { pickSide(); setHovered(true) }}
        onHoverEnd={() => setHovered(false)}
        onPointerDown={(e) => { if (!pinned && !isControl(e)) drag.start(e) }}
        onTap={(e) => { if (m && !pinned && !isControl(e)) { pickSide(); setTapped((v) => !v) } }}
        onDoubleClick={(e) => { if (!isControl(e)) t.dispatch({ type: 'ff' }) }}
        onContextMenu={(e) => {
          if (pinned) return
          e.preventDefault()
          const a = anchor.current.getBoundingClientRect()
          const scale = a.width / PUCK
          setCtx({ x: (e.clientX - a.left) / scale, y: (e.clientY - a.top) / scale })
        }}
        title={pinned ? undefined : 'psst: double-click'}
        style={{ position: 'absolute', top: 0, [side]: 0, height: PUCK, borderRadius: PUCK / 2, cursor: pinned ? 'default' : 'grab', overflow: 'hidden' }}
        aria-label={`${t.paused ? 'Paused' : t.idle ? 'Idle' : t.phase === 'break' ? 'Break' : 'Focus'}, ${t.time}, ${t.projectLabel}`}
      >
        {/* The dial stays on one axis; only the surface stretches. */}
        <div style={{ position: 'absolute', top: 0, [side]: 0, width: PUCK, height: PUCK, display: 'grid', placeItems: 'center', pointerEvents: 'none' }}>
          <BezelDial d={dia} />
          <AnimatePresence>
            {t.bezel === 'paused' && !expanded && (
              <motion.span key="bars" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} transition={{ duration: 0.2 }}
                style={{ position: 'absolute', color: '#8A8C93' }}>
                <PauseBars w={3.5} h={14} gap={4} />
              </motion.span>
            )}
          </AnimatePresence>
        </div>

        <AnimatePresence>
          {expanded && (
            <motion.div key="details" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} transition={{ duration: 0.2 }}
              style={{ position: 'absolute', top: 0, [side]: 94, width: 174, height: PUCK, display: 'flex', alignItems: 'center' }}>
              {adding ? (
                <div style={{ display: 'flex', flexDirection: 'column', gap: 4, width: '100%' }}>
                  <input autoFocus value={np.name} onChange={(e) => np.setName(e.target.value)} onKeyDown={np.keys} placeholder="New project" style={fieldStyle} aria-label="New project" />
                  <div style={{ display: 'flex', gap: 6 }}>
                    <button onClick={np.cancel} style={smallButton}>Cancel</button>
                    <button onClick={np.commit} disabled={!np.name.trim()} style={{ ...smallButton, opacity: np.name.trim() ? 1 : 0.4 }}>{np.title}</button>
                  </div>
                </div>
              ) : (
                <div style={{ display: 'flex', alignItems: 'center', gap: 14, width: '100%' }}>
                  <div style={{ flex: 1, minWidth: 0, display: 'flex', flexDirection: 'column', gap: 2, userSelect: 'none' }}>
                    <span style={{ fontSize: 30, lineHeight: '34px', fontWeight: 200, letterSpacing: '-0.6px', fontVariantNumeric: 'tabular-nums', color: INK }}>{t.time}</span>
                    <div style={{ position: 'relative' }}>
                      <button onClick={() => setMenu(true)} title={`Change project: ${t.projectLabel}`}
                        style={{ display: 'flex', alignItems: 'center', gap: 6, height: 16, maxWidth: '100%', fontSize: 12, color: '#7C7E85' }}>
                        {t.projectColor && <Dot color={t.projectColor} />}
                        <span style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{t.projectLabel}</span>
                      </button>
                    </div>
                  </div>
                  <div style={{ display: 'flex', gap: 6, flexShrink: 0 }}>
                    <motion.button whileTap={{ scale: 0.92 }} onClick={() => t.dispatch({ type: 'primary' })} title={t.primaryTitle} aria-label={t.primaryTitle}
                      style={{ width: 32, height: 32, borderRadius: 16, background: '#22242A', color: INK, display: 'grid', placeItems: 'center' }}>
                      <PrimaryGlyph t={t} size={11} />
                    </motion.button>
                    <motion.button whileTap={t.idle ? undefined : { scale: 0.92 }} onClick={() => t.dispatch({ type: 'stop' })} disabled={t.idle} title={t.stopTitle} aria-label={t.stopTitle}
                      style={{ width: 32, height: 32, borderRadius: 16, boxShadow: 'inset 0 0 0 1px #2C2E34', display: 'grid', placeItems: 'center', opacity: t.idle ? 0.4 : 1, cursor: t.idle ? 'default' : 'pointer' }}>
                      <span style={{ width: 9, height: 9, borderRadius: 2, background: '#7C7E85' }} />
                    </motion.button>
                  </div>
                </div>
              )}
            </motion.div>
          )}
        </AnimatePresence>
      </motion.div>

      <AnimatePresence>
        {menu && (
          <MacMenu key="projects" onClose={() => setMenu(false)} items={projectItems(t, () => setAdding(true))}
            style={pinned ? { top: 76, [side]: 94 } : { bottom: 26, [side]: 94 }} />
        )}
        {ctx && (
          <MacMenu key="ctx" onClose={() => setCtx(null)} style={{ left: ctx.x, top: ctx.y }} items={[
            { label: 'Hide timer', onSelect: onHide },
            'sep',
            { label: 'Settings…' },
            { label: 'Insights…' },
            { label: 'Manage projects…' },
            'sep',
            { label: 'Quit pmdr', onSelect: onHide },
          ]} />
        )}
      </AnimatePresence>
    </motion.div>
  )
}

/* ───────────────────────── Popover (PopoverView.swift) ───────────────────────── */

function FooterLink({ children, onClick, label }) {
  return (
    <button onClick={onClick} aria-label={label} title={label} className="footer-link"
      style={{ padding: 6, margin: -6, borderRadius: 6, display: 'flex', alignItems: 'center' }}>
      {children}
    </button>
  )
}

export function Popover({ close }) {
  const t = useTimer()
  const reduce = useReducedMotion()
  const [menu, setMenu] = useState(false)
  const [adding, setAdding] = useState(false)
  const np = useNewProject(t, () => setAdding(false))
  const secondary = '#999BA2'
  const phaseTitle = { idle: 'Ready', focus: 'Focus', paused: 'Paused', break: t.breakReady ? 'Break ready' : 'Break' }[t.bezel]
  const highlighted = t.idle || t.paused
  const accent = t.breakReady ? MOON : AMBER
  const self = useRef(null)

  // Transient, like NSPopover: Escape or a click anywhere else closes it.
  useEffect(() => {
    const down = (e) => {
      if (self.current?.contains(e.target) || e.target.closest?.('[role="menu"], [data-popover-toggle]')) return
      close()
    }
    const key = (e) => { if (e.key === 'Escape' && !e.target.closest?.('input')) close() }
    document.addEventListener('pointerdown', down, true)
    window.addEventListener('keydown', key)
    return () => { document.removeEventListener('pointerdown', down, true); window.removeEventListener('keydown', key) }
  }, [close])

  return (
    <motion.div
      ref={self}
      initial={{ opacity: 0, y: reduce ? 0 : -4 }}
      animate={{ opacity: 1, y: 0 }}
      exit={{ opacity: 0, transition: { duration: 0.12 } }}
      transition={{ duration: 0.15 }}
      onClick={(e) => e.stopPropagation()}
      style={{ position: 'absolute', top: 'calc(100% + 12px)', left: '50%', marginLeft: -150, width: 300, zIndex: 6, cursor: 'default', textAlign: 'left' }}
    >
      <div aria-hidden style={{ position: 'absolute', top: -9, left: 140, width: 20, height: 9, background: 'rgb(20 21 25 / 0.95)', clipPath: 'polygon(50% 0, 100% 100%, 0 100%)' }} />
      <div className="glass popover" style={{ borderRadius: 12, padding: '18px 20px 16px', display: 'flex', flexDirection: 'column', gap: 22, fontSize: 13, color: INK }}>
        {/* Header: phase + today's marks toward the daily goal */}
        <div style={{ display: 'flex', alignItems: 'center', gap: 7, height: 16 }}>
          <span style={{ width: 6, height: 6, borderRadius: 3, flexShrink: 0, ...(t.idle || t.bezel === 'paused' ? { boxShadow: `inset 0 0 0 ${t.paused ? 1.5 : 1}px ${secondary}` } : { background: t.accent }) }} />
          <span style={{ letterSpacing: '0.13px', color: t.bezel === 'paused' ? '#A3A5AB' : INK }}>{phaseTitle}</span>
          <span style={{ flex: 1 }} />
          <span style={{ display: 'flex', gap: 4 }} title={`${t.done} of 8 today`}>
            {Array.from({ length: 8 }, (_, i) => {
              const here = i === t.done
              const s = i < t.done ? { background: secondary }
                : here && t.bezel === 'paused' ? { boxShadow: `inset 0 0 0 1px ${secondary}` }
                : here && t.bezel === 'focus' ? { background: t.accent }
                : { background: '#41434A' }
              return <span key={i} style={{ width: 4, height: 4, borderRadius: 2, ...s }} />
            })}
          </span>
        </div>

        {/* Countdown */}
        <div style={{ position: 'relative', width: 212, height: 212, alignSelf: 'center', display: 'grid', placeItems: 'center' }}>
          <div style={{ position: 'absolute', inset: 0 }}><BezelDial d={212} /></div>
          <div style={{ position: 'relative', display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 4 }}>
            <span style={{ width: 166, height: 58, lineHeight: '58px', textAlign: 'center', fontSize: 54, fontWeight: 200, letterSpacing: '-1.08px', fontVariantNumeric: 'tabular-nums', color: t.bezel === 'paused' ? '#8B8D93' : INK }}>{t.time}</span>
            <div style={{ position: 'relative', height: 16, display: 'flex', alignItems: 'center' }}>
              <button onClick={() => setMenu(true)} title={t.idle ? 'Choose project' : 'Switch project'}
                style={{ display: 'flex', alignItems: 'center', gap: 4, maxWidth: 150, padding: '4px 0', color: secondary }}>
                {t.phase !== 'break' && t.projectColor && <span style={{ marginRight: 2, display: 'flex' }}><Dot color={t.projectColor} /></span>}
                <span style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{t.phase === 'break' ? 'Look away for a bit' : t.projectLabel}</span>
                {t.idle && <svg width="9" height="9" viewBox="0 0 9 9" aria-hidden><path d="M1.5 3.2 4.5 6l3-2.8" fill="none" stroke="currentColor" strokeWidth="1.3" strokeLinecap="round" strokeLinejoin="round" /></svg>}
              </button>
              <AnimatePresence>
                {menu && <MacMenu key="p" onClose={() => setMenu(false)} items={projectItems(t, () => setAdding(true))} style={{ top: 22, left: '50%', marginLeft: -90 }} />}
              </AnimatePresence>
            </div>
          </div>
        </div>

        <AnimatePresence initial={false}>
          {adding && (
            <motion.div key="new" initial={{ opacity: 0, height: 0 }} animate={{ opacity: 1, height: 'auto' }} exit={{ opacity: 0, height: 0 }} transition={smooth(0.3)}
              style={{ display: 'flex', gap: 8, margin: '-11px 0' }}>
              <input autoFocus value={np.name} onChange={(e) => np.setName(e.target.value)} onKeyDown={np.keys} placeholder="Project name" style={{ ...fieldStyle, flex: 1 }} aria-label="Project name" />
              <button onClick={np.commit} disabled={!np.name.trim()} style={{ ...smallButton, height: 22, fontSize: 13, opacity: np.name.trim() ? 1 : 0.4 }}>{np.title}</button>
            </motion.div>
          )}
        </AnimatePresence>

        {/* Controls */}
        <div style={{ display: 'flex', gap: 8 }}>
          <motion.button whileTap={{ scale: 0.97, opacity: 0.8 }} onClick={() => t.dispatch({ type: 'primary' })} title={t.primaryTitle}
            style={{ flex: 1, height: 36, borderRadius: 18, display: 'flex', alignItems: 'center', justifyContent: 'center', gap: 8, background: highlighted ? accent : '#303239', color: highlighted ? '#141518' : INK, transition: 'background-color .2s, color .2s' }}>
            <PrimaryGlyph t={t} size={11} />
            <span>{t.primaryTitle}</span>
          </motion.button>
          <AnimatePresence initial={false}>
            {!t.idle && (
              <motion.button key="stop" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} transition={{ duration: 0.2 }}
                whileTap={{ scale: 0.97, opacity: 0.8 }} onClick={() => t.dispatch({ type: 'stop' })} title={t.stopTitle} aria-label={t.stopTitle}
                style={{ width: 36, height: 36, borderRadius: 18, boxShadow: 'inset 0 0 0 1px #474950', display: 'grid', placeItems: 'center' }}>
                <span style={{ width: 9, height: 9, borderRadius: 2, background: secondary }} />
              </motion.button>
            )}
          </AnimatePresence>
        </div>

        {/* Links */}
        <div style={{ display: 'flex', alignItems: 'center', gap: 18, height: 31, paddingTop: 15, boxShadow: 'inset 0 1px 0 #34363C', color: secondary }}>
          <FooterLink onClick={close}>Insights</FooterLink>
          <FooterLink onClick={close}>Projects</FooterLink>
          <FooterLink onClick={close}>Settings</FooterLink>
          <span style={{ flex: 1 }} />
          <FooterLink onClick={close} label="Quit pmdr"><span style={{ color: '#82858C', display: 'flex' }}><Power /></span></FooterLink>
        </div>
      </div>
    </motion.div>
  )
}

/* ───────────────────────── Capture panel (CaptureView.swift) ───────────────────────── */

function CaptureRing() {
  const t = useTimer()
  const circ = 2 * Math.PI * 5.5
  return (
    <svg width="14" height="14" viewBox="0 0 14 14" aria-hidden style={{ flexShrink: 0, display: 'block' }}>
      <circle cx="7" cy="7" r="5.5" fill="none" stroke="#4B4D55" strokeWidth="1.5" />
      {!t.idle && (
        <circle cx="7" cy="7" r="5.5" fill="none" stroke={t.accent} strokeWidth="1.5" strokeLinecap="round"
          strokeDasharray={circ} strokeDashoffset={circ * (1 - t.frac)} transform="rotate(-90 7 7)" style={{ transition: 'stroke-dashoffset 1s linear, stroke .3s' }} />
      )}
    </svg>
  )
}

export function Caret() {
  return (
    <motion.span
      style={{ display: 'inline-block', width: 1.5, height: 18, background: AMBER, borderRadius: 1, marginLeft: 1 }}
      animate={{ opacity: [1, 1, 0, 0] }}
      transition={{ duration: 1, repeat: Infinity, times: [0, 0.5, 0.5, 1] }}
    />
  )
}

/**
 * Quick capture: phase ring, one plain field, and a disclosure for today's notes (⌘/).
 * Enter saves and the panel goes away; Escape dismisses. Pass `demo` to type into it
 * without a real input; `large` is the hero's bigger box. `annotate(note)` can put a line
 * under a note in the list, such as what an agent did with it.
 */
export function CapturePanel({ value, onChange, onSubmit, onCancel, demo, expanded, onToggle, inputRef, onInputFocus, style, large, annotate }) {
  const t = useTimer()
  const reduce = useReducedMotion()
  const [hovering, setHovering] = useState(false)
  const notes = [...t.notes].sort((a, b) => b.at - a.at)
  const count = notes.length
  const title = count === 0 && !expanded ? '↵ to save' : `${count} today`
  const color = hovering || expanded ? '#C4C6CD' : count === 0 ? '#91939D' : '#A1A3AB'

  return (
    <div className="glass" style={{ width: large ? 580 : 480, maxWidth: '100%', borderRadius: 14, overflow: 'hidden', ...style }}>
      <div style={{ height: large ? 64 : 48, padding: '0 16px', display: 'flex', alignItems: 'center', gap: 12 }}>
        <CaptureRing />
        {demo ? (
          <div style={{ flex: 1, minWidth: 0, display: 'flex', alignItems: 'center', fontSize: large ? 17 : 15, whiteSpace: 'pre', overflow: 'hidden', color: value ? INK : '#A1A3AB' }}>
            {value || 'Anything on your mind…'}
            <Caret />
          </div>
        ) : (
          <input
            ref={inputRef}
            className="capture-input"
            value={value}
            autoFocus
            onFocus={onInputFocus}
            onChange={(e) => onChange(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === 'Enter') { e.preventDefault(); onSubmit(value) }
              else if (e.key === 'Escape') { e.preventDefault(); onCancel?.() }
              else if (e.key === '/' && e.metaKey) { e.preventDefault(); onToggle() }
            }}
            placeholder="Anything on your mind…"
            aria-label="Note"
            enterKeyHint="done"
            style={{ flex: 1, minWidth: 0, fontSize: 15, color: INK, caretColor: AMBER }}
          />
        )}
        <button
          onClick={onToggle}
          onMouseEnter={() => setHovering(true)}
          onMouseLeave={() => setHovering(false)}
          title={expanded ? "Hide today's notes (⌘/)" : "Show today's notes (⌘/)"}
          aria-expanded={!!expanded}
          style={{ minHeight: 32, fontSize: 12, fontVariantNumeric: 'tabular-nums', color, whiteSpace: 'nowrap', transition: 'color .12s ease-out' }}
        >
          {title}
        </button>
      </div>

      {/* The container opens before the rows fade in; the rows fade out before it closes. */}
      <motion.div
        initial={false}
        animate={{ height: expanded ? 'auto' : 0 }}
        transition={reduce ? { duration: 0 } : { ...smooth(0.21), delay: expanded ? 0 : 0.04 }}
        style={{ overflow: 'hidden' }}
        aria-hidden={!expanded}
      >
        <div style={{ height: 1, background: '#35373F' }} />
        <motion.div
          initial={false}
          animate={{ opacity: expanded ? 1 : 0, y: expanded || reduce ? 0 : -4 }}
          transition={expanded ? { duration: 0.15, ease: 'easeOut', delay: reduce ? 0 : 0.04 } : { duration: 0.09, ease: 'easeOut' }}
          style={{ maxHeight: 220, overflowY: 'auto' }}
        >
          <div style={{ display: 'grid', gridTemplateColumns: 'auto 1fr', columnGap: 12, rowGap: 10, padding: '12px 16px 15px 42px', alignItems: 'baseline' }}>
            {count === 0 && <span style={{ gridColumn: '1 / -1', fontSize: 12, color: '#A1A3AB' }}>No notes yet</span>}
            <AnimatePresence initial={false}>
              {notes.map((n) => [
                <motion.span key={`${n.id}-t`} layout="position" initial={{ opacity: 0 }} animate={{ opacity: 1 }} style={{ fontSize: 12, fontVariantNumeric: 'tabular-nums', color: '#91939D', minWidth: 40, whiteSpace: 'nowrap' }}>{clockTime(n.at)}</motion.span>,
                <motion.span key={`${n.id}-n`} layout="position" initial={{ opacity: 0 }} animate={{ opacity: 1 }} style={{ fontSize: 13, color: '#C9CACD', minHeight: 18, display: '-webkit-box', WebkitLineClamp: 6, WebkitBoxOrient: 'vertical', overflow: 'hidden' }}>{n.text}</motion.span>,
                annotate?.(n) && (
                  <motion.span key={`${n.id}-a`} layout="position" style={{ gridColumn: 2, marginTop: -5 }}>{annotate(n)}</motion.span>
                ),
              ])}
            </AnimatePresence>
          </div>
        </motion.div>
      </motion.div>
    </div>
  )
}
