import { useState } from 'react'
import { motion } from 'framer-motion'
import { Bike, Check, Phone, Search, Star, ShieldOff, ShieldCheck, Wallet, X } from 'lucide-react'
import { useAdmin } from '../context/AdminContext'
import { rpc, supabase, must } from '../lib/supabase'
import { useLoad, useRealtime } from '../lib/hooks'
import { ago, dateTime, ghs } from '../lib/format'
import { Avatar, Badge, Button, Drawer, Empty, Field, Page, ReasonModal, RunnerBadge, Seg, Skeleton, useToast } from '../components/ui'

export default function Runners() {
  const { campus } = useAdmin()
  const [tab, setTab] = useState('pending')
  const [q, setQ] = useState('')
  const [openId, setOpenId] = useState(null)
  const roster = useLoad(() => rpc('admin_runner_roster', { p_campus_id: campus.id }), [campus.id])
  useRealtime(`runners-${campus.id}`, [{ table: 'runner_profiles', filter: `campus_id=eq.${campus.id}` }], () => roster.reload())

  const all = roster.data ?? []
  const count = (s) => all.filter((r) => r.status === s).length
  const shown = all.filter((r) => r.status === tab)
    .filter((r) => !q || [r.full_name, r.email, r.phone, r.momo_number].some((x) => (x || '').toLowerCase().includes(q.toLowerCase())))
  const open = all.find((r) => r.id === openId)

  return (
    <Page title="Runners" subtitle="Approve applications, watch balances, suspend when needed."
      actions={<div className="search" style={{ width: 240 }}><Search size={16} /><input className="input" placeholder="Name, phone, email" value={q} onChange={(e) => setQ(e.target.value)} /></div>}>
      <div style={{ marginBottom: 14 }}>
        <Seg id="rtab" value={tab} onChange={setTab} options={[
          { value: 'pending', label: 'Applications', count: count('pending') },
          { value: 'active', label: 'Active', count: count('active') },
          { value: 'suspended', label: 'Suspended', count: count('suspended') },
          { value: 'rejected', label: 'Rejected', count: count('rejected') },
        ]} />
      </div>
      {roster.loading && !roster.data ? <Skeleton h={200} style={{ borderRadius: 24 }} /> : shown.length === 0 ? (
        <div className="card"><Empty icon={Bike} title="Nobody here" /></div>
      ) : (
        <div className="grid" style={{ gridTemplateColumns: 'repeat(auto-fill, minmax(280px, 1fr))' }}>
          {shown.map((r, i) => (
            <motion.div key={r.id} className="card card-pad" style={{ cursor: 'pointer' }} onClick={() => setOpenId(r.id)}
              initial={{ opacity: 0, y: 12 }} animate={{ opacity: 1, y: 0 }} transition={{ delay: Math.min(i, 12) * 0.03 }}
              whileHover={{ y: -3 }}>
              <div className="row">
                <div style={{ position: 'relative' }}>
                  <Avatar name={r.full_name} size={46} />
                  {r.is_online && <span className="live" style={{ position: 'absolute', right: 2, bottom: 2 }} />}
                </div>
                <div className="grow">
                  <div className="ellipsis" style={{ fontWeight: 800 }}>{r.full_name || '—'}</div>
                  <div className="small muted ellipsis">{r.email}</div>
                </div>
                <RunnerBadge status={r.status} />
              </div>
              <div className="row small" style={{ marginTop: 14, justifyContent: 'space-between' }}>
                <span className="muted">{r.delivery_method}</span>
                <span><b className="num">{r.deliveries_count}</b> <span className="muted">deliveries</span></span>
                {r.ratings_count > 0 && <Rating value={r.rating} count={r.ratings_count} />}
                <span style={{ color: Number(r.balance) > 0 ? 'var(--coral)' : 'var(--muted)', fontWeight: 700 }}>{ghs(r.balance)} owed</span>
              </div>
            </motion.div>
          ))}
        </div>
      )}
      <RunnerDrawer runner={open} onClose={() => setOpenId(null)} onChanged={roster.reload} limit={campus.debt_limit} />
    </Page>
  )
}

function Rating({ value, count }) {
  return (
    <span className="row" style={{ gap: 4 }} title={`${count} rating${count === 1 ? '' : 's'}`}>
      <Star size={14} fill="#f0a92e" color="#f0a92e" /><b className="num">{Number(value).toFixed(1)}</b><span className="muted">({count})</span>
    </span>
  )
}

function RunnerDrawer({ runner, onClose, onChanged, limit }) {
  const toast = useToast()
  const [asking, setAsking] = useState(null) // 'rejected' | 'suspended'
  const [amount, setAmount] = useState('')
  const [note, setNote] = useState('')
  const ledger = useLoad(async () => runner
    ? must(await supabase.from('runner_ledger').select('id, kind, amount, note, created_at').eq('runner_id', runner.id).order('created_at', { ascending: false }).limit(50))
    : [], [runner?.id])

  const ratings = useLoad(async () => runner
    ? must(await supabase.from('order_ratings').select('order_id, runner_id, stars, comment, created_at').eq('runner_id', runner.id).order('created_at', { ascending: false }).limit(30))
    : [], [runner?.id])

  const said = (ratings.data ?? []).filter((x) => x.runner_id === runner?.id)

  const review = async (status, reason) => {
    await rpc('review_runner', { p_runner_id: runner.id, p_status: status, p_reason: reason ?? null })
    toast(status === 'active' ? 'Runner is active' : status === 'suspended' ? 'Runner suspended' : 'Application rejected')
    onChanged()
  }

  const adjust = async () => {
    const value = Number(amount)
    await rpc('admin_adjust_ledger', { p_runner_id: runner.id, p_amount: value, p_note: note })
    toast(value < 0 ? `Recorded ${ghs(-value)} paid` : `Added ${ghs(value)}`)
    setAmount(''); setNote('')
    ledger.reload(); onChanged()
  }

  return (
    <Drawer open={!!runner} onClose={onClose} title={runner?.full_name || 'Runner'} subtitle={runner?.email}>
      {runner && (
        <div className="stack" style={{ gap: 18 }}>
          <div className="row wrap">
            <RunnerBadge status={runner.status} />
            {runner.is_online ? <Badge color="#00a88c"><span className="live" /> Online</Badge> : <Badge color="#8a9692">Offline</Badge>}
            {runner.last_seen && <span className="small muted">last seen {ago(runner.last_seen)}</span>}
          </div>
          <div className="row wrap">
            {runner.status === 'pending' && <>
              <Button variant="mint" icon={<Check size={16} />} onClick={() => review('active')}>Approve</Button>
              <Button variant="secondary" icon={<X size={16} />} onClick={() => setAsking('rejected')}>Reject</Button>
            </>}
            {runner.status === 'active' && <Button variant="danger" icon={<ShieldOff size={16} />} onClick={() => setAsking('suspended')}>Suspend</Button>}
            {(runner.status === 'suspended' || runner.status === 'rejected') && <Button icon={<ShieldCheck size={16} />} onClick={() => review('active')}>Make active</Button>}
            {runner.phone && <a className="btn secondary" href={`tel:${runner.phone}`}><Phone size={16} />Call</a>}
          </div>
          {runner.rejection_reason && <div className="small muted">Reason: {runner.rejection_reason}</div>}

          <dl className="kv">
            <dt>Phone</dt><dd>{runner.phone || '—'}</dd>
            <dt>MoMo</dt><dd>{runner.momo_number}{runner.momo_name ? ` · ${runner.momo_name}` : ''}</dd>
            <dt>Student ID</dt><dd>{runner.student_id || '—'}</dd>
            <dt>Gets around</dt><dd style={{ textTransform: 'capitalize' }}>{runner.delivery_method}</dd>
            <dt>Deliveries</dt><dd>{runner.deliveries_count}</dd>
            <dt>Rating</dt><dd>{runner.ratings_count > 0 ? <Rating value={runner.rating} count={runner.ratings_count} /> : 'No ratings yet'}</dd>
            <dt>Applied</dt><dd>{dateTime(runner.created_at)}</dd>
          </dl>

          <div className="card card-pad" style={{ background: Number(runner.balance) > Number(limit ?? 50) ? 'rgb(239 95 78 / 8%)' : undefined }}>
            <div className="spread">
              <div className="row"><Wallet size={18} color="var(--cyprus)" /><b>Commission owed</b></div>
              <b style={{ font: '800 24px var(--display)' }}>{ghs(runner.balance)}</b>
            </div>
            <div className="small muted">Limit {ghs(limit ?? 50)}. Above it, Go online is locked.</div>
            <div className="form-grid" style={{ marginTop: 14, gridTemplateColumns: '120px 1fr' }}>
              <Field label="Amount (GH₵)"><input className="input num" inputMode="decimal" placeholder="-20" value={amount} onChange={(e) => setAmount(e.target.value)} /></Field>
              <Field label="Reason"><input className="input" placeholder="Cash paid to admin" value={note} onChange={(e) => setNote(e.target.value)} /></Field>
            </div>
            <div className="row" style={{ marginTop: 10 }}>
              <span className="small muted grow">Negative = paid / waived · positive = owes more</span>
              <Button size="sm" disabled={!Number(amount) || note.trim().length < 3} onClick={adjust}>Record</Button>
            </div>
          </div>

          {said.length > 0 && (
            <div>
              <h3 style={{ marginBottom: 8 }}>What customers said</h3>
              {said.map((x) => (
                <div key={x.order_id} style={{ padding: '8px 0', borderBottom: '1px solid var(--line-soft)' }}>
                  <div className="spread">
                    <span className="row" style={{ gap: 2 }} role="img" aria-label={`${x.stars} out of 5 stars`}>
                      {[1, 2, 3, 4, 5].map((n) => <Star key={n} size={15} color="#f0a92e" fill={n <= x.stars ? '#f0a92e' : 'none'} />)}
                    </span>
                    <span className="small muted">{dateTime(x.created_at)}</span>
                  </div>
                  {x.comment && <div style={{ marginTop: 4 }}>{x.comment}</div>}
                </div>
              ))}
            </div>
          )}

          <div>
            <h3 style={{ marginBottom: 8 }}>Ledger</h3>
            {(ledger.data ?? []).length === 0 && <div className="small muted">No entries yet.</div>}
            {(ledger.data ?? []).map((e) => (
              <div key={e.id} className="spread" style={{ padding: '8px 0', borderBottom: '1px solid var(--line-soft)' }}>
                <div>
                  <div style={{ fontWeight: 700, textTransform: 'capitalize' }}>{e.kind}</div>
                  <div className="small muted">{e.note} · {dateTime(e.created_at)}</div>
                </div>
                <b className="num" style={{ color: e.amount < 0 ? 'var(--cyprus)' : 'var(--ink)' }}>{e.amount < 0 ? '−' : '+'}{ghs(Math.abs(e.amount))}</b>
              </div>
            ))}
          </div>
        </div>
      )}
      <ReasonModal open={!!asking} onClose={() => setAsking(null)} danger={asking === 'suspended'}
        title={asking === 'suspended' ? 'Suspend this runner?' : 'Reject this application?'}
        body={asking === 'suspended' ? 'They go offline immediately and can’t take orders.' : 'They can fix their details and apply again.'}
        confirmLabel={asking === 'suspended' ? 'Suspend' : 'Reject'}
        onConfirm={(reason) => review(asking, reason)} />
    </Drawer>
  )
}
