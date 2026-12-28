import { useMemo, useState } from 'react'
import { Wallet } from 'lucide-react'
import { useAdmin } from '../context/AdminContext'
import { rpc, supabase, must } from '../lib/supabase'
import { useLoad, useRealtime } from '../lib/hooks'
import { dateTime, ghs } from '../lib/format'
import { Avatar, Badge, Empty, Page, Seg, Stat } from '../components/ui'

const PAY = { success: '#2e9e6b', pending: '#f0a92e', failed: '#ef5f4e', abandoned: '#8a9692' }

export default function Payments() {
  const { campus } = useAdmin()
  const [tab, setTab] = useState('owed')
  const roster = useLoad(() => rpc('admin_runner_roster', { p_campus_id: campus.id }), [campus.id])
  const pays = useLoad(async () => must(await supabase.from('commission_payments')
    .select('id, runner_id, amount, reference, status, channel, paid_at, created_at').order('created_at', { ascending: false }).limit(200)), [campus.id])
  useRealtime(`pays-${campus.id}`, [{ table: 'commission_payments' }, { table: 'runner_ledger' }], () => { pays.reload(); roster.reload() })

  const runners = useMemo(() => new Map((roster.data ?? []).map((r) => [r.id, r])), [roster.data])
  const mine = (pays.data ?? []).filter((p) => runners.has(p.runner_id))
  const owed = (roster.data ?? []).filter((r) => Number(r.balance) > 0).sort((a, b) => b.balance - a.balance)
  const total = owed.reduce((s, r) => s + Number(r.balance), 0)
  const month = new Date(); month.setDate(1); month.setHours(0, 0, 0, 0)
  const paidMonth = mine.filter((p) => p.status === 'success' && new Date(p.paid_at) >= month).reduce((s, p) => s + Number(p.amount), 0)
  const limit = Number(campus.debt_limit ?? 50)

  return (
    <Page title="Commission" subtitle="What runners owe, and MoMo payments as they land.">
      <div className="grid stats" style={{ marginBottom: 16 }}>
        <Stat dark label="Owed by runners" value={total} format={ghs} icon={Wallet} />
        <Stat label="Paid this month (MoMo)" value={paidMonth} format={ghs} color="#2e9e6b" delay={0.05} />
        <Stat label="Runners locked" value={owed.filter((r) => Number(r.balance) > limit).length} color="#ef5f4e" delay={0.1} hint={`over the ${ghs(limit)} limit`} />
      </div>
      <div style={{ marginBottom: 14 }}>
        <Seg id="paytab" value={tab} onChange={setTab} options={[{ value: 'owed', label: 'Who owes' }, { value: 'payments', label: 'Payments' }]} />
      </div>
      <div className="card table-wrap">
        {tab === 'owed' ? (owed.length === 0 ? <Empty title="Nobody owes anything" /> : (
          <table className="table">
            <thead><tr><th>Runner</th><th>Owed</th><th>Of limit</th><th>Status</th></tr></thead>
            <tbody>{owed.map((r) => {
              const used = Math.min(1, Number(r.balance) / (limit || 1))
              return (
                <tr key={r.id} style={{ cursor: 'default' }}>
                  <td><div className="row"><Avatar name={r.full_name} size={32} /><div><b>{r.full_name}</b><div className="small muted">{r.momo_number}</div></div></div></td>
                  <td className="num" style={{ fontWeight: 800 }}>{ghs(r.balance)}</td>
                  <td style={{ width: 200 }}><div className="progress"><div style={{ width: `${used * 100}%`, background: used >= 1 ? 'var(--coral)' : used > 0.7 ? 'var(--amber)' : 'var(--mint)' }} /></div></td>
                  <td>{Number(r.balance) > limit ? <Badge color="#ef5f4e">Locked</Badge> : <Badge color="#2e9e6b">OK</Badge>}</td>
                </tr>
              )
            })}</tbody>
          </table>
        )) : (mine.length === 0 ? <Empty title="No payments yet" /> : (
          <table className="table">
            <thead><tr><th>Runner</th><th>Amount</th><th>Reference</th><th>Status</th><th>When</th></tr></thead>
            <tbody>{mine.map((p) => (
              <tr key={p.id} style={{ cursor: 'default' }}>
                <td><b>{runners.get(p.runner_id)?.full_name}</b></td>
                <td className="num" style={{ fontWeight: 800 }}>{ghs(p.amount)}</td>
                <td className="small muted">{p.reference}</td>
                <td><Badge color={PAY[p.status]}>{p.status}</Badge></td>
                <td className="small muted">{dateTime(p.paid_at ?? p.created_at)}</td>
              </tr>
            ))}</tbody>
          </table>
        ))}
      </div>
    </Page>
  )
}
