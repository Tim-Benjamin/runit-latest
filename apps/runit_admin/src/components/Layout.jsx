import { useState } from 'react'
import { NavLink, Outlet, useLocation } from 'react-router-dom'
import { AnimatePresence, motion } from 'framer-motion'
import {
  BarChart3, Bike, CircleDot, LogOut, Map, MapPin, Megaphone, Menu, Package,
  ShieldCheck, Store, Users, Wallet, School,
} from 'lucide-react'
import { useAdmin } from '../context/AdminContext'
import { Avatar } from './ui'

export const NAV = [
  { group: 'Operate' },
  { to: '/', label: 'Overview', icon: BarChart3, end: true },
  { to: '/map', label: 'Live map', icon: Map },
  { to: '/orders', label: 'Orders', icon: Package },
  { to: '/runners', label: 'Runners', icon: Bike },
  { to: '/customers', label: 'Customers', icon: Users },
  { to: '/payments', label: 'Commission', icon: Wallet },
  { group: 'Engage' },
  { to: '/marketplace', label: 'Marketplace', icon: Store },
  { to: '/statuses', label: 'Statuses', icon: CircleDot },
  { to: '/announcements', label: 'Announcements', icon: Megaphone },
  { group: 'Campus' },
  { to: '/campus', label: 'Campus settings', icon: School },
  { to: '/places', label: 'Campus places', icon: MapPin },
  { to: '/admins', label: 'Admins', icon: ShieldCheck },
]

const MOBILE = ['/', '/map', '/orders', '/runners']

function CampusPicker() {
  const { campuses, campus, chooseCampus } = useAdmin()
  if (!campuses?.length) return null
  return (
    <select className="select" style={{ width: 'auto', borderRadius: 999, fontWeight: 700 }}
      value={campus?.id} onChange={(e) => chooseCampus(e.target.value)}>
      {campuses.map((c) => <option key={c.id} value={c.id}>{c.code} · {c.name}</option>)}
    </select>
  )
}

export default function Layout() {
  const { profile, signOut, session } = useAdmin()
  const [more, setMore] = useState(false)
  const loc = useLocation()

  return (
    <div className="shell">
      <aside className="sidebar">
        <div className="brand">
          <div className="brand-mark"><b>R</b><i /></div>
          <div className="brand-name">RunIt<span>ADMIN</span></div>
        </div>
        <nav className="nav">
          {NAV.map((n, i) => n.group
            ? <div key={i} className="nav-label">{n.group}</div>
            : (
              <NavLink key={n.to} to={n.to} end={n.end}>
                {({ isActive }) => (
                  <>
                    {isActive && <motion.span layoutId="nav-pill" className="pill-bg" transition={{ type: 'spring', stiffness: 480, damping: 36 }} />}
                    <n.icon size={18} /> {n.label}
                  </>
                )}
              </NavLink>
            ))}
        </nav>
        <div className="sidebar-foot row">
          <Avatar name={profile?.full_name} url={profile?.avatar_url} size={34} />
          <div className="grow">
            <div className="ellipsis" style={{ fontWeight: 700 }}>{profile?.full_name || 'Admin'}</div>
            <div className="ellipsis small" style={{ opacity: 0.6 }}>{session?.user?.email}</div>
          </div>
          <button className="btn ghost icon sm" style={{ color: 'var(--sand)' }} title="Sign out" onClick={signOut}><LogOut size={17} /></button>
        </div>
      </aside>

      <div className="main">
        <header className="topbar">
          <div className="grow row">
            <span className="live" />
            <span className="muted small" style={{ fontWeight: 700 }}>Live</span>
          </div>
          <CampusPicker />
        </header>
        <AnimatePresence mode="wait">
          <motion.div key={loc.pathname} initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} transition={{ duration: 0.15 }}>
            <Outlet />
          </motion.div>
        </AnimatePresence>
      </div>

      {/* Phone: floating pill, like the apps */}
      <nav className="mobile-nav">
        {NAV.filter((n) => MOBILE.includes(n.to)).map((n) => (
          <NavLink key={n.to} to={n.to} end={n.end}>
            {({ isActive }) => (
              <>
                {isActive && <motion.span layoutId="mnav-pill" className="pill-bg" transition={{ type: 'spring', stiffness: 480, damping: 36 }} />}
                <n.icon size={20} /><span>{n.label.split(' ')[0]}</span>
              </>
            )}
          </NavLink>
        ))}
        <button onClick={() => setMore(true)}><Menu size={20} /><span>More</span></button>
      </nav>

      <AnimatePresence>
        {more && (
          <>
            <motion.div className="scrim" onClick={() => setMore(false)} initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} />
            <motion.div className="card" style={{ position: 'fixed', left: 12, right: 12, bottom: 96, zIndex: 52, padding: 10 }}
              initial={{ y: 40, opacity: 0 }} animate={{ y: 0, opacity: 1 }} exit={{ y: 40, opacity: 0 }}
              transition={{ type: 'spring', stiffness: 400, damping: 32 }}>
              <div style={{ display: 'grid', gridTemplateColumns: 'repeat(3, 1fr)', gap: 6 }}>
                {NAV.filter((n) => n.to && !MOBILE.includes(n.to)).map((n) => (
                  <NavLink key={n.to} to={n.to} onClick={() => setMore(false)}
                    style={{ display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 6, padding: 14, borderRadius: 14, textDecoration: 'none', color: 'var(--ink)', fontWeight: 700, fontSize: 12, textAlign: 'center' }}>
                    <n.icon size={22} color="var(--cyprus)" />{n.label}
                  </NavLink>
                ))}
                <button onClick={signOut} className="btn ghost" style={{ height: 'auto', flexDirection: 'column', padding: 14, fontSize: 12 }}><LogOut size={22} />Sign out</button>
              </div>
            </motion.div>
          </>
        )}
      </AnimatePresence>
    </div>
  )
}
