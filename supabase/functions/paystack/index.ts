// RunIt · paystack
// Runner app → start or check a commission payment with MoMo.
//
//   POST { "action": "start", "amount": 12.5 }   → { reference, amount, authorization_url }
//   POST { "action": "verify", "reference": "…" } → { status }
//
// Secrets: PAYSTACK_SECRET_KEY (sk_test_… while testing, sk_live_… later)
// Deploy:  npx supabase functions deploy paystack --no-verify-jwt
//          (the function checks the runner's sign-in itself)
import { cors, json, userClient } from '../_shared/clients.ts'
import { settle } from '../_shared/settle.ts'

const PAYSTACK = 'https://api.paystack.co'

/** How long a runner has to finish checkout (same window as my_wallet()). */
const CHECKOUT_WINDOW_MS = 30 * 60 * 1000

async function paystack(path: string, init: RequestInit = {}) {
  const key = Deno.env.get('PAYSTACK_SECRET_KEY')
  if (!key) throw new Error('PAYSTACK_SECRET_KEY is not set')
  const res = await fetch(`${PAYSTACK}${path}`, {
    ...init,
    headers: { Authorization: `Bearer ${key}`, 'Content-Type': 'application/json', ...(init.headers ?? {}) },
  })
  const body = await res.json().catch(() => ({}))
  if (!res.ok || body.status === false) {
    throw new Error(body.message ?? `Paystack error ${res.status}`)
  }
  return body.data
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors })
  if (req.method !== 'POST') return json({ error: 'POST only' }, 405)

  const db = userClient(req)
  const { data: auth } = await db.auth.getUser()
  const user = auth?.user
  if (!user) return json({ error: 'Sign in again to pay' }, 401)

  let input: { action?: string; amount?: number; reference?: string }
  try {
    input = await req.json()
  } catch {
    return json({ error: 'Bad JSON' }, 400)
  }

  try {
    if (input.action === 'verify') {
      if (!input.reference) return json({ error: 'reference is required' }, 400)
      // Only my own payments.
      const { data: mine } = await db.from('commission_payments').select('reference, status, created_at')
        .eq('reference', input.reference).maybeSingle()
      if (!mine) return json({ error: 'Payment not found' }, 404)
      if (mine.status === 'success') return json({ status: mine.status })
      const tx = await paystack(`/transaction/verify/${encodeURIComponent(input.reference)}`)
      // Already closed on our side: only a late success changes that.
      if (mine.status !== 'pending' && tx.status !== 'success') return json({ status: mine.status })
      const expired = Date.now() - Date.parse(mine.created_at) > CHECKOUT_WINDOW_MS
      return json({ status: await settle(tx, expired) })
    }

    // start
    const { data: payment, error } = await db.rpc('start_commission_payment', {
      p_amount: typeof input.amount === 'number' ? input.amount : null,
    })
    if (error) return json({ error: error.message }, 400)
    const p = payment as { reference: string; amount: number }

    const tx = await paystack('/transaction/initialize', {
      method: 'POST',
      body: JSON.stringify({
        email: user.email ?? `${user.id}@runner.runitgh.com`,
        amount: Math.round(Number(p.amount) * 100), // pesewas
        currency: 'GHS',
        reference: p.reference,
        channels: ['mobile_money'],
        metadata: { runner_id: user.id, purpose: 'commission' },
      }),
    })
    return json({ reference: p.reference, amount: Number(p.amount), authorization_url: tx.authorization_url })
  } catch (e) {
    return json({ error: e instanceof Error ? e.message : String(e) }, 502)
  }
})
