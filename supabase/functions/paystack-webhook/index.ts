// RunIt · paystack-webhook
// Paystack calls this when a payment finishes. We check Paystack's signature,
// then record the payment (once) and the runner's balance drops.
//
// Paystack dashboard → Settings → API Keys & Webhooks → Webhook URL:
//   https://<project-ref>.supabase.co/functions/v1/paystack-webhook
// Deploy: npx supabase functions deploy paystack-webhook --no-verify-jwt
import { json, safeEqual } from '../_shared/clients.ts'
import { settle } from '../_shared/settle.ts'

async function hmacSha512(secret: string, body: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    'raw', new TextEncoder().encode(secret), { name: 'HMAC', hash: 'SHA-512' }, false, ['sign'],
  )
  const sig = new Uint8Array(await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(body)))
  return Array.from(sig, (b) => b.toString(16).padStart(2, '0')).join('')
}

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json({ error: 'POST only' }, 405)
  const secret = Deno.env.get('PAYSTACK_SECRET_KEY') ?? ''
  const raw = await req.text()
  const expected = await hmacSha512(secret, raw)
  if (!secret || !safeEqual(req.headers.get('x-paystack-signature') ?? '', expected)) {
    return json({ error: 'Bad signature' }, 401)
  }

  const event = JSON.parse(raw) as { event: string; data: Record<string, unknown> }
  // Only our commission payments.
  const ref = String(event.data?.reference ?? '')
  if (!ref.startsWith('RUNIT-')) return json({ ignored: true })

  try {
    if (event.event === 'charge.success') {
      const status = await settle({
        reference: ref,
        status: 'success',
        amount: Number(event.data.amount),
        channel: event.data.channel as string | undefined,
        paid_at: event.data.paid_at as string | undefined,
      })
      return json({ status })
    }
    return json({ ignored: event.event })
  } catch (e) {
    console.error('webhook', e)
    // 500 → Paystack retries later.
    return json({ error: e instanceof Error ? e.message : String(e) }, 500)
  }
})
