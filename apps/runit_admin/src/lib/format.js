export const ghs = (v) =>
  'GH₵' + Number(v ?? 0).toLocaleString('en-GH', { minimumFractionDigits: 2, maximumFractionDigits: 2 })

export const compact = (n) => {
  const v = Number(n ?? 0)
  if (v >= 1e6) return (v / 1e6).toFixed(v >= 1e7 ? 0 : 1).replace(/\.0$/, '') + 'M'
  if (v >= 1e4) return (v / 1e3).toFixed(v >= 1e5 ? 0 : 1).replace(/\.0$/, '') + 'K'
  return v.toLocaleString('en-GH')
}

export function ago(iso) {
  if (!iso) return '—'
  const s = Math.round((Date.now() - new Date(iso).getTime()) / 1000)
  if (s < 45) return 'just now'
  if (s < 3600) return `${Math.round(s / 60)} min ago`
  if (s < 86400) return `${Math.round(s / 3600)} h ago`
  const d = Math.round(s / 86400)
  return d === 1 ? 'yesterday' : `${d} days ago`
}

export const dateTime = (iso) =>
  iso ? new Date(iso).toLocaleString('en-GH', { day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' }) : '—'

export const initials = (name) =>
  (name || '?').split(/\s+/).filter(Boolean).slice(0, 2).map((w) => w[0].toUpperCase()).join('')

export const STATUS = {
  pending: { label: 'Finding runner', color: '#6c63ff' },
  accepted: { label: 'Accepted', color: '#00c9a7' },
  on_the_way: { label: 'On the way', color: '#f0a92e' },
  arrived: { label: 'Arrived', color: '#2f7bff' },
  delivered: { label: 'Delivered', color: '#2e9e6b' },
  cancelled: { label: 'Cancelled', color: '#ef5f4e' },
  expired: { label: 'Expired', color: '#8a9692' },
}
export const ACTIVE = ['pending', 'accepted', 'on_the_way', 'arrived']

export const CATEGORY = {
  food: 'Food',
  groceries: 'Groceries',
  gas: 'Gas refill',
  parcel: 'Pickup & drop',
  shop: 'Shop order',
  prints: 'Prints (old)',
  pharmacy: 'Pharmacy (old)',
  other: 'Other (old)',
}

export const RUNNER_STATUS = {
  pending: { label: 'Applied', color: '#f0a92e' },
  active: { label: 'Active', color: '#00c9a7' },
  suspended: { label: 'Suspended', color: '#ef5f4e' },
  rejected: { label: 'Rejected', color: '#8a9692' },
}
