import { createContext, useCallback, useContext, useEffect, useRef, useState } from 'react'
import { AnimatePresence, animate, motion, useInView } from 'framer-motion'
import { Check, Inbox, X } from 'lucide-react'
import { initials, STATUS, RUNNER_STATUS } from '../lib/format'

// ── Toasts ──────────────────────────────────────────────────────────────────
const ToastCtx = createContext(() => {})
export function ToastProvider({ children }) {
  const [items, setItems] = useState([])
  const push = useCallback((message, kind = 'ok') => {
    const id = Math.random()
    setItems((x) => [...x, { id, message, kind }])
    setTimeout(() => setItems((x) => x.filter((t) => t.id !== id)), 3800)
  }, [])
  return (
    <ToastCtx.Provider value={push}>
      {children}
      <div className="toasts">
        <AnimatePresence>
          {items.map((t) => (
            <motion.div key={t.id} className={`toast ${t.kind === 'error' ? 'error' : ''}`}
              initial={{ opacity: 0, y: 20, scale: 0.9 }} animate={{ opacity: 1, y: 0, scale: 1 }}
              exit={{ opacity: 0, y: 10, scale: 0.95 }} transition={{ type: 'spring', stiffness: 420, damping: 28 }}>
              {t.kind === 'error' ? <X size={16} /> : <Check size={16} />} {t.message}
            </motion.div>
          ))}
        </AnimatePresence>
      </div>
    </ToastCtx.Provider>
  )
}
export const useToast = () => useContext(ToastCtx)

// ── Button that shows progress for async handlers ──────────────────────────
export function Button({ children, onClick, variant = '', size = '', icon, className = '', disabled, type = 'button', title }) {
  const [busy, setBusy] = useState(false)
  const toast = useToast()
  const handle = async (e) => {
    if (!onClick || busy) return
    const r = onClick(e)
    if (r && typeof r.then === 'function') {
      setBusy(true)
      try { await r } catch (err) { toast(err.message || String(err), 'error') } finally { setBusy(false) }
    }
  }
  return (
    <motion.button whileTap={{ scale: 0.95 }} type={type} title={title}
      className={`btn ${variant} ${size} ${className}`} onClick={handle} disabled={disabled || busy}>
      {busy ? <span className="spinner" style={{ width: 16, height: 16, borderWidth: 2 }} /> : icon}
      {children}
    </motion.button>
  )
}

// ── Count-up number ────────────────────────────────────────────────────────
export function CountUp({ value, format = (v) => Math.round(v).toLocaleString('en-GH'), duration = 1.1 }) {
  const ref = useRef(null)
  const inView = useInView(ref, { once: true })
  const prev = useRef(0)
  useEffect(() => {
    if (!inView || !ref.current) return
    const node = ref.current
    const controls = animate(prev.current, Number(value) || 0, {
      duration, ease: [0.16, 1, 0.3, 1],
      onUpdate: (v) => { node.textContent = format(v) },
    })
    prev.current = Number(value) || 0
    return () => controls.stop()
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [value, inView])
  return <span ref={ref} className="num">{format(0)}</span>
}

export function Stat({ label, value, format, hint, icon: Icon, color = 'var(--cyprus)', dark, delay = 0 }) {
  return (
    <motion.div className={`card stat ${dark ? 'dark' : ''}`}
      initial={{ opacity: 0, y: 14 }} animate={{ opacity: 1, y: 0 }} transition={{ delay, type: 'spring', stiffness: 260, damping: 26 }}>
      <div className="label">
        {Icon && <span className="icon" style={{ background: dark ? 'rgb(240 237 228 / 12%)' : `${color}1a`, color: dark ? 'var(--mint)' : color }}><Icon size={18} /></span>}
        {label}
      </div>
      <div className="value"><CountUp value={value} format={format} /></div>
      {hint && <div className="hint">{hint}</div>}
    </motion.div>
  )
}

export function StatusBadge({ status }) {
  const s = STATUS[status] ?? { label: status, color: '#8a9692' }
  return <span className="badge" style={{ background: `${s.color}1f`, color: s.color }}><span className="dot" style={{ background: s.color }} />{s.label}</span>
}

export function RunnerBadge({ status }) {
  const s = RUNNER_STATUS[status] ?? { label: status, color: '#8a9692' }
  return <span className="badge" style={{ background: `${s.color}1f`, color: s.color }}>{s.label}</span>
}

export function Badge({ color = 'var(--cyprus)', children }) {
  return <span className="badge" style={{ background: `color-mix(in srgb, ${color} 13%, transparent)`, color }}>{children}</span>
}

export function Avatar({ name, url, size = 38, color }) {
  return url
    ? <img src={url} alt="" className="avatar" style={{ width: size, height: size, objectFit: 'cover' }} />
    : <div className="avatar" style={{ width: size, height: size, fontSize: size * 0.36, background: color }}>{initials(name)}</div>
}

export function Spinner() { return <span className="spinner" /> }

export function Empty({ icon: Icon = Inbox, title, children }) {
  return (
    <div className="empty">
      <Icon size={42} />
      <div style={{ fontWeight: 700, color: 'var(--ink)' }}>{title}</div>
      {children && <div className="small" style={{ marginTop: 4 }}>{children}</div>}
    </div>
  )
}

export function Skeleton({ h = 18, w = '100%', style }) {
  return <div className="skeleton" style={{ height: h, width: w, ...style }} />
}

/** Segmented control with a sliding highlight. */
export function Seg({ value, onChange, options, id = 'seg' }) {
  return (
    <div className="seg">
      {options.map((o) => (
        <button key={o.value} className={value === o.value ? 'on' : ''} onClick={() => onChange(o.value)}>
          {value === o.value && <motion.span layoutId={`${id}-bg`} className="seg-bg" transition={{ type: 'spring', stiffness: 500, damping: 36 }} />}
          {o.label}{o.count != null && <span className="muted small"> · {o.count}</span>}
        </button>
      ))}
    </div>
  )
}

export function Switch({ on, onChange, disabled }) {
  return <button type="button" disabled={disabled} className={`switch ${on ? 'on' : ''}`} onClick={() => onChange(!on)} aria-pressed={on} />
}

export function Field({ label, children, hint }) {
  return (
    <label className="field">
      <span>{label}</span>
      {children}
      {hint && <small className="muted">{hint}</small>}
    </label>
  )
}

export function Drawer({ open, onClose, title, subtitle, actions, children }) {
  useEffect(() => {
    if (!open) return
    const onKey = (e) => e.key === 'Escape' && onClose()
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [open, onClose])
  return (
    <AnimatePresence>
      {open && (
        <>
          <motion.div className="scrim" onClick={onClose} initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} />
          <motion.aside className="drawer" initial={{ x: '100%' }} animate={{ x: 0 }} exit={{ x: '100%' }}
            transition={{ type: 'spring', stiffness: 330, damping: 34 }}>
            <div className="drawer-head">
              <div className="grow">
                <h2 className="ellipsis">{title}</h2>
                {subtitle && <div className="muted small">{subtitle}</div>}
              </div>
              {actions}
              <button className="btn ghost icon" onClick={onClose} aria-label="Close"><X size={20} /></button>
            </div>
            <div className="drawer-body">{children}</div>
          </motion.aside>
        </>
      )}
    </AnimatePresence>
  )
}

export function Modal({ open, onClose, children }) {
  return (
    <AnimatePresence>
      {open && (
        <>
          <motion.div className="scrim" onClick={onClose} initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} />
          <div className="modal-wrap">
            <motion.div className="modal" initial={{ opacity: 0, scale: 0.92, y: 20 }} animate={{ opacity: 1, scale: 1, y: 0 }}
              exit={{ opacity: 0, scale: 0.95 }} transition={{ type: 'spring', stiffness: 380, damping: 30 }}>
              {children}
            </motion.div>
          </div>
        </>
      )}
    </AnimatePresence>
  )
}

/** Ask for a short reason, then run onConfirm(reason). */
export function ReasonModal({ open, onClose, title, body, confirmLabel = 'Confirm', danger, onConfirm, placeholder }) {
  const [reason, setReason] = useState('')
  useEffect(() => { if (open) setReason('') }, [open])
  return (
    <Modal open={open} onClose={onClose}>
      <h2>{title}</h2>
      {body && <p className="muted">{body}</p>}
      <textarea className="textarea" autoFocus value={reason} onChange={(e) => setReason(e.target.value)} placeholder={placeholder ?? 'Reason'} />
      <div className="row" style={{ justifyContent: 'flex-end', marginTop: 14 }}>
        <Button variant="ghost" onClick={onClose}>Back</Button>
        <Button variant={danger ? 'danger' : ''} disabled={reason.trim().length < 3}
          onClick={async () => { await onConfirm(reason.trim()); onClose() }}>{confirmLabel}</Button>
      </div>
    </Modal>
  )
}

/** Page enter animation. */
export function Page({ title, subtitle, actions, children }) {
  return (
    <motion.div className="page" initial={{ opacity: 0, y: 12 }} animate={{ opacity: 1, y: 0 }}
      transition={{ duration: 0.35, ease: [0.16, 1, 0.3, 1] }}>
      <div className="page-head">
        <div>
          <h1>{title}</h1>
          {subtitle && <p>{subtitle}</p>}
        </div>
        {actions && <div className="row wrap">{actions}</div>}
      </div>
      {children}
    </motion.div>
  )
}
