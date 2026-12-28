import { Fragment, useCallback, useMemo, useState } from 'react'
import { MapContainer, GeoJSON, Polyline, Marker } from 'react-leaflet'
import { motion, AnimatePresence } from 'framer-motion'
import { Phone, Navigation } from 'lucide-react'
import { useAdmin } from '../context/AdminContext'
import { rpc, supabase, must } from '../lib/supabase'
import { useLoad, useRealtime, useTick } from '../lib/hooks'
import { ago, ACTIVE, CATEGORY, STATUS } from '../lib/format'
import { Avatar, Page, Seg, StatusBadge } from '../components/ui'
import { FitGeoJson, FlyTo, GlidingMarker, Tiles, runnerIcon, stopIcon } from '../components/maps'

const STALE_MS = 3 * 60 * 1000

export default function LiveMap() {
  const { campus } = useAdmin()
  useTick(10000)
  const [filter, setFilter] = useState('online')
  const [selected, setSelected] = useState(null)
  const [fly, setFly] = useState(null)

  const roster = useLoad(() => rpc('admin_runner_roster', { p_campus_id: campus.id }), [campus.id])
  const orders = useLoad(async () => must(await supabase.from('orders')
    .select('id, number, status, category, description, runner_id, pickup_name, pickup_lat, pickup_lng, dropoff_label, dropoff_lat, dropoff_lng, created_at')
    .eq('campus_id', campus.id).in('status', ACTIVE).order('created_at', { ascending: false })), [campus.id])
  const boundary = useLoad(() => rpc('campus_boundary_geojson', { p_campus_id: campus.id }), [campus.id])

  // Live: positions, online/offline, orders.
  useRealtime(`map-${campus.id}`, [
    { table: 'runner_locations' },
    { table: 'runner_profiles', filter: `campus_id=eq.${campus.id}` },
    { table: 'orders', filter: `campus_id=eq.${campus.id}` },
  ], (p) => {
    if (p.table === 'runner_locations' && p.new?.runner_id) {
      if (!(roster.data ?? []).some((r) => r.id === p.new.runner_id)) { roster.reload(); return }
      roster.setData((list) => list?.map((r) => r.id === p.new.runner_id
        ? { ...r, lat: p.new.lat, lng: p.new.lng, last_seen: p.new.updated_at }
        : r))
    } else if (p.table === 'runner_profiles' && p.new?.id) {
      roster.setData((list) => list?.map((r) => r.id === p.new.id ? { ...r, is_online: p.new.is_online, status: p.new.status } : r))
    } else if (p.table === 'orders') {
      orders.reload()
    }
  })

  const jobs = useMemo(() => {
    const m = new Map()
    for (const o of orders.data ?? []) if (o.runner_id) m.set(o.runner_id, o)
    return m
  }, [orders.data])

  const runners = (roster.data ?? []).filter((r) => r.status === 'active' && r.lat != null)
  const shown = runners.filter((r) => filter === 'all' || (filter === 'online' ? r.is_online : jobs.has(r.id)))
  const counts = {
    online: runners.filter((r) => r.is_online).length,
    busy: runners.filter((r) => jobs.has(r.id)).length,
    all: runners.length,
  }
  const waiting = (orders.data ?? []).filter((o) => o.status === 'pending')

  const colorFor = useCallback((r) => {
    if (jobs.has(r.id)) return '#f0a92e'
    if (r.is_online) return '#00c9a7'
    return '#8a9692'
  }, [jobs])

  const focus = (r) => {
    setSelected(r.id)
    setFly([r.lat, r.lng, 18])
  }

  const center = [campus.center_lat, campus.center_lng]

  return (
    <Page title="Live map" subtitle="Runners move on the map as they report their position (every few seconds during deliveries).">
      <div className="map-shell">
        <div className="card" style={{ position: 'relative', overflow: 'hidden' }}>
          <MapContainer center={center} zoom={campus.default_zoom ?? 15} className="map" style={{ height: '100%' }} zoomControl={false}>
            <Tiles />
            {boundary.data && (
              <>
                <GeoJSON key={campus.id} data={boundary.data} style={{ color: '#004741', weight: 2, dashArray: '6 6', fillColor: '#00c9a7', fillOpacity: 0.05 }} />
                <FitGeoJson geojson={boundary.data} />
              </>
            )}
            <FlyTo target={fly} />

            {/* Orders waiting for a runner */}
            {waiting.map((o) => (
              <Marker key={`w-${o.id}`} position={[o.dropoff_lat, o.dropoff_lng]} icon={stopIcon('?', '#6c63ff')} />
            ))}

            {/* Deliveries: runner → next stop */}
            {shown.map((r) => {
              const job = jobs.get(r.id)
              if (!job) return null
              const toPickup = job.status === 'accepted' && job.pickup_lat != null
              const target = toPickup ? [job.pickup_lat, job.pickup_lng] : [job.dropoff_lat, job.dropoff_lng]
              return (
                <Fragment key={`j-${r.id}`}>
                  <Polyline positions={[[r.lat, r.lng], target]} pathOptions={{ color: '#f0a92e', weight: 4, dashArray: '2 8', lineCap: 'round' }} />
                  {job.pickup_lat != null && <Marker position={[job.pickup_lat, job.pickup_lng]} icon={stopIcon('A', '#f0a92e')} />}
                  <Marker position={[job.dropoff_lat, job.dropoff_lng]} icon={stopIcon('B', '#004741')} />
                </Fragment>
              )
            })}

            {shown.map((r) => {
              const live = Date.now() - new Date(r.last_seen).getTime() < STALE_MS
              return (
                <GlidingMarker key={r.id} position={[r.lat, r.lng]}
                  icon={runnerIcon({ name: r.full_name, color: colorFor(r), live: live && r.is_online, selected: selected === r.id })}
                  zIndexOffset={selected === r.id ? 1000 : jobs.has(r.id) ? 500 : 0}
                  onClick={() => setSelected(r.id)} />
              )
            })}
          </MapContainer>

          <div className="row" style={{ position: 'absolute', top: 14, left: 14, zIndex: 500, gap: 8 }}>
            {[['#00c9a7', counts.online, 'online'], ['#f0a92e', counts.busy, 'on a delivery'], ['#6c63ff', waiting.length, 'waiting']].map(([c, n, l]) => (
              <motion.div key={l} layout className="card row" style={{ padding: '6px 12px', borderRadius: 999, gap: 8 }}>
                <span className="dot" style={{ background: c }} /><b className="num">{n}</b><span className="small muted">{l}</span>
              </motion.div>
            ))}
          </div>
        </div>

        <div className="card" style={{ display: 'flex', flexDirection: 'column', overflow: 'hidden' }}>
          <div style={{ padding: 14 }}>
            <Seg id="mapf" value={filter} onChange={setFilter} options={[
              { value: 'online', label: 'Online', count: counts.online },
              { value: 'busy', label: 'Busy', count: counts.busy },
              { value: 'all', label: 'All', count: counts.all },
            ]} />
          </div>
          <div style={{ overflowY: 'auto', flex: 1 }}>
            <AnimatePresence initial={false}>
              {shown.map((r) => {
                const job = jobs.get(r.id)
                const live = Date.now() - new Date(r.last_seen).getTime() < STALE_MS
                return (
                  <motion.div key={r.id} layout initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }}
                    className="list-item" style={{ cursor: 'pointer', background: selected === r.id ? 'rgb(0 71 65 / 6%)' : undefined }}
                    onClick={() => focus(r)}>
                    <div style={{ position: 'relative' }}>
                      <Avatar name={r.full_name} color={`${colorFor(r)}33`} />
                      <span className="dot" style={{ position: 'absolute', right: 0, bottom: 0, background: colorFor(r), border: '2px solid var(--paper)', width: 12, height: 12 }} />
                    </div>
                    <div className="grow">
                      <div className="ellipsis" style={{ fontWeight: 700 }}>{r.full_name || r.email}</div>
                      <div className="small muted ellipsis">
                        {job ? `#${job.number} · ${STATUS[job.status].label}` : r.is_online ? 'Free' : 'Offline'} · {live ? 'live' : ago(r.last_seen)}
                      </div>
                    </div>
                    {r.phone && <a className="btn ghost icon sm" href={`tel:${r.phone}`} onClick={(e) => e.stopPropagation()}><Phone size={16} /></a>}
                    <Navigation size={16} color="var(--muted)" />
                  </motion.div>
                )
              })}
            </AnimatePresence>
            {shown.length === 0 && <div className="empty small">No runners {filter === 'online' ? 'online' : filter === 'busy' ? 'on a delivery' : 'with a location'} right now.</div>}

            {waiting.length > 0 && (
              <>
                <div className="nav-label" style={{ color: 'var(--muted)' }}>Waiting for a runner</div>
                {waiting.map((o) => (
                  <div key={o.id} className="list-item" style={{ cursor: 'pointer' }} onClick={() => setFly([o.dropoff_lat, o.dropoff_lng, 18])}>
                    <div className="grow">
                      <div className="ellipsis" style={{ fontWeight: 700 }}>#{o.number} · {CATEGORY[o.category]}</div>
                      <div className="small muted ellipsis">{o.dropoff_label} · {ago(o.created_at)}</div>
                    </div>
                    <StatusBadge status={o.status} />
                  </div>
                ))}
              </>
            )}
          </div>
        </div>
      </div>
    </Page>
  )
}
