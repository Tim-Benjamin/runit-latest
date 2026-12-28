import { useCallback, useEffect, useRef, useState } from 'react'
import { supabase } from './supabase'

/** Runs an async loader; re-runs when deps change. */
export function useLoad(loader, deps = []) {
  const [state, setState] = useState({ data: null, error: null, loading: true })
  const seq = useRef(0)
  const run = useCallback(async () => {
    const id = ++seq.current
    setState((s) => ({ ...s, loading: true }))
    try {
      const data = await loader()
      if (id === seq.current) setState({ data, error: null, loading: false })
    } catch (error) {
      if (id === seq.current) setState((s) => ({ data: s.data, error, loading: false }))
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, deps)
  useEffect(() => { run() }, [run])
  return { ...state, reload: run, setData: (d) => setState((s) => ({ ...s, data: typeof d === 'function' ? d(s.data) : d })) }
}

/**
 * Calls onChange for Postgres changes on the given tables (RLS applies).
 * tables: [{ table, filter? }]
 */
export function useRealtime(key, tables, onChange) {
  const cb = useRef(onChange)
  cb.current = onChange
  useEffect(() => {
    if (!supabase || !key) return
    let channel = supabase.channel(`admin-${key}-${Math.random().toString(36).slice(2)}`)
    for (const t of tables) {
      channel = channel.on('postgres_changes', { event: '*', schema: 'public', table: t.table, filter: t.filter },
        (payload) => cb.current(payload))
    }
    channel.subscribe()
    return () => { supabase.removeChannel(channel) }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key])
}

/** Re-renders every `ms` (for "2 min ago" labels). */
export function useTick(ms = 15000) {
  const [, set] = useState(0)
  useEffect(() => {
    const t = setInterval(() => set((n) => n + 1), ms)
    return () => clearInterval(t)
  }, [ms])
}

export function useDebounced(value, ms = 300) {
  const [v, setV] = useState(value)
  useEffect(() => {
    const t = setTimeout(() => setV(value), ms)
    return () => clearTimeout(t)
  }, [value, ms])
  return v
}
