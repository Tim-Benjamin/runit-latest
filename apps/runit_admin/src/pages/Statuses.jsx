import { useEffect, useMemo, useState } from 'react'
import { AnimatePresence, motion } from 'framer-motion'
import { CircleDot, Eye, Heart, Image as ImageIcon, Rocket, StopCircle, Trash2, Type, Users, Video } from 'lucide-react'
import { useAdmin } from '../context/AdminContext'
import { supabase, must } from '../lib/supabase'
import { useLoad, useRealtime } from '../lib/hooks'
import { uploadMedia, videoThumbnail } from '../lib/upload'
import { ago, compact } from '../lib/format'
import { MAX_BOOST, readBoost } from '../lib/boost'
import { Avatar, Button, CountUp, Empty, Field, Modal, Page, Seg, useToast } from '../components/ui'
import Upload from '../components/Upload'

const BG = ['#004741', '#00302c', '#00C9A7', '#F0A92E', '#EF5F4E', '#2F7BFF', '#6C63FF', '#111111', '#F0EDE4']
const FONTS = { display: 'var(--display)', body: 'var(--body)', mono: 'ui-monospace, monospace' }
const HOURS = [24, 48, 72, 168]

const blank = {
  kind: 'text', group_title: 'RunIt', body: '', caption: '', bg_color: '#004741', text_color: '#F0EDE4', font: 'display',
  cta_label: '', cta_url: '', seconds: 6, audience: 'users', everywhere: false, hours: 24, boost_views: 0, boost_likes: 0,
}

export default function Statuses() {
  const { campus, isSuper, session } = useAdmin()
  const toast = useToast()
  const [form, setForm] = useState(blank)
  const [file, setFile] = useState(null)
  const [tab, setTab] = useState('live')
  const [viewersOf, setViewersOf] = useState(null)
  const set = (k) => (v) => setForm((f) => ({ ...f, [k]: v?.target ? v.target.value : v }))

  const list = useLoad(async () => must(await supabase.from('stories').select('*')
    .or(`campus_id.eq.${campus.id},campus_id.is.null`).order('created_at', { ascending: false }).limit(200)), [campus.id])
  useRealtime(`stories-${campus.id}`, [{ table: 'stories' }], () => list.reload())

  const now = Date.now()
  const live = (list.data ?? []).filter((s) => new Date(s.expires_at) > now && new Date(s.starts_at) <= now)
  const ended = (list.data ?? []).filter((s) => new Date(s.expires_at) <= now)
  const groups = useMemo(() => [...new Set((list.data ?? []).map((s) => s.group_title))], [list.data])
  const rings = useMemo(() => {
    const m = new Map()
    for (const s of live) m.set(s.group_title, [...(m.get(s.group_title) ?? []), s])
    return [...m.entries()]
  }, [live])

  const publish = async () => {
    if (form.kind === 'text' && !form.body.trim()) throw new Error('Write something for the text status')
    if (form.kind !== 'text' && !file) throw new Error(`Choose a ${form.kind === 'video' ? 'video' : 'photo'}`)
    if (file && file.size > 50 * 1024 * 1024) throw new Error('Files must be under 50 MB')
    // Before uploading, so a wrong number doesn't leave unused files behind.
    const boost_views = readBoost(form.boost_views, 'Extra views')
    const boost_likes = readBoost(form.boost_likes, 'Extra likes')
    const folder = `stories/${form.everywhere ? 'all' : campus.code}`
    let media_url = null, thumb_url = null
    if (file) {
      media_url = await uploadMedia(file, folder)
      if (form.kind === 'video') {
        const thumb = await videoThumbnail(file)
        if (thumb) thumb_url = await uploadMedia(thumb, folder)
      } else thumb_url = media_url
    }
    const starts = new Date()
    must(await supabase.from('stories').insert({
      campus_id: form.everywhere ? null : campus.id,
      audience: form.audience,
      group_title: form.group_title.trim() || 'RunIt',
      kind: form.kind,
      media_url, thumb_url,
      body: form.kind === 'text' ? form.body.trim() : null,
      caption: form.caption.trim() || null,
      bg_color: form.bg_color, text_color: form.text_color, font: form.font,
      cta_label: form.cta_label.trim() || null, cta_url: form.cta_url.trim() || null,
      seconds: Number(form.seconds),
      sort_order: (live.filter((s) => s.group_title === form.group_title).length + 1) * 10,
      starts_at: starts.toISOString(),
      expires_at: new Date(starts.getTime() + form.hours * 3600 * 1000).toISOString(),
      boost_views, boost_likes,
      created_by: session.user.id,
    }))
    toast('Status is live')
    setForm((f) => ({ ...blank, group_title: f.group_title, audience: f.audience, everywhere: f.everywhere }))
    setFile(null)
    list.reload()
  }

  return (
    <Page title="Statuses" subtitle="Slides customers tap through on the app’s Home screen. Views and likes update live.">
      {rings.length > 0 && (
        <div className="card card-pad row" style={{ gap: 18, overflowX: 'auto', marginBottom: 16 }}>
          {rings.map(([title, slides]) => {
            const first = slides[slides.length - 1]
            return (
              <div key={title} style={{ textAlign: 'center', width: 76 }}>
                <motion.div className="ring" animate={{ rotate: 360 }} transition={{ duration: 8, repeat: Infinity, ease: 'linear' }} style={{ margin: '0 auto' }}>
                  <motion.div animate={{ rotate: -360 }} transition={{ duration: 8, repeat: Infinity, ease: 'linear' }}
                    style={first.thumb_url ? { backgroundImage: `url(${first.thumb_url})`, backgroundSize: 'cover' } : { background: first.bg_color }}>
                    {!first.thumb_url && title.slice(0, 2)}
                  </motion.div>
                </motion.div>
                <div className="small ellipsis" style={{ fontWeight: 700, marginTop: 6 }}>{title}</div>
                <div className="small muted">{slides.length} slide{slides.length > 1 ? 's' : ''}</div>
              </div>
            )
          })}
        </div>
      )}

      <div className="compose">
        <div className="card card-pad stack" style={{ gap: 16 }}>
          <div className="spread"><h2>New status</h2>
            <Seg id="kind" value={form.kind} onChange={(k) => { set('kind')(k); setFile(null) }} options={[
              { value: 'text', label: <span className="row" style={{ gap: 6 }}><Type size={15} />Text</span> },
              { value: 'image', label: <span className="row" style={{ gap: 6 }}><ImageIcon size={15} />Photo</span> },
              { value: 'video', label: <span className="row" style={{ gap: 6 }}><Video size={15} />Video</span> },
            ]} />
          </div>

          <div className="form-grid">
            <Field label="Ring (group)" hint="Slides with the same name play together">
              <input className="input" list="groups" value={form.group_title} onChange={set('group_title')} maxLength={40} />
              <datalist id="groups">{groups.map((g) => <option key={g} value={g} />)}</datalist>
            </Field>
            <Field label="Who sees it">
              <select className="select" value={form.audience} onChange={set('audience')}>
                <option value="users">Customers</option><option value="runners">Runners</option><option value="all">Everyone</option>
              </select>
            </Field>
            {isSuper && (
              <Field label="Where">
                <select className="select" value={form.everywhere ? 'all' : 'campus'} onChange={(e) => set('everywhere')(e.target.value === 'all')}>
                  <option value="campus">{campus.code} only</option><option value="all">Every campus</option>
                </select>
              </Field>
            )}
          </div>

          <AnimatePresence mode="wait">
            <motion.div key={form.kind} initial={{ opacity: 0, x: 10 }} animate={{ opacity: 1, x: 0 }} exit={{ opacity: 0, x: -10 }} className="stack">
              {form.kind === 'text' ? (
                <>
                  <Field label="Text"><textarea className="textarea" maxLength={500} value={form.body} onChange={set('body')} placeholder="Free delivery on all gas refills today! 🔥" /></Field>
                  <div className="row wrap" style={{ gap: 18 }}>
                    <Field label="Background">
                      <div className="row wrap">
                        {BG.map((c) => <button key={c} className={`swatch ${form.bg_color.toLowerCase() === c.toLowerCase() ? 'on' : ''}`} style={{ background: c }}
                          onClick={() => setForm((f) => ({ ...f, bg_color: c, text_color: ['#F0EDE4', '#00C9A7', '#F0A92E'].includes(c) ? '#00201D' : '#F0EDE4' }))} />)}
                        <input type="color" value={form.bg_color} onChange={(e) => set('bg_color')(e.target.value.toUpperCase())} style={{ width: 34, height: 30, border: 0, background: 'none' }} />
                      </div>
                    </Field>
                    <Field label="Text colour"><input type="color" value={form.text_color} onChange={(e) => set('text_color')(e.target.value.toUpperCase())} style={{ width: 44, height: 32, border: 0, background: 'none' }} /></Field>
                    <Field label="Font"><Seg id="font" value={form.font} onChange={set('font')} options={[{ value: 'display', label: 'Bold' }, { value: 'body', label: 'Clean' }, { value: 'mono', label: 'Type' }]} /></Field>
                  </div>
                </>
              ) : (
                <>
                  <Upload accept={form.kind === 'video' ? 'video/mp4,video/webm,video/quicktime' : 'image/*'} file={file} onFile={setFile}
                    hint={form.kind === 'video' ? 'MP4, up to 50 MB. Keep it under 30 seconds.' : 'Portrait (9:16) photos look best.'} />
                  <Field label="Caption (optional)"><input className="input" maxLength={300} value={form.caption} onChange={set('caption')} /></Field>
                </>
              )}
            </motion.div>
          </AnimatePresence>

          <div className="form-grid">
            <Field label="Button text (optional)"><input className="input" maxLength={30} placeholder="Order now" value={form.cta_label} onChange={set('cta_label')} /></Field>
            <Field label="Button link"><input className="input" placeholder="https://…" value={form.cta_url} onChange={set('cta_url')} /></Field>
            {form.kind !== 'video' && (
              <Field label={`Shows for ${form.seconds}s`}><input type="range" min="3" max="15" value={form.seconds} onChange={set('seconds')} /></Field>
            )}
          </div>

          <Field label="Stays up for">
            <div className="row wrap">
              {HOURS.map((h) => <button key={h} className={`chip ${form.hours === h ? 'on' : ''}`} onClick={() => set('hours')(h)}>{h < 72 ? `${h} hours` : `${h / 24} days`}</button>)}
            </div>
          </Field>

          <div className="card card-pad" style={{ background: 'var(--sand)' }}>
            <div className="row" style={{ marginBottom: 10 }}><Rocket size={16} color="var(--cyprus)" /><b>Boost</b><span className="small muted">Added on top of real views and likes</span></div>
            <div className="form-grid">
              <Field label="Extra views" hint="Up to 10,000,000"><input className="input num" type="number" min="0" max={MAX_BOOST} step="1" value={form.boost_views} onChange={set('boost_views')} /></Field>
              <Field label="Extra likes" hint="Up to 10,000,000"><input className="input num" type="number" min="0" max={MAX_BOOST} step="1" value={form.boost_likes} onChange={set('boost_likes')} /></Field>
            </div>
          </div>

          <Button onClick={publish} icon={<CircleDot size={16} />}>Publish status</Button>
        </div>

        <PhonePreview form={form} file={file} />
      </div>

      <div className="spread" style={{ margin: '26px 0 12px' }}>
        <h2>Posted</h2>
        <Seg id="stab" value={tab} onChange={setTab} options={[{ value: 'live', label: 'Live', count: live.length }, { value: 'ended', label: 'Ended', count: ended.length }]} />
      </div>
      {(tab === 'live' ? live : ended).length === 0 ? <div className="card"><Empty icon={CircleDot} title={tab === 'live' ? 'No live statuses' : 'Nothing has ended yet'} /></div> : (
        <div className="grid" style={{ gridTemplateColumns: 'repeat(auto-fill, minmax(230px, 1fr))' }}>
          {(tab === 'live' ? live : ended).map((s) => <StoryCard key={s.id} story={s} onViewers={() => setViewersOf(s)} onChanged={list.reload} />)}
        </div>
      )}
      <Viewers story={viewersOf} onClose={() => setViewersOf(null)} />
    </Page>
  )
}

function PhonePreview({ form, file }) {
  const [t, setT] = useState(0)
  const url = useMemo(() => (file ? URL.createObjectURL(file) : null), [file])
  useEffect(() => {
    const start = Date.now()
    const id = setInterval(() => setT(((Date.now() - start) / (form.seconds * 1000)) % 1), 60)
    return () => clearInterval(id)
  }, [form.seconds, form.kind])
  return (
    <div className="preview">
      <div className="phone">
        <div className="phone-screen" style={{ background: form.kind === 'text' ? form.bg_color : '#000' }}>
          <div className="story-bars"><i><b style={{ width: `${t * 100}%` }} /></i><i /></div>
          <div className="row" style={{ position: 'absolute', top: 24, left: 12, zIndex: 3, color: '#fff' }}>
            <div className="ring" style={{ width: 30, height: 30, padding: 2 }}><div style={{ fontSize: 9, borderWidth: 2 }}>R</div></div>
            <b style={{ fontSize: 13, textShadow: '0 1px 4px #0006' }}>{form.group_title || 'RunIt'}</b><span style={{ fontSize: 11, opacity: 0.8 }}>now</span>
          </div>
          {form.kind === 'text' ? (
            <motion.div key={form.body + form.font} className="story-text" initial={{ scale: 0.96, opacity: 0 }} animate={{ scale: 1, opacity: 1 }}
              style={{ color: form.text_color, fontFamily: FONTS[form.font], fontWeight: form.font === 'body' ? 600 : 800 }}>
              {form.body || 'Your text appears here'}
            </motion.div>
          ) : url ? (
            form.kind === 'video' ? <video className="story-media" src={url} autoPlay muted loop playsInline /> : <img className="story-media" src={url} alt="" />
          ) : <div className="story-text" style={{ color: '#fff8', fontSize: 15 }}>{form.kind === 'video' ? 'Video preview' : 'Photo preview'}</div>}
          <div className="story-foot">
            {form.caption && form.kind !== 'text' && <div style={{ fontWeight: 600 }}>{form.caption}</div>}
            {form.cta_label && <div className="story-cta">{form.cta_label} →</div>}
            <div className="story-stats">
              <span className="row" style={{ gap: 5 }}><Eye size={15} />{compact(form.boost_views)}</span>
              <span className="row" style={{ gap: 5 }}><Heart size={15} fill="#ff4d6d" color="#ff4d6d" />{compact(form.boost_likes)}</span>
            </div>
          </div>
        </div>
      </div>
      <div className="small muted" style={{ textAlign: 'center', marginTop: 10 }}>Live preview</div>
    </div>
  )
}

function StoryCard({ story: s, onViewers, onChanged }) {
  const toast = useToast()
  const [bv, setBv] = useState(s.boost_views)
  const [bl, setBl] = useState(s.boost_likes)
  const dirty = Number(bv) !== s.boost_views || Number(bl) !== s.boost_likes
  const ended = new Date(s.expires_at) <= Date.now()

  const save = async () => {
    must(await supabase.from('stories').update({
      boost_views: readBoost(bv, 'Boost views'), boost_likes: readBoost(bl, 'Boost likes'),
    }).eq('id', s.id))
    toast('Boost updated'); onChanged()
  }
  const end = async () => { must(await supabase.from('stories').update({ expires_at: new Date(Date.now() + 1000).toISOString() }).eq('id', s.id)); toast('Status ended'); onChanged() }
  const remove = async () => { must(await supabase.from('stories').delete().eq('id', s.id)); toast('Deleted'); onChanged() }

  return (
    <motion.div className="card" layout initial={{ opacity: 0, y: 12 }} animate={{ opacity: 1, y: 0 }} style={{ overflow: 'hidden' }}>
      <div style={{ height: 170, position: 'relative', background: s.kind === 'text' ? s.bg_color : '#000' }}>
        {s.kind === 'text'
          ? <div className="story-text" style={{ fontSize: 15, color: s.text_color, fontFamily: FONTS[s.font], fontWeight: 800, padding: 18 }}>{s.body}</div>
          : <img className="story-media" src={s.thumb_url || s.media_url} alt="" />}
        {s.kind === 'video' && <div style={{ position: 'absolute', right: 10, top: 10 }}><span className="badge" style={{ background: '#000a', color: '#fff' }}><Video size={12} />video</span></div>}
        <div style={{ position: 'absolute', left: 10, top: 10 }}><span className="badge" style={{ background: '#000a', color: '#fff' }}>{s.group_title}</span></div>
      </div>
      <div className="card-pad stack" style={{ gap: 10 }}>
        <div className="row" style={{ gap: 16 }}>
          <span className="row" style={{ gap: 6, fontWeight: 800 }}><Eye size={16} color="var(--cyprus)" /><CountUp value={s.view_count + s.boost_views} format={(v) => compact(Math.round(v))} /></span>
          <span className="row" style={{ gap: 6, fontWeight: 800 }}><Heart size={16} color="#ff4d6d" fill="#ff4d6d" /><CountUp value={s.like_count + s.boost_likes} format={(v) => compact(Math.round(v))} /></span>
          <span className="small muted grow" style={{ textAlign: 'right' }}>{s.view_count} real views</span>
        </div>
        <div className="small muted">{s.campus_id ? '' : 'Every campus · '}{s.audience === 'users' ? 'Customers' : s.audience === 'runners' ? 'Runners' : 'Everyone'} · {ended ? `ended ${ago(s.expires_at)}` : `posted ${ago(s.created_at)}`}</div>
        <div className="row">
          <input className="input num" style={{ padding: '6px 10px' }} type="number" min="0" value={bv} onChange={(e) => setBv(e.target.value)} title="Boost views" />
          <input className="input num" style={{ padding: '6px 10px' }} type="number" min="0" value={bl} onChange={(e) => setBl(e.target.value)} title="Boost likes" />
          <AnimatePresence>{dirty && <motion.div initial={{ scale: 0 }} animate={{ scale: 1 }} exit={{ scale: 0 }}><Button size="sm" onClick={save}>Save</Button></motion.div>}</AnimatePresence>
        </div>
        <div className="row">
          <Button size="sm" variant="secondary" icon={<Users size={14} />} onClick={onViewers}>Viewers</Button>
          {!ended && <Button size="sm" variant="ghost" icon={<StopCircle size={14} />} onClick={end}>End</Button>}
          <Button size="sm" variant="ghost" icon={<Trash2 size={14} />} onClick={remove} title="Delete" />
        </div>
      </div>
    </motion.div>
  )
}

function Viewers({ story, onClose }) {
  const rows = useLoad(async () => {
    if (!story) return []
    const [views, likes] = await Promise.all([
      supabase.from('story_views').select('user_id, viewed_at').eq('story_id', story.id).order('viewed_at', { ascending: false }).limit(300),
      supabase.from('story_likes').select('user_id').eq('story_id', story.id),
    ])
    const v = must(views)
    const liked = new Set(must(likes).map((l) => l.user_id))
    const ids = v.map((x) => x.user_id)
    const people = ids.length ? must(await supabase.from('profiles').select('id, full_name').in('id', ids)) : []
    const names = new Map(people.map((p) => [p.id, p.full_name]))
    return v.map((x) => ({ ...x, name: names.get(x.user_id) || 'Someone', liked: liked.has(x.user_id) }))
  }, [story?.id])
  return (
    <Modal open={!!story} onClose={onClose}>
      <h2>Viewers</h2>
      <p className="muted small">{story?.view_count ?? 0} people viewed · boosts aren’t listed here.</p>
      <div style={{ maxHeight: 380, overflowY: 'auto' }}>
        {(rows.data ?? []).length === 0 && <div className="muted">No views yet.</div>}
        {(rows.data ?? []).map((r) => (
          <div key={r.user_id} className="row" style={{ padding: '8px 0' }}>
            <Avatar name={r.name} size={32} /><b className="grow">{r.name}</b>
            {r.liked && <Heart size={15} color="#ff4d6d" fill="#ff4d6d" />}
            <span className="small muted">{ago(r.viewed_at)}</span>
          </div>
        ))}
      </div>
      <div style={{ textAlign: 'right', marginTop: 12 }}><Button variant="secondary" onClick={onClose}>Close</Button></div>
    </Modal>
  )
}
