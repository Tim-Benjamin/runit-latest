import { useState } from 'react'
import { motion } from 'framer-motion'
import { Lock, Mail } from 'lucide-react'
import { supabase } from '../lib/supabase'
import { Button, Field } from '../components/ui'

const words = ['orders', 'runners', 'statuses', 'campuses']

export default function Login() {
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [error, setError] = useState(null)

  const signIn = async () => {
    setError(null)
    const { error } = await supabase.auth.signInWithPassword({ email: email.trim(), password })
    if (error) setError(error.message === 'Invalid login credentials' ? 'Wrong email or password.' : error.message)
  }

  const google = async () => {
    const { error } = await supabase.auth.signInWithOAuth({ provider: 'google', options: { redirectTo: window.location.origin } })
    if (error) setError(error.message)
  }

  return (
    <div className="login">
      <div className="login-art">
        <div className="brand" style={{ padding: 0 }}>
          <div className="brand-mark"><b>R</b><i /></div>
          <div className="brand-name">RunIt<span>ADMIN</span></div>
        </div>
        <div>
          <motion.h1 initial={{ opacity: 0, y: 20 }} animate={{ opacity: 1, y: 0 }} transition={{ duration: 0.6, ease: [0.16, 1, 0.3, 1] }}>
            Every run on campus, <em>live</em> in one place.
          </motion.h1>
          <div className="row wrap" style={{ marginTop: 22 }}>
            {words.map((w, i) => (
              <motion.span key={w} className="badge" style={{ background: 'rgb(240 237 228 / 12%)', color: 'var(--sand)', fontSize: 13, padding: '6px 14px' }}
                initial={{ opacity: 0, y: 10 }} animate={{ opacity: 1, y: 0 }} transition={{ delay: 0.3 + i * 0.08 }}>{w}</motion.span>
            ))}
          </div>
        </div>
        <svg viewBox="0 0 400 200" style={{ position: 'absolute', right: -40, bottom: -20, width: 460, opacity: 0.18 }}>
          <motion.path d="M10 180 C 80 40, 160 160, 230 60 S 360 120, 390 20" fill="none" stroke="#00c9a7" strokeWidth="5" strokeLinecap="round"
            strokeDasharray="8 14" initial={{ pathLength: 0 }} animate={{ pathLength: 1 }} transition={{ duration: 2.4, ease: 'easeInOut' }} />
        </svg>
        <div className="small" style={{ opacity: 0.6 }}>© RunIt Ghana</div>
      </div>

      <div className="login-form">
        <form className="stack" onSubmit={(e) => { e.preventDefault() }}>
          <h2 style={{ fontSize: 28 }}>Sign in</h2>
          <p className="muted" style={{ marginTop: -6 }}>Admins only. Use your RunIt account.</p>
          <Field label="Email">
            <div className="search"><Mail size={16} /><input className="input" type="email" autoComplete="email" value={email} onChange={(e) => setEmail(e.target.value)} /></div>
          </Field>
          <Field label="Password">
            <div className="search"><Lock size={16} /><input className="input" type="password" autoComplete="current-password" value={password} onChange={(e) => setPassword(e.target.value)} /></div>
          </Field>
          {error && <motion.div initial={{ x: -6 }} animate={{ x: [6, -4, 2, 0] }} style={{ color: 'var(--coral)', fontWeight: 600 }}>{error}</motion.div>}
          <Button type="submit" onClick={signIn} disabled={!email || !password}>Sign in</Button>
          <div className="row" style={{ margin: '4px 0' }}><hr style={{ flex: 1, borderColor: 'var(--line)' }} /><span className="muted small">or</span><hr style={{ flex: 1, borderColor: 'var(--line)' }} /></div>
          <Button variant="secondary" onClick={google} icon={<svg width="18" height="18" viewBox="0 0 48 48"><path fill="#FFC107" d="M43.6 20.5H42V20H24v8h11.3C33.7 32.7 29.2 36 24 36c-6.6 0-12-5.4-12-12s5.4-12 12-12c3.1 0 5.8 1.2 7.9 3l5.7-5.7C34 6.1 29.3 4 24 4 12.9 4 4 12.9 4 24s8.9 20 20 20 20-8.9 20-20c0-1.3-.1-2.4-.4-3.5z"/><path fill="#FF3D00" d="m6.3 14.7 6.6 4.8C14.7 15.1 19 12 24 12c3.1 0 5.8 1.2 7.9 3l5.7-5.7C34 6.1 29.3 4 24 4 16.3 4 9.7 8.3 6.3 14.7z"/><path fill="#4CAF50" d="M24 44c5.2 0 9.9-2 13.4-5.2l-6.2-5.2C29.2 35.1 26.7 36 24 36c-5.2 0-9.6-3.3-11.3-7.9l-6.5 5C9.5 39.6 16.2 44 24 44z"/><path fill="#1976D2" d="M43.6 20.5H42V20H24v8h11.3c-.8 2.2-2.2 4.2-4.1 5.6l6.2 5.2C37 39.2 44 34 44 24c0-1.3-.1-2.4-.4-3.5z"/></svg>}>
            Continue with Google
          </Button>
        </form>
      </div>
    </div>
  )
}
