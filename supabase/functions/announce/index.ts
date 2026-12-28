// RunIt · announce
// Admin dashboard → push an announcement to every phone in its audience,
// using FCM topics the apps subscribe to: user_<CAMPUS>, runner_<CAMPUS>,
// user_all, runner_all.
//
//   POST { "id": "<announcement id>" }   (signed in as an admin)
//
// Secrets: FCM_SERVICE_ACCOUNT (same as push)
// Deploy:  npx supabase functions deploy announce --no-verify-jwt
import { adminClient, cors, json, userClient } from '../_shared/clients.ts'
import { sendFcm, serviceAccount } from '../_shared/fcm.ts'

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors })
  if (req.method !== 'POST') return json({ error: 'POST only' }, 405)

  const user = userClient(req)
  const { data: auth } = await user.auth.getUser()
  if (!auth?.user) return json({ error: 'Sign in again' }, 401)

  let id: string | undefined
  try {
    id = (await req.json()).id
  } catch { /* handled below */ }
  if (!id) return json({ error: 'id is required' }, 400)

  const db = adminClient()
  const { data: a, error } = await db.from('announcements').select('*').eq('id', id).maybeSingle()
  if (error || !a) return json({ error: 'Announcement not found' }, 404)

  // Same rule as editing it: campus admin of its campus, or super admin for "every campus".
  const { data: allowed } = a.campus_id
    ? await user.rpc('is_campus_admin', { p_campus_id: a.campus_id })
    : await user.rpc('is_super_admin')
  if (!allowed) return json({ error: 'Only admins of this campus can push it' }, 403)

  let scope = 'all'
  if (a.campus_id) {
    const { data: c } = await db.from('campuses').select('code').eq('id', a.campus_id).single()
    scope = c?.code ?? 'all'
  }
  const apps = a.audience === 'users' ? ['user'] : a.audience === 'runners' ? ['runner'] : ['user', 'runner']
  // "every campus" → the *_all topics; one campus → that campus's topics.
  const condition = apps.map((app) => `'${app}_${scope}' in topics`).join(' || ')

  let sa
  try {
    sa = serviceAccount()
  } catch (e) {
    return json({ error: (e as Error).message }, 500)
  }
  const res = await sendFcm(sa, {
    condition,
    notification: { title: a.title, body: a.body ?? '' , ...(a.image_url ? { image: a.image_url } : {}) },
    data: { kind: 'announcement', announcement_id: a.id, order_id: '' },
    android: { priority: 'HIGH', notification: { channel_id: 'news', ...(a.image_url ? { image: a.image_url } : {}) } },
  })
  if (!res.ok) {
    const body = await res.text()
    console.error('FCM', res.status, body)
    return json({ error: 'Firebase refused the push. Check FCM_SERVICE_ACCOUNT.' }, 502)
  }
  await db.from('announcements').update({ push_sent_at: new Date().toISOString() }).eq('id', a.id)
  return json({ sent: true, condition })
})
