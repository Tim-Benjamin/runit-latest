import { Link } from 'react-router-dom'
import { motion } from 'framer-motion'
import { Activity, Bike, CheckCircle2, Coins, Package, UserPlus, Users, Wallet } from 'lucide-react'
import { useAdmin } from '../context/AdminContext'
import { rpc, supabase, must } from '../lib/supabase'
import { useLoad, useRealtime } from '../lib/hooks'
import { ghs, ago, STATUS, ACTIVE, CATEGORY } from '../lib/format'
import { Avatar, Button, Empty, Page, Skeleton, Stat, StatusBadge, useToast } from '../components/ui'
import { DayBars, Donut } from '../components/charts'

export default function Overview() {
  const { campus } = useAdmin()
  const toast = useToast()
  const ov = useLoad(() => rpc('admin_overview', { p_campus_id: campus.id }), [campus.id])
  const roster = useLoad(() => rpc('admin_runner_roster', { p_campus_id: campus.id }), [campus.id])
  const active = useLoad(async () => must(await supabase.from('orders')
    .select('id, number, status, category, description, dropoff_label, suggested_fee, fee, created_at')
    .eq('campus_id', campus.id).in('status', ACTIVE).order('created_at', { ascending: false }).limit(8)), [campus.id])

  useRealtime(`overview-${campus.id}`, [{ table: 'orders', filter: `campus_id=eq.${campus.id}` }, { table: 'runner_profiles', filter: `campus_id=eq.${campus.id}` }], () => {
    ov.reload(); active.reload(); roster.reload()
  })

  const v = ov.data
  const pending = (roster.data ?? []).filter((r) => r.status === 'pending')

  const review = async (id, status) => {
    await rpc('review_runner', { p_runner_id: id, p_status: status, p_reason: status === 'rejected' ? 'Not approved at this time' : null })
    toast(status === 'active' ? 'Runner approved' : 'Application rejected')
    roster.reload(); ov.reload()
  }

  return (
    <Page title={`Good ${greeting()}`} subtitle={`${campus.name} at a glance`}
      actions={<Link to="/map" className="btn"><Activity size={16} />Open live map</Link>}>
      {!v ? (
        <div className="grid stats">{Array.from({ length: 8 }).map((_, i) => <Skeleton key={i} h={112} style={{ borderRadius: 24 }} />)}</div>
      ) : (
        <div className="grid stats">
          <Stat dark label="Commission today" value={v.commission_today} format={ghs} icon={Coins} hint={`${ghs(v.commission_month)} this month`} />
          <Stat label="Orders today" value={v.orders_today} icon={Package} delay={0.04} hint={`${v.delivered_today} delivered`} />
          <Stat label="In progress" value={v.active_orders} icon={Activity} color="#f0a92e" delay={0.08} />
          <Stat label="Runners online" value={v.online_runners} icon={Bike} color="#00c9a7" delay={0.12} hint={`${v.active_runners} active runners`} />
          <Stat label="Fees paid today" value={v.fees_today} format={ghs} icon={CheckCircle2} color="#2e9e6b" delay={0.16} />
          <Stat label="Commission owed" value={v.owed_total} format={ghs} icon={Wallet} color="#ef5f4e" delay={0.2} hint="by all runners" />
          <Stat label="Applications" value={v.pending_runners} icon={UserPlus} color="#6c63ff" delay={0.24} hint="waiting for review" />
          <Stat label="Customers" value={v.customers} icon={Users} delay={0.28} />
        </div>
      )}

      <div className="grid two" style={{ marginTop: 16 }}>
        <div className="card">
          <div className="card-head"><h3>Last 14 days</h3>
            <div className="row small muted"><span className="dot" style={{ background: 'var(--sand-2)' }} />orders<span className="dot" style={{ background: 'var(--cyprus)' }} />delivered</div>
          </div>
          <div className="card-pad">{v ? <DayBars series={v.series ?? []} /> : <Skeleton h={220} />}</div>
        </div>
        <div className="card">
          <div className="card-head"><h3>Last 30 days</h3></div>
          <div className="card-pad">
            {v && (
              <Donut
                parts={Object.entries(v.by_status ?? {}).map(([k, n]) => ({ label: STATUS[k]?.label ?? k, value: n, color: STATUS[k]?.color ?? '#999' }))}
                center={<div><div style={{ font: '800 26px var(--display)' }}>{Object.values(v.by_status ?? {}).reduce((a, b) => a + b, 0)}</div><div className="small muted">orders</div></div>}
              />
            )}
          </div>
        </div>
      </div>

      <div className="grid halves" style={{ marginTop: 16 }}>
        <div className="card">
          <div className="card-head"><h3>Live orders</h3><Link to="/orders" className="small">See all</Link></div>
          <div style={{ paddingTop: 8 }}>
            {(active.data ?? []).length === 0 && <Empty title="Nothing in progress">New orders appear here instantly.</Empty>}
            {(active.data ?? []).map((o, i) => (
              <motion.div key={o.id} className="list-item" initial={{ opacity: 0, x: -10 }} animate={{ opacity: 1, x: 0 }} transition={{ delay: i * 0.04 }}>
                <div className="avatar" style={{ background: `${STATUS[o.status]?.color}22`, color: STATUS[o.status]?.color }}>#{String(o.number).slice(-3)}</div>
                <div className="grow">
                  <div className="ellipsis" style={{ fontWeight: 700 }}>{CATEGORY[o.category]} · {o.description}</div>
                  <div className="small muted ellipsis">{o.dropoff_label} · {ago(o.created_at)}</div>
                </div>
                <StatusBadge status={o.status} />
              </motion.div>
            ))}
          </div>
        </div>
        <div className="card">
          <div className="card-head"><h3>Runner applications</h3><Link to="/runners" className="small">All runners</Link></div>
          <div style={{ paddingTop: 8 }}>
            {pending.length === 0 && <Empty icon={UserPlus} title="No one waiting">New applications show here.</Empty>}
            {pending.slice(0, 6).map((r) => (
              <div key={r.id} className="list-item">
                <Avatar name={r.full_name} />
                <div className="grow">
                  <div style={{ fontWeight: 700 }}>{r.full_name || r.email}</div>
                  <div className="small muted">{r.delivery_method} · {r.phone || r.momo_number} · {ago(r.created_at)}</div>
                </div>
                <Button size="sm" variant="secondary" onClick={() => review(r.id, 'rejected')}>Reject</Button>
                <Button size="sm" variant="mint" onClick={() => review(r.id, 'active')}>Approve</Button>
              </div>
            ))}
          </div>
        </div>
      </div>
    </Page>
  )
}

function greeting() {
  const h = new Date().getHours()
  return h < 12 ? 'morning' : h < 17 ? 'afternoon' : 'evening'
}
