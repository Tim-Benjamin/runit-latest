import { useState } from 'react'
import { motion } from 'framer-motion'

/** Grouped bars per day: orders (sand) and delivered (cyprus). */
export function DayBars({ series = [], height = 220 }) {
  const [hover, setHover] = useState(null)
  const max = Math.max(1, ...series.map((d) => d.orders))
  const w = 100 / Math.max(series.length, 1)
  return (
    <div style={{ position: 'relative' }}>
      <svg viewBox={`0 0 100 ${height / 3}`} preserveAspectRatio="none" style={{ width: '100%', height }}>
        {[0.25, 0.5, 0.75].map((f) => (
          <line key={f} x1="0" x2="100" y1={(height / 3) * f} y2={(height / 3) * f} stroke="var(--line-soft)" strokeWidth="0.2" />
        ))}
        {series.map((d, i) => {
          const H = height / 3 - 6
          const ho = (d.orders / max) * H
          const hd = (d.delivered / max) * H
          const x = i * w + w * 0.18
          return (
            <g key={d.day} onMouseEnter={() => setHover(i)} onMouseLeave={() => setHover(null)}>
              <rect x={i * w} y="0" width={w} height={height / 3} fill="transparent" />
              <motion.rect x={x} width={w * 0.3} rx="0.8" fill="var(--sand-2)"
                initial={{ height: 0, y: H + 6 }} animate={{ height: ho, y: H + 6 - ho }} transition={{ delay: i * 0.03, type: 'spring', stiffness: 160, damping: 20 }} />
              <motion.rect x={x + w * 0.34} width={w * 0.3} rx="0.8" fill={hover === i ? 'var(--mint)' : 'var(--cyprus)'}
                initial={{ height: 0, y: H + 6 }} animate={{ height: hd, y: H + 6 - hd }} transition={{ delay: 0.1 + i * 0.03, type: 'spring', stiffness: 160, damping: 20 }} />
            </g>
          )
        })}
      </svg>
      <div className="row" style={{ justifyContent: 'space-between', marginTop: 6 }}>
        {series.map((d, i) => (
          <span key={d.day} className="small muted" style={{ width: `${w}%`, textAlign: 'center', fontWeight: hover === i ? 800 : 500 }}>
            {new Date(d.day).toLocaleDateString('en-GH', { weekday: 'narrow' })}
          </span>
        ))}
      </div>
      {hover != null && series[hover] && (
        <div className="card" style={{ position: 'absolute', top: 0, left: `min(${hover * w}%, calc(100% - 170px))`, padding: '8px 12px', pointerEvents: 'none', fontSize: 12 }}>
          <b>{new Date(series[hover].day).toLocaleDateString('en-GH', { weekday: 'short', day: 'numeric', month: 'short' })}</b>
          <div>{series[hover].orders} orders · {series[hover].delivered} delivered</div>
          <div className="muted">GH₵{Number(series[hover].commission).toFixed(2)} commission</div>
        </div>
      )}
    </div>
  )
}

/** Donut with animated segments. parts: [{label, value, color}] */
export function Donut({ parts, size = 170, center }) {
  const total = parts.reduce((s, p) => s + p.value, 0) || 1
  const r = 15.9
  let acc = 0
  return (
    <div className="row" style={{ gap: 20, alignItems: 'center', flexWrap: 'wrap' }}>
      <div style={{ position: 'relative', width: size, height: size }}>
        <svg viewBox="0 0 36 36" style={{ width: size, height: size, transform: 'rotate(-90deg)' }}>
          <circle cx="18" cy="18" r={r} fill="none" stroke="var(--sand-2)" strokeWidth="3.6" />
          {parts.map((p, i) => {
            const len = (p.value / total) * 100
            const el = (
              <motion.circle key={p.label} cx="18" cy="18" r={r} fill="none" stroke={p.color} strokeWidth="3.6"
                strokeDasharray={`${len} ${100 - len}`} strokeDashoffset={-acc} pathLength="100"
                initial={{ strokeDasharray: `0 100` }} animate={{ strokeDasharray: `${Math.max(len - 0.6, 0)} ${100 - len + 0.6}` }}
                transition={{ delay: 0.15 + i * 0.08, duration: 0.8, ease: [0.16, 1, 0.3, 1] }} />
            )
            acc += len
            return el
          })}
        </svg>
        <div style={{ position: 'absolute', inset: 0, display: 'grid', placeItems: 'center', textAlign: 'center' }}>{center}</div>
      </div>
      <div className="stack" style={{ gap: 6 }}>
        {parts.map((p) => (
          <div key={p.label} className="row small" style={{ fontWeight: 600 }}>
            <span className="dot" style={{ background: p.color }} />{p.label}<span className="muted num">{p.value}</span>
          </div>
        ))}
      </div>
    </div>
  )
}
