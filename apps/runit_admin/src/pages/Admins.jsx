import { useState } from 'react'
import { ShieldCheck, Trash2, UserPlus } from 'lucide-react'
import { useAdmin } from '../context/AdminContext'
import { rpc } from '../lib/supabase'
import { useLoad } from '../lib/hooks'
import { ago } from '../lib/format'
import { Avatar, Badge, Button, Empty, Field, Page, useToast } from '../components/ui'

export default function Admins() {
  const { isSuper, campuses, campus, session } = useAdmin()
  const toast = useToast()
  const [email, setEmail] = useState('')
  const [scope, setScope] = useState(campus.id)
  const list = useLoad(() => rpc('admin_list_admins'), [])

  const add = async () => {
    await rpc('admin_grant_role', { p_email: email.trim(), p_campus_id: scope === 'super' ? null : scope })
    toast('Admin added'); setEmail(''); list.reload()
  }
  const remove = async (a) => {
    await rpc('admin_revoke_role', { p_user_id: a.user_id, p_campus_id: a.campus_id })
    toast('Admin removed'); list.reload()
  }

  return (
    <Page title="Admins" subtitle="Who can use this dashboard.">
      {isSuper && (
        <div className="card card-pad" style={{ marginBottom: 16 }}>
          <h3 style={{ marginBottom: 12 }}>Add an admin</h3>
          <div className="form-grid" style={{ alignItems: 'end' }}>
            <Field label="Their RunIt email" hint="They must have signed up in one of the apps first"><input className="input" type="email" value={email} onChange={(e) => setEmail(e.target.value)} /></Field>
            <Field label="Can manage">
              <select className="select" value={scope} onChange={(e) => setScope(e.target.value)}>
                {campuses.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
                <option value="super">Every campus (super admin)</option>
              </select>
            </Field>
            <Button icon={<UserPlus size={16} />} disabled={!email.includes('@')} onClick={add}>Add admin</Button>
          </div>
        </div>
      )}
      <div className="card">
        {(list.data ?? []).length === 0 && <Empty icon={ShieldCheck} title="No admins listed" />}
        {(list.data ?? []).map((a) => (
          <div key={`${a.user_id}-${a.campus_id}`} className="list-item">
            <Avatar name={a.full_name} />
            <div className="grow">
              <div style={{ fontWeight: 700 }}>{a.full_name || a.email} {a.user_id === session.user.id && <span className="muted small">(you)</span>}</div>
              <div className="small muted">{a.email} · added {ago(a.created_at)}</div>
            </div>
            {a.campus_id ? <Badge>{a.campus_name}</Badge> : <Badge color="#6c63ff">Super admin</Badge>}
            {isSuper && !(a.user_id === session.user.id && !a.campus_id) && <Button size="sm" variant="ghost" icon={<Trash2 size={15} />} onClick={() => remove(a)} title="Remove" />}
          </div>
        ))}
      </div>
    </Page>
  )
}
