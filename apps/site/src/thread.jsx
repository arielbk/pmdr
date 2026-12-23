import { useEffect, useRef, useState } from 'react'
import { motion, useScroll, useTransform, useMotionValueEvent, useReducedMotion } from 'motion/react'

export const EASE_OUT = [0.23, 1, 0.32, 1]

function useMedia(q) {
  const [m, setM] = useState(() => window.matchMedia(q).matches)
  useEffect(() => {
    const mq = window.matchMedia(q)
    const on = () => setM(mq.matches)
    mq.addEventListener('change', on)
    return () => mq.removeEventListener('change', on)
  }, [q])
  return m
}
/** A phone held upright: the hero demo runs edge to edge and shows a smaller, closer desktop. */
export const usePhone = () => useMedia('(max-width: 560px)')
export const useMobile = () => useMedia('(max-width: 860px)')
/** The hero goes side by side only when the demo can sit beside the copy at a readable size. */
export const useStacked = () => useMedia('(max-width: 1023px)')
/** Between that and a full desktop, the hero's copy column tightens to give the demo room. */
export const useCompact = () => useMedia('(max-width: 1199px)')

// Where the "reading line" sits. The thread fills up to here and nodes light as they cross it.
// styles.css has the same line, for browsers that can run the fill as a CSS scroll animation.
const LINE = '62%'
const CSS_SCROLL = CSS.supports('animation-timeline: view()')

/**
 * One segment of the spine, owned by a section. Track + scroll-linked fill + nodes.
 * Segments butt up against each other, so together they read as one continuous thread.
 *
 * The fill is uncovered, not stretched, so gradient fills keep their shape: a clipping box slides
 * down as the fill inside slides up by the same amount. Only transforms move, so nothing repaints.
 *
 * iOS Safari can leave a CSS scroll animation at a stale position after the page scrolls back out of
 * its range, so a segment that is wholly empty or full (`rest`) is pinned there instead.
 */
export function Spine({ nodes = [], fill, track = '#25282e', bg = 'var(--ink)', length, fadeTop, onLit }) {
  const ref = useRef(null)
  const [lit, setLit] = useState(() => nodes.map(() => false))
  const [rest, setRest] = useState('empty')
  const { scrollYProgress } = useScroll({ target: ref, offset: [`start ${LINE}`, `end ${LINE}`] })
  const down = useTransform(scrollYProgress, (v) => `translateY(${(v - 1) * 100}%)`)
  const up = useTransform(scrollYProgress, (v) => `translateY(${(1 - v) * 100}%)`)

  useMotionValueEvent(scrollYProgress, 'change', (v) => {
    setRest(v <= 0 ? 'empty' : v >= 1 ? 'full' : null)
    const h = ref.current?.offsetHeight ?? 0
    const next = nodes.map((n) => v * h >= n.top + n.size / 2 - 2)
    if (next.some((x, i) => x !== lit[i])) {
      setLit(next)
      next.forEach((x, i) => x && !lit[i] && onLit?.(i))
    }
  })

  const mask = fadeTop ? { maskImage: `linear-gradient(transparent, #000 ${fadeTop}px)`, WebkitMaskImage: `linear-gradient(transparent, #000 ${fadeTop}px)` } : null

  return (
    <div ref={ref} className="spine" style={{ height: length, alignSelf: length ? 'start' : 'stretch' }}>
      {/* The fade sits on the line alone, so it never touches the nodes. */}
      <div className="spine-line" style={{ background: track, ...mask }}>
        <motion.div className={`spine-reveal ${rest ?? ''}`} style={CSS_SCROLL ? undefined : { transform: down }}>
          <motion.div className="spine-fill" style={{ background: fill, ...(CSS_SCROLL ? null : { transform: up }) }} />
        </motion.div>
      </div>
      {nodes.map((n, i) => (
        <Node key={i} {...n} bg={bg} lit={lit[i]} />
      ))}
    </div>
  )
}

function Node({ kind, top, size, color, label, bg, lit }) {
  const reduce = useReducedMotion()
  const left = 12 - size / 2
  const pop = lit && !reduce ? { scale: [1, 1.28, 1] } : { scale: 1 }
  const t = { duration: 0.45, ease: EASE_OUT }

  if (kind === 'num') {
    return (
      <motion.div
        className="node mono"
        style={{ top, left, width: size, height: size, fontSize: 12, fontWeight: 600 }}
        initial={false}
        animate={{
          backgroundColor: lit ? color : '#1c1e23',
          color: lit ? '#101216' : '#6e7078',
          boxShadow: lit ? `0 0 0 6px ${color}22` : '0 0 0 1px #2e3036',
          ...pop,
        }}
        transition={t}
      >
        {label}
      </motion.div>
    )
  }
  if (kind === 'ring') {
    return (
      <motion.div
        className="node"
        style={{ top, left, width: size, height: size, backgroundColor: bg, borderStyle: 'solid', borderWidth: 2 }}
        initial={false}
        animate={{ borderColor: lit ? color : '#34373e', ...pop }}
        transition={t}
      />
    )
  }
  if (kind === 'end') {
    return (
      <motion.div
        className="node"
        style={{ top, left, width: size, height: size }}
        initial={false}
        animate={{ backgroundColor: lit ? color : '#2a2c32', ...pop }}
        transition={t}
      >
        {lit && !reduce && (
          <motion.span
            style={{ position: 'absolute', inset: 0, borderRadius: 999, background: color }}
            initial={{ scale: 1, opacity: 0.35 }}
            animate={{ scale: 2.4, opacity: 0 }}
            transition={{ duration: 2.2, ease: 'easeOut', repeat: Infinity, repeatDelay: 1.2 }}
          />
        )}
      </motion.div>
    )
  }
  // dot
  return (
    <motion.div
      className="node"
      style={{ top, left, width: size, height: size }}
      initial={false}
      animate={{ backgroundColor: lit ? color : '#2e3036', ...pop }}
      transition={t}
    />
  )
}

/** Fade + rise once when scrolled into view. */
export function Reveal({ children, delay = 0, y = 14, x = 0, as = 'div', style, className, amount }) {
  const M = motion[as]
  return (
    <M
      className={className}
      style={style}
      initial={{ opacity: 0, y, x }}
      whileInView={{ opacity: 1, y: 0, x: 0 }}
      viewport={{ once: true, margin: '0px 0px -12% 0px', amount }}
      transition={{ duration: 0.7, ease: EASE_OUT, delay }}
    >
      {children}
    </M>
  )
}
