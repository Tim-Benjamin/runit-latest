import { useState } from 'react'
import { MapContainer, Marker, useMapEvents } from 'react-leaflet'
import L from 'leaflet'
import { MapPin, Plus, Save, Search, Trash2 } from 'lucide-react'
import { useAdmin } from '../context/AdminContext'
import { supabase, must } from '../lib/supabase'
import { useLoad } from '../lib/hooks'
import { Button, Drawer, Empty, Field, Page, Switch, useToast } from '../components/ui'
import { FlyTo, Tiles } from '../components/maps'

const KINDS = { hall: 'Hall', hostel: 'Hostel', faculty: 'Faculty', food: 'Food', shop: 'Shop', print: 'Printing', pharmacy: 'Pharmacy', gas: 'Gas station', landmark: 'Landmark', gate: 'Gate', other: 'Other' }
const EMOJI = { hall: '🏛', hostel: '🏠', faculty: '🎓', food: '🍲', shop: '🛍', print: '🖨', pharmacy: '💊', gas: '🔥', landmark: '📍', gate: '🚪', other: '•' }

const pin = (kind, active, selected) => L.divIcon({
  className: '', iconSize: [30, 30], iconAnchor: [15, 15],
  html: `<div class="place-pin ${active ? '' : 'off'}" style="${selected ? 'transform:scale(1.25);background:#f0a92e' : ''}">${EMOJI[kind] ?? '•'}</div>`,
})

function Clicks({ onPick }) {
  useMapEvents({ click: (e) => onPick([e.latlng.lat, e.latlng.lng]) })
  return null
}

export default function Places() {
  const { campus } = useAdmin()
  const toast = useToast()
  const [q, setQ] = useState('')
  const [edit, setEdit] = useState(null)
  const [fly, setFly] = useState(null)
  const list = useLoad(async () => must(await supabase.from('campus_places').select('*').eq('campus_id', campus.id).order('name')), [campus.id])
  const shown = (list.data ?? []).filter((p) => !q || p.name.toLowerCase().includes(q.toLowerCase()) || p.aliases?.some((a) => a.toLowerCase().includes(q.toLowerCase())))

  const save = async () => {
    const row = {
      campus_id: campus.id, name: edit.name.trim(), kind: edit.kind, lat: edit.lat, lng: edit.lng, is_active: edit.is_active,
      aliases: edit.aliasText.split(',').map((a) => a.trim()).filter(Boolean),
    }
    if (row.name.length < 2) throw new Error('Name the place')
    if (edit.id) must(await supabase.from('campus_places').update(row).eq('id', edit.id))
    else must(await supabase.from('campus_places').insert(row))
    toast(edit.id ? 'Place updated' : 'Place added — customers can search it now')
    setEdit(null); list.reload()
  }
  const remove = async () => { must(await supabase.from('campus_places').delete().eq('id', edit.id)); toast('Place removed'); setEdit(null); list.reload() }

  const startNew = (latlng) => setEdit({ name: '', kind: 'hall', lat: latlng[0], lng: latlng[1], is_active: true, aliasText: '' })
  const open = (p) => { setEdit({ ...p, aliasText: (p.aliases ?? []).join(', ') }); setFly([p.lat, p.lng, 18]) }

  return (
    <Page title="Campus places" subtitle="Halls, hostels, joints and landmarks. The app’s map search finds these first. Click the map to add one.">
      <div className="map-shell">
        <div className="card" style={{ overflow: 'hidden', padding: 0 }}>
          <MapContainer center={[campus.center_lat, campus.center_lng]} zoom={16} className="map" style={{ height: '100%', cursor: 'crosshair' }}>
            <Tiles />
            <Clicks onPick={startNew} />
            <FlyTo target={fly} />
            {(list.data ?? []).map((p) => (
              <Marker key={p.id} position={[p.lat, p.lng]} icon={pin(p.kind, p.is_active, edit?.id === p.id)} eventHandlers={{ click: () => open(p) }} />
            ))}
            {edit && !edit.id && (
              <Marker position={[edit.lat, edit.lng]} icon={pin(edit.kind, true, true)} draggable
                eventHandlers={{ dragend: (e) => { const ll = e.target.getLatLng(); setEdit((x) => ({ ...x, lat: ll.lat, lng: ll.lng })) } }} />
            )}
          </MapContainer>
        </div>
        <div className="card" style={{ display: 'flex', flexDirection: 'column', overflow: 'hidden' }}>
          <div style={{ padding: 14 }} className="row">
            <div className="search grow"><Search size={16} /><input className="input" placeholder="Search places" value={q} onChange={(e) => setQ(e.target.value)} /></div>
            <Button size="sm" icon={<Plus size={15} />} onClick={() => startNew([campus.center_lat, campus.center_lng])}>Add</Button>
          </div>
          <div style={{ overflowY: 'auto', flex: 1 }}>
            {shown.length === 0 && <Empty icon={MapPin} title="No places yet">Click anywhere on the map to add the first one.</Empty>}
            {shown.map((p) => (
              <div key={p.id} className="list-item" style={{ cursor: 'pointer', opacity: p.is_active ? 1 : 0.5 }} onClick={() => open(p)}>
                <span style={{ fontSize: 20 }}>{EMOJI[p.kind]}</span>
                <div className="grow">
                  <div className="ellipsis" style={{ fontWeight: 700 }}>{p.name}</div>
                  <div className="small muted ellipsis">{KINDS[p.kind]}{p.aliases?.length ? ` · aka ${p.aliases.join(', ')}` : ''}</div>
                </div>
              </div>
            ))}
          </div>
        </div>
      </div>

      <Drawer open={!!edit} onClose={() => setEdit(null)} title={edit?.id ? 'Edit place' : 'New place'} subtitle={edit ? `${edit.lat.toFixed(5)}, ${edit.lng.toFixed(5)} · drag the pin to adjust` : ''}>
        {edit && (
          <div className="stack" style={{ gap: 14 }}>
            <Field label="Name"><input className="input" autoFocus value={edit.name} onChange={(e) => setEdit({ ...edit, name: e.target.value })} placeholder="Casely-Hayford Hall" /></Field>
            <Field label="Kind">
              <div className="row wrap">{Object.entries(KINDS).map(([k, l]) => (
                <button key={k} className={`chip ${edit.kind === k ? 'on' : ''}`} onClick={() => setEdit({ ...edit, kind: k })}>{EMOJI[k]} {l}</button>
              ))}</div>
            </Field>
            <Field label="Other names students use" hint="Comma separated, e.g. Casford, Casely"><input className="input" value={edit.aliasText} onChange={(e) => setEdit({ ...edit, aliasText: e.target.value })} /></Field>
            <div className="row"><Switch on={edit.is_active} onChange={(v) => setEdit({ ...edit, is_active: v })} /><span>Show in app search</span></div>
            <div className="row">
              <Button icon={<Save size={16} />} onClick={save}>{edit.id ? 'Save' : 'Add place'}</Button>
              {edit.id && <Button variant="ghost" icon={<Trash2 size={16} />} onClick={remove}>Delete</Button>}
            </div>
          </div>
        )}
      </Drawer>
    </Page>
  )
}
