import { useMemo, useState } from 'react'
import { motion } from 'framer-motion'
import { Ban, Package, Phone, Search } from 'lucide-react'
import { useAdmin } from '../context/AdminContext'
import { rpc, supabase, must } from '../lib/supabase'
import { useDebounced, useLoad, useRealtime } from '../lib/hooks'
import { ACTIVE, CATEGORY, STATUS, ago, dateTime, ghs } from '../lib/format'
import { Button, Drawer, Empty, Page, ReasonModal, Seg, Skeleton, StatusBadge, useToast } from '../components/ui'

const COLS = 'id, number, status, category, description, details, customer_id, runner_id, pickup_name, dropoff_label, dropoff_note, distance_m, item_budget, item_cost, suggested_fee, fee, commission, cancel_reason, created_at, accepted_at, delivered_at, closed_at, customer:profiles!orders_customer_id_fkey(full_name, phone)'

export default function Orders() {
  const { campus } = useAdmin()
  const [tab, setTab] = useState('live')
  const [q, setQ] = useState('')
  const search = useDebounced(q)
  const [openId, setOpenId] = useState(null)

  const list = useLoad(async () => {
    let query = supabase.from('orders').select(COLS).eq('campus_id', campus.id).order('created_at', { ascending: false }).limit(200)
    if (tab === 'live') query = query.in('status', ACTIVE)
    if (tab === 'delivered') query = query.eq('status', 'delivered')
    if (tab === 'closed') query = query.in('status', ['cancelled', 'expired'])
    const s = search.trim()
    if (/^#?\d+$/.test(s)) query = query.eq('number', Number(s.replace('#', '')))
    else if (s) query = query.or(`description.ilike.%${s.replace(/[%,()]/g, '')}%,dropoff_label.ilike.%${s.replace(/[%,()]/g, '')}%`)
    return must(await query)
  }, [campus.id, tab, search])
  const roster = useLoad(() => rpc('admin_runner_roster', { p_campus_id: campus.id }), [campus.id])
  const runners = useMemo(() => new Map((roster.data ?? []).map((r) => [r.id, r])), [roster.data])

  useRealtime(`orders-${campus.id}`, [{ table: 'orders', filter: `campus_id=eq.${campus.id}` }], () => list.reload())

  const open = (list.data ?? []).find((o) => o.id === openId)

  return (
    <Page title="Orders" subtitle="Updates live. Click an order for its full story."
      actions={
        <div className="search" style={{ width: 260 }}>
          <Search size={16} /><input className="input" placeholder="#1042, jollof, Valco…" value={q} onChange={(e) => setQ(e.target.value)} />
        </div>
      }>
      <div style={{ marginBottom: 14 }}>
        <Seg id="ordtab" value={tab} onChange={setTab} options={[
          { value: 'live', label: 'In progress' }, { value: 'all', label: 'All' },
          { value: 'delivered', label: 'Delivered' }, { value: 'closed', label: 'Cancelled / expired' },
        ]} />
      </div>
      <div className="card table-wrap">
        {list.loading && !list.data ? <div className="card-pad stack">{[1, 2, 3, 4].map((i) => <Skeleton key={i} h={40} />)}</div> : (
          (list.data ?? []).length === 0 ? <Empty icon={Package} title="No orders here" /> : (
            <table className="table">
              <thead><tr><th>#</th><th>Order</th><th>Customer</th><th>Runner</th><th>Fee</th><th>Status</th><th>When</th></tr></thead>
              <tbody>
                {list.data.map((o, i) => (
                  <motion.tr key={o.id} initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={{ delay: Math.min(i, 12) * 0.02 }} onClick={() => setOpenId(o.id)}>
                    <td className="num" style={{ fontWeight: 800 }}>{o.number}</td>
                    <td style={{ maxWidth: 320 }}>
                      <div className="ellipsis" style={{ fontWeight: 700 }}>{o.description}</div>
                      <div className="small muted ellipsis">{CATEGORY[o.category]} · to {o.dropoff_label}</div>
                    </td>
                    <td className="ellipsis">{o.customer?.full_name || '—'}</td>
                    <td className="ellipsis">{runners.get(o.runner_id)?.full_name || <span className="muted">—</span>}</td>
                    <td className="num">{ghs(o.fee ?? o.suggested_fee)}</td>
                    <td><StatusBadge status={o.status} /></td>
                    <td className="small muted">{ago(o.created_at)}</td>
                  </motion.tr>
                ))}
              </tbody>
            </table>
          )
        )}
      </div>
      <OrderDrawer order={open} runner={runners.get(open?.runner_id)} onClose={() => setOpenId(null)} onChanged={list.reload} />
    </Page>
  )
}

function OrderDrawer({ order, runner, onClose, onChanged }) {
  const toast = useToast()
  const [cancelling, setCancelling] = useState(false)
  const events = useLoad(async () => order
    ? must(await supabase.from('order_events').select('id, kind, note, created_at').eq('order_id', order.id).order('created_at'))
    : [], [order?.id])

  // Kept apart from the order so runners browsing open orders can't read them.
  const phones = useLoad(async () => order?.category === 'parcel'
    ? { id: order.id, ...(await rpc('order_parcel_phones', { p_order_id: order.id }))?.[0] }
    : null, [order?.id])
  // While the next order loads, the hook still holds the last one's answer.
  const contact = phones.data?.id === order?.id ? phones.data : null
  const rating = useLoad(async () => order?.status === 'delivered'
    ? must(await supabase.from('order_ratings').select('order_id, stars, comment').eq('order_id', order.id).maybeSingle())
    : null, [order?.id, order?.status])
  const given = rating.data?.order_id === order?.id ? rating.data : null

  const raw = order?.details && typeof order.details === 'object' ? order.details : {}
  // Shop orders: one row per cart line, then the shop's phone.
  const details = order?.category === 'shop'
    ? [
        ...(Array.isArray(raw.items) ? raw.items : []).map((l, i) => [`${l.qty}× ${l.name}`,
          `${ghs((Number(l.price) || 0) * (Number(l.qty) || 0))}${l.note ? ` · “${l.note}”` : ''}`, i]),
        ...(raw.shop_phone ? [['shop phone', raw.shop_phone]] : []),
      ]
    : Object.entries(raw).filter(([, v]) => v == null || typeof v !== 'object')
  const open = order && ACTIVE.includes(order.status)

  return (
    <Drawer open={!!order} onClose={onClose} title={order ? `Order #${order.number}` : ''}
      subtitle={order ? `${CATEGORY[order.category]} · ${dateTime(order.created_at)}` : ''}
      actions={open && <Button size="sm" variant="danger" icon={<Ban size={15} />} onClick={() => setCancelling(true)}>Cancel</Button>}>
      {order && (
        <div className="stack" style={{ gap: 18 }}>
          <div className="row"><StatusBadge status={order.status} />{order.cancel_reason && <span className="small muted">{order.cancel_reason}</span>}</div>
          <div className="card card-pad">
            <h3 style={{ marginBottom: 8 }}>{order.description}</h3>
            {details.length > 0 && (
              <dl className="kv" style={{ marginTop: 12 }}>
                {details.map(([k, v]) => <FragmentKV key={k} k={k.replace(/_/g, ' ')} v={typeof v === 'boolean' ? (v ? 'Yes' : 'No') : String(v)} />)}
              </dl>
            )}
          </div>
          <dl className="kv">
            <FragmentKV k="From (A)" v={order.pickup_name || '—'} />
            <FragmentKV k="To (B)" v={[order.dropoff_label, order.dropoff_note].filter(Boolean).join(' · ')} />
            <FragmentKV k="Distance" v={order.distance_m ? `${(order.distance_m / 1000).toFixed(2)} km` : '—'} />
            <FragmentKV k="Item budget" v={ghs(order.item_budget)} />
            <FragmentKV k="Items paid" v={order.item_cost != null ? ghs(order.item_cost) : '—'} />
            <FragmentKV k="Fee" v={`${ghs(order.fee ?? order.suggested_fee)}${order.fee && order.fee !== order.suggested_fee ? ` (suggested ${ghs(order.suggested_fee)})` : ''}`} />
            {contact?.sender_phone && <FragmentKV k="Sender phone" v={contact.sender_phone} />}
            {contact?.recipient_phone && <FragmentKV k="Recipient phone" v={contact.recipient_phone} />}
            {given && <FragmentKV k="Rating" v={`${given.stars} of 5${given.comment ? ` · “${given.comment}”` : ''}`} />}
            <FragmentKV k="Commission" v={order.commission != null ? ghs(order.commission) : '—'} />
          </dl>
          <div className="grid halves" style={{ gap: 12 }}>
            <Person title="Customer" name={order.customer?.full_name} phone={order.customer?.phone} />
            <Person title="Runner" name={runner?.full_name} phone={runner?.phone} />
          </div>
          <div>
            <h3 style={{ marginBottom: 10 }}>Timeline</h3>
            <div className="stack" style={{ gap: 0 }}>
              {(events.data ?? []).map((e, i, arr) => (
                <motion.div key={e.id} className="row" style={{ alignItems: 'flex-start' }} initial={{ opacity: 0, x: 8 }} animate={{ opacity: 1, x: 0 }} transition={{ delay: i * 0.05 }}>
                  <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'center', alignSelf: 'stretch' }}>
                    <span className="dot" style={{ width: 12, height: 12, marginTop: 4, background: STATUS[e.kind]?.color ?? 'var(--cyprus)' }} />
                    {i < arr.length - 1 && <span style={{ flex: 1, width: 2, background: 'var(--line)', margin: '2px 0' }} />}
                  </div>
                  <div style={{ paddingBottom: 14 }}>
                    <div style={{ fontWeight: 700, textTransform: 'capitalize' }}>{e.kind.replace(/_/g, ' ')}</div>
                    <div className="small muted">{dateTime(e.created_at)}{e.note ? ` · ${e.note}` : ''}</div>
                  </div>
                </motion.div>
              ))}
            </div>
          </div>
        </div>
      )}
      <ReasonModal open={cancelling} onClose={() => setCancelling(false)} danger confirmLabel="Cancel order"
        title={`Cancel order #${order?.number}?`} body="The customer and runner are notified with your reason."
        placeholder="e.g. Shop is closed today"
        onConfirm={async (reason) => {
          await rpc('admin_cancel_order', { p_order_id: order.id, p_reason: reason })
          toast('Order cancelled')
          onChanged()
        }} />
    </Drawer>
  )
}

function FragmentKV({ k, v }) {
  return <><dt style={{ textTransform: 'capitalize' }}>{k}</dt><dd>{v}</dd></>
}

function Person({ title, name, phone }) {
  return (
    <div className="card card-pad">
      <div className="small muted" style={{ fontWeight: 700 }}>{title}</div>
      <div style={{ fontWeight: 800 }}>{name || '—'}</div>
      {phone && <a className="small row" style={{ gap: 4, marginTop: 4 }} href={`tel:${phone}`}><Phone size={13} />{phone}</a>}
    </div>
  )
}
