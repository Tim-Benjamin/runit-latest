import { useEffect, useMemo, useState } from 'react'
import { MapContainer, Marker, Polygon, GeoJSON, useMapEvents } from 'react-leaflet'
import L from 'leaflet'
import { Eraser, PenLine, Save, Undo2 } from 'lucide-react'
import { useAdmin } from '../context/AdminContext'
import { rpc, supabase, must } from '../lib/supabase'
import { useLoad } from '../lib/hooks'
import { Button, Field, Page, Seg, useToast } from '../components/ui'
import { FitGeoJson, Tiles } from '../components/maps'

const vertexIcon = L.divIcon({ className: '', iconSize: [14, 14], iconAnchor: [7, 7], html: '<div class="vertex"></div>' })

const FIELDS = [
  ['base_fee', 'Base fee (GH₵)', 'Every order starts here'],
  ['per_km_fee', 'Per km (GH₵)', 'Added for each km'],
  ['commission_pct', 'Commission (%)', 'RunIt’s share of the fee'],
  ['debt_limit', 'Runner debt limit (GH₵)', 'Go online locks above this'],
  ['item_cap_base', 'Item cap — new customer (GH₵)', 'Max a runner fronts at first'],
  ['item_cap_step', 'Cap grows per order (GH₵)', ''],
  ['item_cap_max', 'Item cap — max (GH₵)', ''],
  ['ring_seconds', 'Ring time (seconds)', 'How long each runner is rung'],
  ['ring_batch', 'Runners rung at once', ''],
  ['order_ttl_minutes', 'Order expires after (min)', 'If nobody takes it'],
]

export default function CampusSettings() {
  const { campus, reloadCampuses } = useAdmin()
  const toast = useToast()
  const [form, setForm] = useState(null)

  useEffect(() => {
    setForm({
      name: campus.name, city: campus.city, status: campus.status,
      opens_at: (campus.opens_at ?? '07:00').slice(0, 5), closes_at: (campus.closes_at ?? '22:00').slice(0, 5),
      ...Object.fromEntries(FIELDS.map(([k]) => [k, k === 'commission_pct' ? Math.round(Number(campus.commission_rate) * 1000) / 10 : campus[k]])),
    })
  }, [campus])

  if (!form) return null
  const set = (k) => (e) => setForm((f) => ({ ...f, [k]: e?.target ? e.target.value : e }))

  const save = async () => {
    const pct = Number(form.commission_pct)
    if (!(pct >= 0 && pct <= 100)) throw new Error('Commission must be between 0 and 100%')
    const patch = {
      name: form.name.trim(), city: form.city.trim(), status: form.status,
      opens_at: form.opens_at, closes_at: form.closes_at, commission_rate: pct / 100,
    }
    for (const [k] of FIELDS) if (k !== 'commission_pct') patch[k] = Number(form[k])
    must(await supabase.from('campuses').update(patch).eq('id', campus.id))
    toast('Campus settings saved')
    reloadCampuses()
  }

  return (
    <Page title="Campus settings" subtitle={`${campus.name} · prices, hours and the delivery area`}
      actions={<Button icon={<Save size={16} />} onClick={save}>Save settings</Button>}>
      <div className="grid two" style={{ alignItems: 'start' }}>
        <div className="card card-pad stack" style={{ gap: 18 }}>
          <div className="form-grid">
            <Field label="Name"><input className="input" value={form.name} onChange={set('name')} /></Field>
            <Field label="City"><input className="input" value={form.city} onChange={set('city')} /></Field>
            <Field label="Opens"><input className="input" type="time" value={form.opens_at} onChange={set('opens_at')} /></Field>
            <Field label="Closes"><input className="input" type="time" value={form.closes_at} onChange={set('closes_at')} /></Field>
          </div>
          <Field label="Status">
            <Seg id="cst" value={form.status} onChange={set('status')} options={[
              { value: 'live', label: 'Live' }, { value: 'paused', label: 'Paused' }, { value: 'coming_soon', label: 'Coming soon' },
            ]} />
          </Field>
          <div className="form-grid">
            {FIELDS.map(([k, label, hint]) => (
              <Field key={k} label={label} hint={hint}><input className="input num" inputMode="decimal" value={form[k] ?? ''} onChange={set(k)} /></Field>
            ))}
          </div>
          <PriceExample base={Number(form.base_fee)} perKm={Number(form.per_km_fee)} pct={Number(form.commission_pct)} />
        </div>
        <BoundaryEditor campus={campus} />
      </div>
    </Page>
  )
}

function PriceExample({ base, perKm, pct }) {
  const rows = [0.5, 1, 2, 3].map((km) => {
    const fee = Math.round((base + perKm * km) * 100) / 100
    return { km, fee, cut: fee * pct / 100 }
  })
  return (
    <div className="card card-pad" style={{ background: 'var(--sand)' }}>
      <b>What customers pay (approx.)</b>
      <div className="row wrap" style={{ marginTop: 10, gap: 10 }}>
        {rows.map((r) => (
          <div key={r.km} className="card" style={{ padding: '10px 14px', textAlign: 'center', minWidth: 110 }}>
            <div className="small muted">{r.km} km</div>
            <div style={{ font: '800 20px var(--display)' }}>GH₵{r.fee.toFixed(2)}</div>
            <div className="small muted">RunIt GH₵{r.cut.toFixed(2)}</div>
          </div>
        ))}
      </div>
    </div>
  )
}

function Clicks({ onAdd }) {
  useMapEvents({ click: (e) => onAdd([e.latlng.lat, e.latlng.lng]) })
  return null
}

function BoundaryEditor({ campus }) {
  const toast = useToast()
  const current = useLoad(() => rpc('campus_boundary_geojson', { p_campus_id: campus.id }), [campus.id])
  const [drawing, setDrawing] = useState(false)
  const [points, setPoints] = useState([])

  const geojson = useMemo(() => points.length >= 3
    ? { type: 'Polygon', coordinates: [[...points.map(([a, b]) => [b, a]), [points[0][1], points[0][0]]]] }
    : null, [points])

  const save = async () => {
    await rpc('admin_set_campus_boundary', { p_campus_id: campus.id, p_geojson: geojson })
    toast('Delivery area saved')
    setDrawing(false); setPoints([]); current.reload()
  }

  return (
    <div className="card" style={{ overflow: 'hidden' }}>
      <div className="card-head">
        <div><h3>Delivery area</h3><div className="small muted">{drawing ? 'Click the map to add corners. Drag a corner to move it.' : 'Orders can only be delivered inside this area.'}</div></div>
        {!drawing
          ? <Button size="sm" icon={<PenLine size={15} />} onClick={() => { setDrawing(true); setPoints([]) }}>Redraw</Button>
          : <div className="row">
              <Button size="sm" variant="ghost" icon={<Undo2 size={15} />} onClick={() => setPoints((p) => p.slice(0, -1))} disabled={!points.length} />
              <Button size="sm" variant="ghost" icon={<Eraser size={15} />} onClick={() => { setDrawing(false); setPoints([]) }}>Cancel</Button>
              <Button size="sm" icon={<Save size={15} />} disabled={!geojson} onClick={save}>Save</Button>
            </div>}
      </div>
      <div style={{ height: 520, padding: 14 }}>
        <MapContainer center={[campus.center_lat, campus.center_lng]} zoom={14} className="map" style={{ height: '100%', cursor: drawing ? 'crosshair' : undefined }}>
          <Tiles />
          {current.data && !drawing && (
            <>
              <GeoJSON key={JSON.stringify(current.data).length} data={current.data} style={{ color: '#004741', weight: 3, fillColor: '#00c9a7', fillOpacity: 0.12 }} />
              <FitGeoJson geojson={current.data} />
            </>
          )}
          {drawing && <Clicks onAdd={(p) => setPoints((ps) => [...ps, p])} />}
          {drawing && points.length >= 2 && <Polygon positions={points} pathOptions={{ color: '#f0a92e', weight: 3, dashArray: '6 6', fillOpacity: 0.12 }} />}
          {drawing && points.map((p, i) => (
            <Marker key={i} position={p} icon={vertexIcon} draggable
              eventHandlers={{ dragend: (e) => { const ll = e.target.getLatLng(); setPoints((ps) => ps.map((q, j) => j === i ? [ll.lat, ll.lng] : q)) } }} />
          ))}
        </MapContainer>
      </div>
    </div>
  )
}
