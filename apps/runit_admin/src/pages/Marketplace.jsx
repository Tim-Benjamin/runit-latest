import { useEffect, useMemo, useRef, useState } from 'react'
import { AnimatePresence, Reorder, motion } from 'framer-motion'
import { MapContainer, Marker, useMapEvents } from 'react-leaflet'
import L from 'leaflet'
import {
  ArrowLeft, Eye, Heart, ImagePlus, Package, Pencil, Plus, Rocket, Save, Search, Star, Store, Trash2, X,
} from 'lucide-react'
import { useAdmin } from '../context/AdminContext'
import { supabase, must } from '../lib/supabase'
import { useDebounced, useLoad, useRealtime } from '../lib/hooks'
import { uploadMedia } from '../lib/upload'
import { compact, ghs } from '../lib/format'
import { readBoost } from '../lib/boost'
import { Badge, Button, CountUp, Drawer, Empty, Field, Page, Seg, Stat, Switch, useToast } from '../components/ui'
import { Tiles } from '../components/maps'

export const SHOP_KINDS = {
  food: { label: 'Food', emoji: '🍲' },
  printing: { label: 'Printing', emoji: '🖨' },
  gadgets: { label: 'Gadgets', emoji: '🎧' },
  groceries: { label: 'Groceries', emoji: '🛒' },
  fashion: { label: 'Fashion', emoji: '👟' },
  beauty: { label: 'Beauty', emoji: '💄' },
  stationery: { label: 'Stationery', emoji: '✏️' },
  services: { label: 'Services', emoji: '🧰' },
  other: { label: 'Other', emoji: '🛍' },
}
const MAX_PHOTOS = 8
const MAX_MB = 8

const shown = (x) => ({ views: x.view_count + x.boost_views, likes: x.like_count + x.boost_likes })
const num = (v) => (v === '' || v == null ? null : Number(v))

export default function Marketplace() {
  const { campus } = useAdmin()
  const [q, setQ] = useState('')
  const [kind, setKind] = useState('all')
  const [shopId, setShopId] = useState(null)
  const [editShop, setEditShop] = useState(null)
  const search = useDebounced(q, 200)

  const shops = useLoad(async () => must(await supabase.from('shops')
    .select('*, shop_items(count)').eq('campus_id', campus.id).order('is_featured', { ascending: false })
    .order('sort_order').order('name')), [campus.id])
  useRealtime(`shops-${campus.id}`, [{ table: 'shops', filter: `campus_id=eq.${campus.id}` }], () => shops.reload())

  const list = (shops.data ?? []).filter((s) => (kind === 'all' || s.kind === kind)
    && (!search || s.name.toLowerCase().includes(search.toLowerCase())))
  const totals = useMemo(() => (shops.data ?? []).reduce((t, s) => ({
    items: t.items + (s.shop_items?.[0]?.count ?? 0), views: t.views + shown(s).views, likes: t.likes + shown(s).likes,
  }), { items: 0, views: 0, likes: 0 }), [shops.data])
  const current = (shops.data ?? []).find((s) => s.id === shopId)

  const newShop = () => setEditShop({
    name: '', kind: 'food', tagline: '', description: '', phone: '', location_label: '', hours: '',
    lat: campus.center_lat, lng: campus.center_lng, is_open: true, is_active: true, is_featured: false,
    sort_order: 0, boost_views: 0, boost_likes: 0, logo_url: null, cover_url: null,
  })

  return (
    <Page title="Marketplace" subtitle="Shops and items customers can order from. Runners pick up at the shop and deliver."
      actions={!current && <Button icon={<Plus size={16} />} onClick={newShop}>New shop</Button>}>
      <AnimatePresence mode="wait" initial={false}>
        {current ? (
          <motion.div key="shop" initial={{ opacity: 0, x: 24 }} animate={{ opacity: 1, x: 0 }} exit={{ opacity: 0, x: 24 }}
            transition={{ type: 'spring', stiffness: 320, damping: 32 }}>
            <ShopItems shop={current} onBack={() => setShopId(null)} onEdit={() => setEditShop(current)} />
          </motion.div>
        ) : (
          <motion.div key="list" initial={{ opacity: 0, x: -24 }} animate={{ opacity: 1, x: 0 }} exit={{ opacity: 0, x: -24 }}
            transition={{ type: 'spring', stiffness: 320, damping: 32 }}>
            <div className="grid stats" style={{ marginBottom: 18 }}>
              <Stat label="Shops" value={(shops.data ?? []).length} icon={Store} dark />
              <Stat label="Items" value={totals.items} icon={Package} delay={0.05} />
              <Stat label="Views shown" value={totals.views} format={(v) => compact(Math.round(v))} icon={Eye} delay={0.1} />
              <Stat label="Likes shown" value={totals.likes} format={(v) => compact(Math.round(v))} icon={Heart} color="#ff4d6d" delay={0.15} />
            </div>
            <div className="spread wrap" style={{ marginBottom: 14, gap: 12 }}>
              <div className="search" style={{ minWidth: 220, flex: 1, maxWidth: 360 }}><Search size={16} />
                <input className="input" placeholder="Search shops" value={q} onChange={(e) => setQ(e.target.value)} /></div>
              <div className="row wrap">
                {['all', ...Object.keys(SHOP_KINDS)].map((k) => (
                  <button key={k} className={`chip ${kind === k ? 'on' : ''}`} onClick={() => setKind(k)}>
                    {k === 'all' ? 'All' : `${SHOP_KINDS[k].emoji} ${SHOP_KINDS[k].label}`}
                  </button>
                ))}
              </div>
            </div>
            {list.length === 0 ? (
              <div className="card"><Empty icon={Store} title={shops.loading ? 'Loading…' : 'No shops yet'}>
                Add a shop, then its items. They appear in the app’s Shop tab right away.</Empty></div>
            ) : (
              <motion.div className="grid shop-grid" layout>
                {list.map((s, i) => <ShopCard key={s.id} shop={s} index={i} onOpen={() => setShopId(s.id)} onEdit={() => setEditShop(s)} />)}
              </motion.div>
            )}
          </motion.div>
        )}
      </AnimatePresence>
      <ShopEditor shop={editShop} onClose={() => setEditShop(null)} onSaved={(id) => { shops.reload(); if (id) setShopId(id) }} />
    </Page>
  )
}

function ShopCard({ shop: s, index, onOpen, onEdit }) {
  const toast = useToast()
  const { views, likes } = shown(s)
  const flip = async (k, v) => { must(await supabase.from('shops').update({ [k]: v }).eq('id', s.id)); toast(`${s.name} updated`) }
  return (
    <motion.div className={`card shop-card ${s.is_active ? '' : 'off'}`} layout
      initial={{ opacity: 0, y: 16 }} animate={{ opacity: 1, y: 0 }} transition={{ delay: index * 0.03 }}
      whileHover={{ y: -3 }}>
      <div className="shop-cover" onClick={onOpen} style={s.cover_url ? { backgroundImage: `url(${s.cover_url})` } : undefined}>
        {!s.cover_url && <span className="shop-cover-emoji">{SHOP_KINDS[s.kind]?.emoji}</span>}
        <div className="row" style={{ position: 'absolute', top: 10, left: 10, gap: 6 }}>
          {s.is_featured && <span className="badge" style={{ background: '#f0a92e', color: '#2b1d00' }}><Star size={11} fill="currentColor" />Featured</span>}
          {!s.is_open && <span className="badge" style={{ background: '#000b', color: '#fff' }}>Closed</span>}
          {!s.is_active && <span className="badge" style={{ background: '#000b', color: '#fff' }}>Hidden</span>}
        </div>
        <div className="shop-logo">{s.logo_url ? <img src={s.logo_url} alt="" /> : s.name.slice(0, 1)}</div>
      </div>
      <div className="card-pad stack" style={{ gap: 8, paddingTop: 26 }}>
        <div className="spread">
          <div style={{ minWidth: 0 }} onClick={onOpen} role="button">
            <div className="ellipsis" style={{ fontWeight: 800, fontSize: 16 }}>{s.name}</div>
            <div className="small muted ellipsis">{SHOP_KINDS[s.kind]?.label} · {s.shop_items?.[0]?.count ?? 0} items{s.location_label ? ` · ${s.location_label}` : ''}</div>
          </div>
          <button className="btn ghost icon" onClick={onEdit} title="Edit shop"><Pencil size={16} /></button>
        </div>
        <div className="row" style={{ gap: 16 }}>
          <span className="row" style={{ gap: 6, fontWeight: 800 }}><Eye size={16} color="var(--cyprus)" /><CountUp value={views} format={(v) => compact(Math.round(v))} /></span>
          <span className="row" style={{ gap: 6, fontWeight: 800 }}><Heart size={16} color="#ff4d6d" fill="#ff4d6d" /><CountUp value={likes} format={(v) => compact(Math.round(v))} /></span>
        </div>
        <div className="row wrap" style={{ gap: 14 }}>
          <label className="row small" style={{ gap: 8 }}><Switch on={s.is_open} onChange={(v) => flip('is_open', v)} />Open</label>
          <label className="row small" style={{ gap: 8 }}><Switch on={s.is_active} onChange={(v) => flip('is_active', v)} />In app</label>
        </div>
        <Button size="sm" variant="secondary" onClick={onOpen}>Manage items →</Button>
      </div>
    </motion.div>
  )
}

// ── Shop editor ────────────────────────────────────────────────────────────
function PinPicker({ value, onChange }) {
  function Clicks() { useMapEvents({ click: (e) => onChange([e.latlng.lat, e.latlng.lng]) }); return null }
  const icon = useMemo(() => L.divIcon({ className: '', iconSize: [34, 34], iconAnchor: [17, 34], html: '<div class="shop-pin"><span>🛍</span></div>' }), [])
  return (
    <div className="card" style={{ overflow: 'hidden', padding: 0, height: 220 }}>
      <MapContainer center={value} zoom={17} style={{ height: '100%', cursor: 'crosshair' }}>
        <Tiles />
        <Clicks />
        <Marker position={value} icon={icon} draggable
          eventHandlers={{ dragend: (e) => { const ll = e.target.getLatLng(); onChange([ll.lat, ll.lng]) } }} />
      </MapContainer>
    </div>
  )
}

function ImageSlot({ url, label, onFile, onClear, round }) {
  const input = useRef(null)
  return (
    <div className={`img-slot ${round ? 'round' : ''}`} onClick={() => input.current?.click()}>
      {url ? <img src={url} alt="" /> : <><ImagePlus size={22} /><span className="small">{label}</span></>}
      {url && onClear && <button className="img-x" onClick={(e) => { e.stopPropagation(); onClear() }} aria-label="Remove"><X size={13} /></button>}
      <input ref={input} type="file" accept="image/*" hidden onChange={(e) => { const f = e.target.files?.[0]; if (f) onFile(f); e.target.value = '' }} />
    </div>
  )
}

function ShopEditor({ shop, onClose, onSaved }) {
  const { campus, session } = useAdmin()
  const toast = useToast()
  const [f, setF] = useState(null)
  const [logo, setLogo] = useState(null)
  const [cover, setCover] = useState(null)
  useEffect(() => { setF(shop ? { ...shop } : null); setLogo(null); setCover(null) }, [shop])
  const set = (k) => (v) => setF((x) => ({ ...x, [k]: v?.target ? v.target.value : v }))
  const preview = (file, url) => (file ? URL.createObjectURL(file) : url)

  const save = async () => {
    if (!f.name?.trim() || f.name.trim().length < 2) throw new Error('Give the shop a name')
    const phone = f.phone?.replace(/[\s-]/g, '') || null
    if (phone && !/^\+?[0-9]{9,15}$/.test(phone)) throw new Error('Phone should be digits only, e.g. 0241234567')
    for (const file of [logo, cover]) if (file && file.size > MAX_MB * 1024 * 1024) throw new Error(`Photos must be under ${MAX_MB} MB`)
    const boost_views = readBoost(f.boost_views, 'Extra views')
    const boost_likes = readBoost(f.boost_likes, 'Extra likes')
    const folder = `shops/${campus.code}`
    const row = {
      campus_id: campus.id, name: f.name.trim(), kind: f.kind, tagline: f.tagline?.trim() || null,
      description: f.description?.trim() || null, phone, location_label: f.location_label?.trim() || null,
      hours: f.hours?.trim() || null, lat: f.lat, lng: f.lng, is_open: f.is_open, is_active: f.is_active,
      is_featured: f.is_featured, sort_order: Number(f.sort_order) || 0,
      boost_views, boost_likes,
      logo_url: logo ? await uploadMedia(logo, folder) : f.logo_url,
      cover_url: cover ? await uploadMedia(cover, folder) : f.cover_url,
    }
    let id = f.id
    if (id) must(await supabase.from('shops').update(row).eq('id', id))
    else id = must(await supabase.from('shops').insert({ ...row, created_by: session.user.id }).select('id').single()).id
    toast(f.id ? 'Shop saved' : 'Shop added — now add its items')
    onSaved(f.id ? null : id); onClose()
  }
  const remove = async () => {
    if (!confirm(`Delete ${f.name} and all its items? Past orders keep their details.`)) return
    must(await supabase.from('shops').delete().eq('id', f.id)); toast('Shop deleted'); onSaved(null); onClose()
  }

  return (
    <Drawer open={!!f} onClose={onClose} title={f?.id ? 'Edit shop' : 'New shop'} subtitle={f?.id ? f.name : 'Customers see this in the Shop tab'}>
      {f && (
        <div className="stack" style={{ gap: 14 }}>
          <div className="cover-edit">
            <ImageSlot url={preview(cover, f.cover_url)} label="Cover photo (wide)" onFile={setCover} onClear={() => { setCover(null); set('cover_url')(null) }} />
            <div className="logo-edit"><ImageSlot round url={preview(logo, f.logo_url)} label="Logo" onFile={setLogo} onClear={() => { setLogo(null); set('logo_url')(null) }} /></div>
          </div>
          <div className="form-grid" style={{ marginTop: 22 }}>
            <Field label="Name"><input className="input" value={f.name} onChange={set('name')} maxLength={80} placeholder="Auntie Esi’s Kitchen" /></Field>
            <Field label="Phone (for the runner)"><input className="input" value={f.phone ?? ''} onChange={set('phone')} placeholder="0241234567" /></Field>
          </div>
          <Field label="Kind">
            <div className="row wrap">{Object.entries(SHOP_KINDS).map(([k, v]) => (
              <button key={k} className={`chip ${f.kind === k ? 'on' : ''}`} onClick={() => set('kind')(k)}>{v.emoji} {v.label}</button>
            ))}</div>
          </Field>
          <Field label="Tagline"><input className="input" value={f.tagline ?? ''} onChange={set('tagline')} maxLength={120} placeholder="Smoky jollof, every day" /></Field>
          <Field label="About the shop"><textarea className="textarea" value={f.description ?? ''} onChange={set('description')} maxLength={1000} /></Field>
          <div className="form-grid">
            <Field label="Where on campus"><input className="input" value={f.location_label ?? ''} onChange={set('location_label')} maxLength={120} placeholder="Science Market, stall 4" /></Field>
            <Field label="Opening hours"><input className="input" value={f.hours ?? ''} onChange={set('hours')} maxLength={80} placeholder="Mon–Sat · 8am–9pm" /></Field>
          </div>
          <Field label="Pickup pin" hint="Click the map or drag the pin. Runners are sent here.">
            <PinPicker value={[f.lat, f.lng]} onChange={([lat, lng]) => setF((x) => ({ ...x, lat, lng }))} />
          </Field>
          <div className="row wrap" style={{ gap: 18 }}>
            <label className="row" style={{ gap: 8 }}><Switch on={f.is_open} onChange={set('is_open')} />Open now</label>
            <label className="row" style={{ gap: 8 }}><Switch on={f.is_active} onChange={set('is_active')} />Show in app</label>
            <label className="row" style={{ gap: 8 }}><Switch on={f.is_featured} onChange={set('is_featured')} />Featured</label>
          </div>
          <BoostBox views={f.boost_views} likes={f.boost_likes} real={f.id ? { views: f.view_count, likes: f.like_count } : null}
            onViews={set('boost_views')} onLikes={set('boost_likes')} />
          <div className="row">
            <Button icon={<Save size={16} />} onClick={save}>{f.id ? 'Save shop' : 'Add shop'}</Button>
            {f.id && <Button variant="ghost" icon={<Trash2 size={16} />} onClick={remove}>Delete</Button>}
          </div>
        </div>
      )}
    </Drawer>
  )
}

function BoostBox({ views, likes, real, onViews, onLikes }) {
  return (
    <div className="card card-pad" style={{ background: 'var(--sand)' }}>
      <div className="row" style={{ marginBottom: 10 }}><Rocket size={16} color="var(--cyprus)" /><b>Boost</b>
        <span className="small muted">Added on top of real views and likes</span></div>
      <div className="form-grid">
        <Field label="Extra views" hint={real ? `${real.views} real · shows ${compact(real.views + (Number(views) || 0))}` : null}>
          <input className="input num" type="number" min="0" max="10000000" value={views} onChange={onViews} /></Field>
        <Field label="Extra likes" hint={real ? `${real.likes} real · shows ${compact(real.likes + (Number(likes) || 0))}` : null}>
          <input className="input num" type="number" min="0" max="10000000" value={likes} onChange={onLikes} /></Field>
      </div>
    </div>
  )
}

// ── Items of one shop ──────────────────────────────────────────────────────
function ShopItems({ shop, onBack, onEdit }) {
  const [edit, setEdit] = useState(null)
  const [tab, setTab] = useState('all')
  const items = useLoad(async () => must(await supabase.from('shop_items').select('*').eq('shop_id', shop.id)
    .order('is_featured', { ascending: false }).order('sort_order').order('name')), [shop.id])
  useRealtime(`items-${shop.id}`, [{ table: 'shop_items', filter: `shop_id=eq.${shop.id}` }], () => items.reload())
  const all = items.data ?? []
  const list = all.filter((i) => tab === 'all' || (tab === 'out' ? !i.in_stock : tab === 'hidden' ? !i.is_active : i.is_featured))
  const newItem = () => setEdit({ name: '', description: '', price: '', compare_at_price: '', unit: '', images: [], in_stock: true,
    is_active: true, is_featured: false, sort_order: all.length * 10, boost_views: 0, boost_likes: 0 })

  return (
    <>
      <div className="card shop-hero" style={shop.cover_url ? { backgroundImage: `linear-gradient(90deg, #00302cee 30%, #00302c88), url(${shop.cover_url})` } : undefined}>
        <button className="btn ghost icon" style={{ color: 'var(--sand)' }} onClick={onBack} aria-label="Back"><ArrowLeft size={20} /></button>
        <div className="shop-logo static">{shop.logo_url ? <img src={shop.logo_url} alt="" /> : shop.name.slice(0, 1)}</div>
        <div className="grow" style={{ minWidth: 0 }}>
          <h2 className="ellipsis" style={{ color: 'var(--sand)' }}>{shop.name}</h2>
          <div className="small ellipsis" style={{ opacity: 0.8 }}>{SHOP_KINDS[shop.kind]?.emoji} {SHOP_KINDS[shop.kind]?.label}{shop.hours ? ` · ${shop.hours}` : ''}{shop.is_open ? '' : ' · Closed'}</div>
        </div>
        <Button variant="secondary" size="sm" icon={<Pencil size={14} />} onClick={onEdit}>Edit shop</Button>
        <Button size="sm" icon={<Plus size={14} />} onClick={newItem}>Add item</Button>
      </div>
      <div className="spread" style={{ margin: '18px 0 12px' }}>
        <h2>Items</h2>
        <Seg id="itab" value={tab} onChange={setTab} options={[
          { value: 'all', label: 'All', count: all.length },
          { value: 'featured', label: 'Featured', count: all.filter((i) => i.is_featured).length },
          { value: 'out', label: 'Out of stock', count: all.filter((i) => !i.in_stock).length },
          { value: 'hidden', label: 'Hidden', count: all.filter((i) => !i.is_active).length },
        ]} />
      </div>
      {list.length === 0 ? (
        <div className="card"><Empty icon={Package} title={items.loading ? 'Loading…' : 'No items here'}>Add what this shop sells, with up to {MAX_PHOTOS} photos each.</Empty></div>
      ) : (
        <motion.div className="grid item-grid" layout>
          <AnimatePresence>{list.map((it, i) => <ItemCard key={it.id} item={it} index={i} onEdit={() => setEdit(it)} />)}</AnimatePresence>
        </motion.div>
      )}
      <ItemEditor item={edit} shop={shop} onClose={() => setEdit(null)} onSaved={items.reload} />
    </>
  )
}

function ItemCard({ item: it, index, onEdit }) {
  const toast = useToast()
  const [photo, setPhoto] = useState(0)
  const { views, likes } = shown(it)
  const flip = async (k, v) => { must(await supabase.from('shop_items').update({ [k]: v }).eq('id', it.id)); toast(`${it.name} updated`) }
  return (
    <motion.div className={`card item-card ${it.is_active ? '' : 'off'}`} layout
      initial={{ opacity: 0, scale: 0.96 }} animate={{ opacity: 1, scale: 1 }} exit={{ opacity: 0, scale: 0.9 }}
      transition={{ delay: index * 0.02 }}>
      <div className="item-photo" onClick={onEdit}>
        <AnimatePresence mode="popLayout" initial={false}>
          {it.images?.length
            ? <motion.img key={photo} src={it.images[photo]} alt="" initial={{ opacity: 0, x: 30 }} animate={{ opacity: 1, x: 0 }} exit={{ opacity: 0, x: -30 }} />
            : <span className="shop-cover-emoji">📦</span>}
        </AnimatePresence>
        {it.images?.length > 1 && (
          <div className="dots" onClick={(e) => e.stopPropagation()}>
            {it.images.map((_, i) => <button key={i} className={i === photo ? 'on' : ''} onClick={() => setPhoto(i)} aria-label={`Photo ${i + 1}`} />)}
          </div>
        )}
        <div className="row" style={{ position: 'absolute', top: 8, left: 8, gap: 6 }}>
          {it.is_featured && <span className="badge" style={{ background: '#f0a92e', color: '#2b1d00' }}><Star size={11} fill="currentColor" /></span>}
          {!it.in_stock && <span className="badge" style={{ background: '#000b', color: '#fff' }}>Out of stock</span>}
        </div>
      </div>
      <div className="card-pad stack" style={{ gap: 6 }}>
        <div className="ellipsis" style={{ fontWeight: 800 }}>{it.name}</div>
        <div className="row nowrap" style={{ gap: 8, alignItems: 'baseline' }}>
          <b className="num" style={{ color: 'var(--cyprus)' }}>{ghs(it.price)}</b>
          {it.compare_at_price && <s className="small muted num">{ghs(it.compare_at_price)}</s>}
          {it.unit && <span className="small muted ellipsis">{it.unit}</span>}
        </div>
        <div className="row small" style={{ gap: 14 }}>
          <span className="row" style={{ gap: 5, fontWeight: 700 }}><Eye size={14} color="var(--cyprus)" /><CountUp value={views} format={(v) => compact(Math.round(v))} /></span>
          <span className="row" style={{ gap: 5, fontWeight: 700 }}><Heart size={14} color="#ff4d6d" fill="#ff4d6d" /><CountUp value={likes} format={(v) => compact(Math.round(v))} /></span>
          <span className="muted grow nowrap" style={{ textAlign: 'right' }}>{it.images?.length ?? 0} photo{it.images?.length === 1 ? '' : 's'}</span>
        </div>
        <div className="row wrap" style={{ gap: 12, marginTop: 4 }}>
          <label className="row small" style={{ gap: 8 }}><Switch on={it.in_stock} onChange={(v) => flip('in_stock', v)} />In stock</label>
          <button className="btn ghost icon" style={{ marginLeft: 'auto' }} onClick={onEdit} title="Edit"><Pencil size={15} /></button>
        </div>
      </div>
    </motion.div>
  )
}

/** Photos: existing URLs + new files, drag to reorder, first one is the cover. */
function PhotoStrip({ photos, onChange }) {
  const input = useRef(null)
  const [over, setOver] = useState(false)
  const add = (files) => {
    const room = MAX_PHOTOS - photos.length
    const picked = [...files].filter((f) => f.type.startsWith('image/')).slice(0, room)
    onChange([...photos, ...picked.map((file) => ({ key: crypto.randomUUID(), file, url: URL.createObjectURL(file) }))])
  }
  return (
    <div className={`photo-strip ${over ? 'over' : ''}`}
      onDragOver={(e) => { if (e.dataTransfer.types.includes('Files')) { e.preventDefault(); setOver(true) } }}
      onDragLeave={() => setOver(false)}
      onDrop={(e) => { if (e.dataTransfer.files?.length) { e.preventDefault(); setOver(false); add(e.dataTransfer.files) } }}>
      <Reorder.Group axis="x" values={photos} onReorder={onChange} className="photo-row">
        {photos.map((p, i) => (
          <Reorder.Item key={p.key} value={p} className="photo" whileDrag={{ scale: 1.08, zIndex: 5, boxShadow: '0 12px 28px #0004' }}>
            <img src={p.url} alt="" draggable={false} />
            {i === 0 && <span className="photo-cover">Cover</span>}
            {p.file && <span className="photo-new">New</span>}
            <button className="img-x" onPointerDown={(e) => e.stopPropagation()} onClick={() => onChange(photos.filter((x) => x.key !== p.key))} aria-label="Remove photo"><X size={13} /></button>
          </Reorder.Item>
        ))}
      </Reorder.Group>
      {photos.length < MAX_PHOTOS && (
        <button className="photo add" onClick={() => input.current?.click()}>
          <ImagePlus size={22} /><span className="small">{photos.length ? 'Add' : 'Add photos'}</span>
        </button>
      )}
      <input ref={input} type="file" accept="image/*" multiple hidden onChange={(e) => { add(e.target.files ?? []); e.target.value = '' }} />
    </div>
  )
}

function ItemEditor({ item, shop, onClose, onSaved }) {
  const { campus } = useAdmin()
  const toast = useToast()
  const [f, setF] = useState(null)
  const [photos, setPhotos] = useState([])
  const [progress, setProgress] = useState(null)
  useEffect(() => {
    setF(item ? { ...item, compare_at_price: item.compare_at_price ?? '' } : null)
    setPhotos((item?.images ?? []).map((url) => ({ key: url, url })))
  }, [item])
  const set = (k) => (v) => setF((x) => ({ ...x, [k]: v?.target ? v.target.value : v }))

  const save = async () => {
    if (!f.name?.trim() || f.name.trim().length < 2) throw new Error('Name the item')
    const price = num(f.price)
    if (price == null || Number.isNaN(price) || price < 0) throw new Error('Set a price')
    const was = num(f.compare_at_price)
    if (was != null && was <= price) throw new Error('The old price must be higher than the price')
    for (const p of photos) if (p.file && p.file.size > MAX_MB * 1024 * 1024) throw new Error(`Each photo must be under ${MAX_MB} MB`)
    const boost_views = readBoost(f.boost_views, 'Extra views')
    const boost_likes = readBoost(f.boost_likes, 'Extra likes')
    const fresh = photos.filter((p) => p.file)
    let done = 0
    setProgress(fresh.length ? 0 : null)
    const images = []
    for (const p of photos) {
      if (p.file) { images.push(await uploadMedia(p.file, `shops/${campus.code}/items`)); setProgress(++done / fresh.length) }
      else images.push(p.url)
    }
    setProgress(null)
    const row = {
      shop_id: shop.id, name: f.name.trim(), description: f.description?.trim() || null, price, compare_at_price: was,
      unit: f.unit?.trim() || null, images, in_stock: f.in_stock, is_active: f.is_active, is_featured: f.is_featured,
      sort_order: Number(f.sort_order) || 0, boost_views, boost_likes,
    }
    if (f.id) must(await supabase.from('shop_items').update(row).eq('id', f.id))
    else must(await supabase.from('shop_items').insert(row))
    toast(f.id ? 'Item saved' : 'Item added')
    onSaved(); onClose()
  }
  const remove = async () => {
    if (!confirm(`Delete ${f.name}?`)) return
    must(await supabase.from('shop_items').delete().eq('id', f.id)); toast('Item deleted'); onSaved(); onClose()
  }

  return (
    <Drawer open={!!f} onClose={onClose} title={f?.id ? 'Edit item' : 'New item'} subtitle={shop.name}>
      {f && (
        <div className="stack" style={{ gap: 14 }}>
          <Field label={`Photos · ${photos.length}/${MAX_PHOTOS}`} hint="Drag to reorder. The first photo is the cover. Square photos look best.">
            <PhotoStrip photos={photos} onChange={setPhotos} />
          </Field>
          {progress != null && <div className="progress"><motion.div animate={{ width: `${progress * 100}%` }} /></div>}
          <Field label="Name"><input className="input" value={f.name} onChange={set('name')} maxLength={80} placeholder="Jollof with chicken" /></Field>
          <div className="form-grid">
            <Field label="Price (GH₵)"><input className="input num" type="number" min="0" step="0.5" value={f.price} onChange={set('price')} /></Field>
            <Field label="Old price (optional)" hint="Shown struck through"><input className="input num" type="number" min="0" step="0.5" value={f.compare_at_price} onChange={set('compare_at_price')} /></Field>
            <Field label="Unit (optional)"><input className="input" value={f.unit ?? ''} onChange={set('unit')} maxLength={24} placeholder="per pack" /></Field>
          </div>
          <Field label="Description"><textarea className="textarea" value={f.description ?? ''} onChange={set('description')} maxLength={1500} placeholder="What’s included, sizes, options…" /></Field>
          <div className="row wrap" style={{ gap: 18 }}>
            <label className="row" style={{ gap: 8 }}><Switch on={f.in_stock} onChange={set('in_stock')} />In stock</label>
            <label className="row" style={{ gap: 8 }}><Switch on={f.is_active} onChange={set('is_active')} />Show in app</label>
            <label className="row" style={{ gap: 8 }}><Switch on={f.is_featured} onChange={set('is_featured')} />Featured</label>
          </div>
          <BoostBox views={f.boost_views} likes={f.boost_likes} real={f.id ? { views: f.view_count, likes: f.like_count } : null}
            onViews={set('boost_views')} onLikes={set('boost_likes')} />
          <div className="row">
            <Button icon={<Save size={16} />} onClick={save}>{f.id ? 'Save item' : 'Add item'}</Button>
            {f.id && <Button variant="ghost" icon={<Trash2 size={16} />} onClick={remove}>Delete</Button>}
            {f.compare_at_price && num(f.compare_at_price) > num(f.price) && (
              <Badge color="#2e9e6b">−{Math.round((1 - num(f.price) / num(f.compare_at_price)) * 100)}% off</Badge>
            )}
          </div>
        </div>
      )}
    </Drawer>
  )
}
