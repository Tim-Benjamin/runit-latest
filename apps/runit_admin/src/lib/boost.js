// Highest boost the database accepts (see the stories, shops and shop_items tables).
export const MAX_BOOST = 10_000_000

/** A whole number from 0 to MAX_BOOST (empty = 0), or a readable error. */
export function readBoost(value, label) {
  const n = String(value ?? '').trim() === '' ? 0 : Number(value)
  if (!Number.isInteger(n) || n < 0 || n > MAX_BOOST) {
    throw new Error(`${label} must be a whole number from 0 to ${MAX_BOOST.toLocaleString('en-GH')}`)
  }
  return n
}
