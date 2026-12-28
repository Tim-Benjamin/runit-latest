import { BrowserRouter, Navigate, Route, Routes } from 'react-router-dom'
import { configured } from './lib/supabase'
import { AdminProvider, useAdmin } from './context/AdminContext'
import { Empty, Spinner, ToastProvider } from './components/ui'
import Layout from './components/Layout'
import Login from './pages/Login'
import Overview from './pages/Overview'
import LiveMap from './pages/LiveMap'
import Orders from './pages/Orders'
import Runners from './pages/Runners'
import Customers from './pages/Customers'
import Payments from './pages/Payments'
import Statuses from './pages/Statuses'
import Marketplace from './pages/Marketplace'
import Announcements from './pages/Announcements'
import CampusSettings from './pages/CampusSettings'
import Places from './pages/Places'
import Admins from './pages/Admins'
import { ShieldAlert } from 'lucide-react'

function Gate() {
  const { session, campuses, campus, signOut } = useAdmin()
  if (session === undefined || (session && campuses === null)) {
    return <div style={{ height: '100%', display: 'grid', placeItems: 'center' }}><Spinner /></div>
  }
  if (!session) return <Login />
  if (!campuses.length || !campus) {
    return (
      <div style={{ height: '100%', display: 'grid', placeItems: 'center', padding: 20 }}>
        <div className="card card-pad" style={{ maxWidth: 420 }}>
          <Empty icon={ShieldAlert} title="This account isn’t an admin">
            Signed in as {session.user.email}. Ask a super admin to add you, or sign in with your admin account.
          </Empty>
          <button className="btn" style={{ width: '100%' }} onClick={signOut}>Sign out</button>
        </div>
      </div>
    )
  }
  return (
    <Routes>
      <Route element={<Layout />}>
        <Route index element={<Overview />} />
        <Route path="map" element={<LiveMap />} />
        <Route path="orders" element={<Orders />} />
        <Route path="runners" element={<Runners />} />
        <Route path="customers" element={<Customers />} />
        <Route path="payments" element={<Payments />} />
        <Route path="marketplace" element={<Marketplace />} />
        <Route path="statuses" element={<Statuses />} />
        <Route path="announcements" element={<Announcements />} />
        <Route path="campus" element={<CampusSettings />} />
        <Route path="places" element={<Places />} />
        <Route path="admins" element={<Admins />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Route>
    </Routes>
  )
}

export default function App() {
  if (!configured) {
    return (
      <div style={{ height: '100%', display: 'grid', placeItems: 'center', padding: 20 }}>
        <div className="card card-pad" style={{ maxWidth: 460 }}>
          <h2>Almost there</h2>
          <p className="muted">Copy <code>.env.example</code> to <code>.env.local</code>, fill in your Supabase URL and publishable key, then restart <code>npm run dev</code>.</p>
        </div>
      </div>
    )
  }
  return (
    <BrowserRouter>
      <ToastProvider>
        <AdminProvider>
          <Gate />
        </AdminProvider>
      </ToastProvider>
    </BrowserRouter>
  )
}
