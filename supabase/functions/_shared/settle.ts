// Records a verified Paystack transaction (shared by paystack + paystack-webhook).
import { adminClient } from './clients.ts'

/**
 * Applies a verified Paystack transaction to our records.
 *
 * Paystack reports a checkout as "abandoned" until the customer finishes it, so
 * that only counts as failed once [expired] is true.
 */
export async function settle(tx: {
  reference: string
  status: string
  amount: number
  channel?: string
  paid_at?: string
  gateway_response?: string
}, expired = false) {
  const db = adminClient()
  if (tx.status === 'success') {
    const { data, error } = await db.rpc('confirm_commission_payment', {
      p_reference: tx.reference,
      p_amount_pesewas: tx.amount,
      p_channel: tx.channel ?? null,
      p_paid_at: tx.paid_at ?? null,
    })
    if (error) throw new Error(error.message)
    return (data as { status: string }).status
  }
  if (tx.status === 'abandoned' && !expired) return 'pending'
  if (tx.status === 'failed' || tx.status === 'abandoned' || tx.status === 'reversed') {
    await db.rpc('fail_commission_payment', { p_reference: tx.reference, p_reason: tx.gateway_response ?? tx.status })
    return 'failed'
  }
  return 'pending'
}
