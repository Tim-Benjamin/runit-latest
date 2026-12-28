// RunIt · push
// Called by the database (pg_net) whenever someone should get a notification.
// Sends to every device the user has signed in on, through FCM HTTP v1.
//
// Secrets: FCM_SERVICE_ACCOUNT (the Firebase service-account JSON, one line)
//          PUSH_SECRET         (same value as private.settings.push_secret)
// Deploy:  npx supabase functions deploy push --no-verify-jwt
import { adminClient, json, safeEqual } from '../_shared/clients.ts'
import { sendFcm, serviceAccount, type ServiceAccount } from '../_shared/fcm.ts'

interface PushRequest {
  user_id: string
  app: 'user' | 'runner'
  kind: string
  order_id?: string
  title?: string
  body?: string
  expires_at?: string
}

// ── Message shapes ─────────────────────────────────────────────────────────
// Rings are data-only so the runner app shows its own full-screen, ringing
// notification. Everything else is a normal notification on the "orders" channel.
function messageFor(token: string, p: PushRequest) {
  const data: Record<string, string> = {
    kind: p.kind,
    order_id: p.order_id ?? '',
    title: p.title ?? '',
    body: p.body ?? '',
    expires_at: p.expires_at ?? '',
  }
  if (p.kind === 'ring' || p.kind === 'ring_end') {
    return {
      token,
      data,
      android: { priority: 'HIGH', ttl: p.kind === 'ring' ? '25s' : '60s' },
    }
  }
  return {
    token,
    data,
    notification: { title: p.title ?? 'RunIt', body: p.body ?? '' },
    android: {
      priority: 'HIGH',
      notification: {
        channel_id: 'orders',
        tag: p.order_id ?? p.kind, // newer status replaces the older one
        default_sound: true,
      },
    },
  }
}

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json({ error: 'POST only' }, 405)
  const secret = Deno.env.get('PUSH_SECRET') ?? ''
  if (!secret || !safeEqual(req.headers.get('x-push-secret') ?? '', secret)) {
    return json({ error: 'Unauthorized' }, 401)
  }

  let p: PushRequest
  try {
    p = await req.json()
  } catch {
    return json({ error: 'Bad JSON' }, 400)
  }
  if (!p.user_id || !p.app || !p.kind) return json({ error: 'user_id, app and kind are required' }, 400)

  let sa: ServiceAccount
  try {
    sa = serviceAccount()
  } catch (e) {
    return json({ error: (e as Error).message }, 500)
  }

  const db = adminClient()
  const { data: rows, error } = await db
    .from('push_tokens')
    .select('token')
    .eq('user_id', p.user_id)
    .eq('app', p.app)
  if (error) return json({ error: error.message }, 500)
  if (!rows?.length) return json({ sent: 0, reason: 'no devices' })

  let sent = 0
  const dead: string[] = []

  await Promise.all(rows.map(async ({ token }: { token: string }) => {
    const res = await sendFcm(sa, messageFor(token, p))
    if (res.ok) {
      sent++
      return
    }
    const body = await res.json().catch(() => ({}))
    const code = JSON.stringify(body)
    // Uninstalled app / stale token → forget it.
    if (res.status === 404 || code.includes('UNREGISTERED') || code.includes('INVALID_ARGUMENT')) {
      dead.push(token)
    } else {
      console.error('FCM error', res.status, code)
    }
  }))

  if (dead.length) await db.from('push_tokens').delete().in('token', dead)
  return json({ sent, removed: dead.length })
})
