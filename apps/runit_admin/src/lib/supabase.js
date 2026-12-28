import { createClient } from '@supabase/supabase-js'

const url = import.meta.env.VITE_SUPABASE_URL
const key = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY

export const configured = Boolean(url && key)

export const supabase = configured
  ? createClient(url, key, { auth: { persistSession: true, autoRefreshToken: true } })
  : null

/** Unwraps a Supabase response, throwing a readable Error. */
export function must({ data, error }) {
  if (error) throw new Error(error.message || 'Something went wrong')
  return data
}

export async function rpc(name, params) {
  return must(await supabase.rpc(name, params))
}
