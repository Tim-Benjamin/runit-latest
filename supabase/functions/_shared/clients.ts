// Shared helpers for RunIt Edge Functions.
import { createClient, type SupabaseClient } from 'npm:@supabase/supabase-js@2'

export const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
}

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, 'Content-Type': 'application/json' },
  })
}

function key(kind: 'secret' | 'publishable'): string {
  // New API keys come as a JSON map; fall back to the legacy env vars.
  const map = Deno.env.get(kind === 'secret' ? 'SUPABASE_SECRET_KEYS' : 'SUPABASE_PUBLISHABLE_KEYS')
  if (map) {
    try {
      const parsed = JSON.parse(map) as Record<string, string>
      if (parsed.default) return parsed.default
    } catch { /* fall through */ }
  }
  const legacy = Deno.env.get(kind === 'secret' ? 'SUPABASE_SERVICE_ROLE_KEY' : 'SUPABASE_ANON_KEY')
  if (!legacy) throw new Error(`Missing Supabase ${kind} key`)
  return legacy
}

/** Bypasses RLS. Server-side only. */
export function adminClient(): SupabaseClient {
  return createClient(Deno.env.get('SUPABASE_URL')!, key('secret'), {
    auth: { persistSession: false, autoRefreshToken: false },
  })
}

/** Acts as the signed-in caller (RLS and auth.uid() apply). */
export function userClient(req: Request): SupabaseClient {
  return createClient(Deno.env.get('SUPABASE_URL')!, key('publishable'), {
    global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } },
    auth: { persistSession: false, autoRefreshToken: false },
  })
}

/** Constant-time string comparison for secrets. */
export function safeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false
  let diff = 0
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i)
  return diff === 0
}
