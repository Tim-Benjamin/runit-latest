import { useState } from 'react'
import { AnimatePresence, motion } from 'framer-motion'
import { BellRing, Info, Megaphone, PartyPopper, Send, Trash2, TriangleAlert } from 'lucide-react'
import { useAdmin } from '../context/AdminContext'
import { supabase, must } from '../lib/supabase'
import { useLoad } from '../lib/hooks'
import { uploadMedia } from '../lib/upload'
import { ago, dateTime } from '../lib/format'
import { Badge, Button, Empty, Field, Page, Seg, Switch, useToast } from '../components/ui'
import Upload from '../components/Upload'

const TONES = {
  info: { label: 'Info', color: '#004741', icon: Info },
  promo: { label: 'Promo', color: '#00a88c', icon: PartyPopper },
  warning: { label: 'Heads-up', color: '#d98b13', icon: TriangleAlert },
  success: { label: 'Good news', color: '#2e9e6b', icon: BellRing },
}

const blank = { title: '', body: '', style: 'banner', tone: 'info', audience: 'all', cta_label: '', cta_url: '', ends: '', everywhere: false, push: true }

export default function Announcements() {
  const { campus, isSuper, session } = useAdmin()
  const toast = useToast()
  const [form, setForm] = useState(blank)
  const [file, setFile] = useState(null)
  const set = (k) => (v) => setForm((f) => ({ ...f, [k]: v?.target ? v.target.value : v }))

  const list = useLoad(async () => must(await supabase.from('announcements').select('*')
    .or(`campus_id.eq.${campus.id},campus_id.is.null`).order('created_at', { ascending: false }).limit(100)), [campus.id])

  const sendPush = async (id) => {
    const { error } = await supabase.functions.invoke('announce', { body: { id } })
    if (error) {
      let msg = error.message
      try { msg = (await error.context.json()).error ?? msg } catch { /* keep */ }
      throw new Error(msg)
    }
    toast('Push sent')
    list.reload()
  }

  const publish = async () => {
    if (form.title.trim().length < 2) throw new Error('Give it a title')
    const image_url = file ? await uploadMedia(file, `announcements/${form.everywhere ? 'all' : campus.code}`) : null
    const row = must(await supabase.from('announcements').insert({
      campus_id: form.everywhere ? null : campus.id,
      title: form.title.trim(), body: form.body.trim() || null, image_url,
      style: form.style, tone: form.tone, audience: form.audience,
      cta_label: form.cta_label.trim() || null, cta_url: form.cta_url.trim() || null,
      ends_at: form.ends ? new Date(form.ends).toISOString() : null,
      created_by: session.user.id,
    }).select().single())
    toast('Announcement is live')
    if (form.push) {
      try { await sendPush(row.id) } catch (e) { toast(`Saved, but push failed: ${e.message}`, 'error') }
    }
    setForm(blank); setFile(null); list.reload()
  }

  const toggle = async (a) => { must(await supabase.from('announcements').update({ is_active: !a.is_active }).eq('id', a.id)); list.reload() }
  const remove = async (a) => { must(await supabase.from('announcements').delete().eq('id', a.id)); toast('Deleted'); list.reload() }

  const Tone = TONES[form.tone]
  const previewImg = file ? URL.createObjectURL(file) : null

  return (
    <Page title="Announcements" subtitle="Show a banner on Home, or a popup when the app opens. Optionally push it to every phone.">
      <div className="compose">
        <div className="card card-pad stack" style={{ gap: 16 }}>
          <div className="spread"><h2>New announcement</h2>
            <Seg id="astyle" value={form.style} onChange={set('style')} options={[{ value: 'banner', label: 'Banner' }, { value: 'popup', label: 'Popup' }]} />
          </div>
          <Field label="Title"><input className="input" maxLength={80} value={form.title} onChange={set('title')} placeholder="Exam week: we close at 9pm" /></Field>
          <Field label="Message (optional)"><textarea className="textarea" maxLength={600} value={form.body} onChange={set('body')} /></Field>
          <Field label="Tone">
            <div className="row wrap">{Object.entries(TONES).map(([k, t]) => (
              <button key={k} className={`chip ${form.tone === k ? 'on' : ''}`} onClick={() => set('tone')(k)} style={form.tone === k ? { background: t.color, borderColor: t.color } : undefined}><t.icon size={14} />{t.label}</button>
            ))}</div>
          </Field>
          <Upload accept="image/*" file={file} onFile={setFile} hint="Optional image (wide works best for banners)." />
          <div className="form-grid">
            <Field label="Button text"><input className="input" maxLength={30} value={form.cta_label} onChange={set('cta_label')} placeholder="Learn more" /></Field>
            <Field label="Button link"><input className="input" value={form.cta_url} onChange={set('cta_url')} placeholder="https://runitgh.com" /></Field>
            <Field label="Who sees it">
              <select className="select" value={form.audience} onChange={set('audience')}>
                <option value="all">Everyone</option><option value="users">Customers</option><option value="runners">Runners</option>
              </select>
            </Field>
            <Field label="Ends (optional)"><input className="input" type="datetime-local" value={form.ends} onChange={set('ends')} /></Field>
            {isSuper && (
              <Field label="Where">
                <select className="select" value={form.everywhere ? 'all' : 'campus'} onChange={(e) => set('everywhere')(e.target.value === 'all')}>
                  <option value="campus">{campus.code} only</option><option value="all">Every campus</option>
                </select>
              </Field>
            )}
          </div>
          <div className="row"><Switch on={form.push} onChange={set('push')} /><span><b>Also send a push notification</b><div className="small muted">Goes to every phone in the audience right away.</div></span></div>
          <Button onClick={publish} icon={<Megaphone size={16} />}>Publish</Button>
        </div>

        {/* Preview */}
        <div className="preview">
          <div className="phone">
            <div className="phone-screen" style={{ padding: '44px 14px 14px' }}>
              <div style={{ font: '800 20px var(--display)', color: 'var(--ink)', marginBottom: 12 }}>Hi Ama 👋</div>
              <AnimatePresence mode="wait">
                {form.style === 'banner' ? (
                  <motion.div key="b" initial={{ opacity: 0, y: 10 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0 }}
                    style={{ background: Tone.color, color: '#fff', borderRadius: 20, overflow: 'hidden' }}>
                    {previewImg && <img src={previewImg} alt="" style={{ width: '100%', height: 90, objectFit: 'cover', display: 'block' }} />}
                    <div style={{ padding: 14 }}>
                      <div className="row" style={{ gap: 8 }}><Tone.icon size={16} /><b style={{ fontSize: 14 }}>{form.title || 'Your title'}</b></div>
                      {form.body && <div style={{ fontSize: 12, opacity: 0.9, marginTop: 4 }}>{form.body}</div>}
                      {form.cta_label && <div className="story-cta" style={{ marginTop: 8, padding: '6px 12px', fontSize: 12 }}>{form.cta_label}</div>}
                    </div>
                  </motion.div>
                ) : (
                  <motion.div key="p" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }}
                    style={{ position: 'absolute', inset: 0, background: '#0008', display: 'grid', placeItems: 'center', padding: 18 }}>
                    <motion.div initial={{ scale: 0.8 }} animate={{ scale: 1 }} transition={{ type: 'spring', stiffness: 300, damping: 18 }}
                      style={{ background: 'var(--paper)', borderRadius: 24, overflow: 'hidden', width: '100%' }}>
                      {previewImg ? <img src={previewImg} alt="" style={{ width: '100%', height: 130, objectFit: 'cover', display: 'block' }} />
                        : <div style={{ height: 80, background: Tone.color, display: 'grid', placeItems: 'center', color: '#fff' }}><Tone.icon size={34} /></div>}
                      <div style={{ padding: 16 }}>
                        <b style={{ font: '800 17px var(--display)' }}>{form.title || 'Your title'}</b>
                        {form.body && <div className="small muted" style={{ marginTop: 6 }}>{form.body}</div>}
                        <div style={{ marginTop: 12, background: 'var(--cyprus)', color: 'var(--sand)', borderRadius: 999, padding: '9px 0', textAlign: 'center', fontWeight: 800, fontSize: 13 }}>{form.cta_label || 'Got it'}</div>
                      </div>
                    </motion.div>
                  </motion.div>
                )}
              </AnimatePresence>
            </div>
          </div>
          <div className="small muted" style={{ textAlign: 'center', marginTop: 10 }}>How it looks in the app</div>
        </div>
      </div>

      <h2 style={{ margin: '26px 0 12px' }}>Posted</h2>
      <div className="card">
        {(list.data ?? []).length === 0 && <Empty icon={Megaphone} title="No announcements yet" />}
        {(list.data ?? []).map((a) => {
          const T = TONES[a.tone] ?? TONES.info
          const over = a.ends_at && new Date(a.ends_at) < Date.now()
          return (
            <div key={a.id} className="list-item">
              <div className="avatar" style={{ background: `${T.color}22`, color: T.color }}><T.icon size={18} /></div>
              <div className="grow">
                <div className="row wrap"><b>{a.title}</b><Badge color={T.color}>{a.style}</Badge>{!a.campus_id && <Badge color="#6c63ff">all campuses</Badge>}{over && <Badge color="#8a9692">ended</Badge>}</div>
                <div className="small muted ellipsis">{a.body || '—'}</div>
                <div className="small muted">{a.audience} · {ago(a.created_at)}{a.ends_at ? ` · until ${dateTime(a.ends_at)}` : ''}{a.push_sent_at ? ` · pushed ${ago(a.push_sent_at)}` : ''}</div>
              </div>
              <Switch on={a.is_active} onChange={() => toggle(a)} />
              <Button size="sm" variant="secondary" icon={<Send size={14} />} onClick={() => sendPush(a.id)}>{a.push_sent_at ? 'Push again' : 'Push'}</Button>
              <Button size="sm" variant="ghost" icon={<Trash2 size={14} />} onClick={() => remove(a)} title="Delete" />
            </div>
          )
        })}
      </div>
    </Page>
  )
}

