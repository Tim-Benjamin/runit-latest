import { createContext, useCallback, useContext, useEffect, useMemo, useState } from 'react'
import { supabase, rpc } from '../lib/supabase'

const Ctx = createContext(null)
const KEY = 'runit.admin.campus'

export function AdminProvider({ children }) {
  const [session, setSession] = useState(undefined) // undefined = still loading
  const [campuses, setCampuses] = useState(null)
  const [isSuper, setSuper] = useState(false)
  const [profile, setProfile] = useState(null)
  const [campusId, setCampusId] = useState(() => {
    try { return localStorage.getItem(KEY) } catch { return null }
  })

  useEffect(() => {
    supabase.auth.getSession().then(({ data }) => setSession(data.session))
    const { data } = supabase.auth.onAuthStateChange((_e, s) => setSession(s))
    return () => data.subscription.unsubscribe()
  }, [])

  const loadRoles = useCallback(async () => {
    if (!session) { setCampuses(null); return }
    try {
      const [list, sup, me] = await Promise.all([
        rpc('admin_my_campuses'),
        rpc('is_super_admin'),
        supabase.from('profiles').select('id, full_name, avatar_url').eq('id', session.user.id).maybeSingle(),
      ])
      setCampuses(list ?? [])
      setSuper(Boolean(sup))
      setProfile(me.data)
    } catch {
      setCampuses([])
    }
  }, [session])

  useEffect(() => { loadRoles() }, [loadRoles])

  const campus = useMemo(() => {
    if (!campuses?.length) return null
    return campuses.find((c) => c.id === campusId) ?? campuses[0]
  }, [campuses, campusId])

  const chooseCampus = (id) => {
    setCampusId(id)
    try { localStorage.setItem(KEY, id) } catch { /* private mode */ }
  }

  const value = {
    session, campuses, campus, isSuper, profile,
    chooseCampus, reloadCampuses: loadRoles,
    signOut: () => supabase.auth.signOut(),
  }
  return <Ctx.Provider value={value}>{children}</Ctx.Provider>
}

export const useAdmin = () => useContext(Ctx)
