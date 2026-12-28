import { useState } from 'react'
import { Search, Users } from 'lucide-react'
import { useAdmin } from '../context/AdminContext'
import { rpc } from '../lib/supabase'
import { useDebounced, useLoad } from '../lib/hooks'
import { ago } from '../lib/format'
import { Avatar, Empty, Page, Skeleton } from '../components/ui'

export default function Customers() {
  const { campus } = useAdmin()
  const [q, setQ] = useState('')
  const search = useDebounced(q)
  const list = useLoad(() => rpc('admin_customers', { p_campus_id: campus.id, p_search: search || null, p_limit: 300 }), [campus.id, search])
  return (
    <Page title="Customers" subtitle={`Everyone whose home campus is ${campus.code}.`}
      actions={<div className="search" style={{ width: 260 }}><Search size={16} /><input className="input" placeholder="Name, phone or email" value={q} onChange={(e) => setQ(e.target.value)} /></div>}>
      <div className="card table-wrap">
        {list.loading && !list.data ? <div className="card-pad stack">{[1, 2, 3].map((i) => <Skeleton key={i} h={40} />)}</div>
          : (list.data ?? []).length === 0 ? <Empty icon={Users} title="No customers found" /> : (
            <table className="table">
              <thead><tr><th>Name</th><th>Phone</th><th>Email</th><th>Orders</th><th>Delivered</th><th>Last order</th><th>Joined</th></tr></thead>
              <tbody>
                {list.data.map((c) => (
                  <tr key={c.id} style={{ cursor: 'default' }}>
                    <td><div className="row"><Avatar name={c.full_name} size={32} /><b>{c.full_name || '—'}</b></div></td>
                    <td>{c.phone ? <a href={`tel:${c.phone}`}>{c.phone}</a> : '—'}</td>
                    <td className="muted">{c.email}</td>
                    <td className="num">{c.orders_count}</td>
                    <td className="num">{c.delivered_count}</td>
                    <td className="small muted">{ago(c.last_order_at)}</td>
                    <td className="small muted">{ago(c.created_at)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
      </div>
    </Page>
  )
}
