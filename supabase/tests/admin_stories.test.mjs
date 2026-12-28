import { createDb, checker, actor, addUser } from './harness.mjs'

const db = await createDb()
const as = actor(db)
const { ok, done } = checker()
console.log('✓ all migrations applied')

await db.exec(`update campuses set opens_at = '00:00', closes_at = '23:59:59' where code = 'UCC'`)
const ucc = (await db.query("select id from campuses where code = 'UCC'")).rows[0].id
const other = (await db.query(`insert into campuses (code, name, city, center_lat, center_lng)
  values ('KNUST', 'KNUST', 'Kumasi', 6.67, -1.57) returning id`)).rows[0].id

const C = await addUser(db, 'customer@ucc.edu.gh', { full_name: 'Ama Customer' })
const K = await addUser(db, 'kumasi@knust.edu.gh', { full_name: 'Kwame Kumasi' })
const R = await addUser(db, 'runner@ucc.edu.gh', { full_name: 'Kofi Runner' })
const A = await addUser(db, 'admin@ucc.edu.gh', { full_name: 'Campus Admin' })
const S = await addUser(db, 'boss@runitgh.com', { full_name: 'Super Admin' })
const N = await addUser(db, 'newadmin@ucc.edu.gh', { full_name: 'New Admin' })
await db.query(`update profiles set campus_id = $1, phone = '0241111111'`, [ucc])
await db.query(`update profiles set campus_id = $1 where id = $2`, [other, K])
await db.query(`insert into runner_profiles (id, campus_id, status, momo_number, is_online) values ($1, $2, 'active', '0240000000', true)`, [R, ucc])
await db.query(`insert into runner_locations (runner_id, lat, lng) values ($1, 5.1171, -1.2931)`, [R])
await db.query(`insert into admin_roles (user_id, campus_id) values ($1, $2), ($3, null)`, [A, ucc, S])
const drop = [5.108787, -1.300098]

// ── Admin RPCs ──
let r = await as(C, 'select * from admin_overview($1)', [ucc])
ok(!!r.error, 'overview: customers can’t read admin numbers', r.error)
r = await as(C, `select * from create_order('food', 'Jollof', 'Valco Hall', $1, $2, 10)`, drop)
const o1 = r.rows?.[0]
r = await as(A, 'select admin_overview($1) v', [ucc])
const ov = r.rows?.[0]?.v
ok(ov?.orders_today === 1 && ov.active_orders === 1 && ov.online_runners === 1 && ov.series?.length === 14,
  'overview: today’s numbers and a 14-day series', JSON.stringify(ov)?.slice(0, 160) ?? r.error)
r = await as(A, 'select admin_overview($1) v', [other])
ok(!!r.error, 'overview: campus admins only see their own campus', r.error)
r = await as(S, 'select admin_overview($1) v', [other])
ok(!r.error, 'overview: super admins see every campus', r.error)

r = await as(A, 'select * from admin_my_campuses()')
ok(r.rows?.length === 1, 'campuses: campus admin manages one campus')
r = await as(S, 'select * from admin_my_campuses()')
ok(r.rows?.length === 2, 'campuses: super admin manages all')

r = await as(A, 'select * from admin_runner_roster($1)', [ucc])
ok(r.rows?.length === 1 && r.rows[0].email === 'runner@ucc.edu.gh' && r.rows[0].lat > 5 && Number(r.rows[0].balance) === 0,
  'roster: runners with email, live position and balance', r.error)
r = await as(A, `select * from admin_customers($1, 'ama')`, [ucc])
ok(r.rows?.length === 1 && Number(r.rows[0].orders_count) === 1, 'customers: search by name with order counts', r.error)

r = await as(C, `select * from admin_cancel_order($1, 'Testing')`, [o1.id])
ok(!!r.error, 'cancel: customers can’t use the admin cancel', r.error)
r = await as(A, `select * from admin_cancel_order($1, 'No')`, [o1.id])
ok(!!r.error, 'cancel: needs a proper reason', r.error)
r = await as(A, `select * from admin_cancel_order($1, 'Shop closed today')`, [o1.id])
ok(r.rows?.[0]?.status === 'cancelled' && r.rows[0].cancel_reason === 'RunIt support: Shop closed today', 'cancel: admin cancels with a reason', r.error)

const square = { type: 'Polygon', coordinates: [[[-1.31, 5.10], [-1.27, 5.10], [-1.27, 5.13], [-1.31, 5.13], [-1.31, 5.10]]] }
r = await as(A, 'select admin_set_campus_boundary($1, $2)', [ucc, JSON.stringify(square)])
ok(!r.error, 'boundary: admin saves a drawn polygon', r.error)
r = await as(C, 'select campus_boundary_geojson($1) g', [ucc])
ok(r.rows?.[0]?.g?.type === 'MultiPolygon', 'boundary: read back as GeoJSON')
r = await db.query('select center_lat, center_lng from campuses where id = $1', [ucc])
ok(Math.abs(r.rows[0].center_lat - 5.115) < 0.02 && Math.abs(r.rows[0].center_lng + 1.29) < 0.02, 'boundary: centre moves inside the new area')
const bowtie = { type: 'Polygon', coordinates: [[[-1.31, 5.10], [-1.27, 5.13], [-1.27, 5.10], [-1.31, 5.13], [-1.31, 5.10]]] }
r = await as(A, 'select admin_set_campus_boundary($1, $2)', [ucc, JSON.stringify(bowtie)])
ok(!!r.error && r.error.includes('crosses'), 'boundary: self-crossing shapes are refused', r.error)
r = await as(C, 'select * from quote_order(5.115, -1.29)')
ok(r.rows?.[0]?.campus_id === ucc, 'boundary: orders inside the new area still quote', r.error)

r = await as(A, `select admin_grant_role('newadmin@ucc.edu.gh', $1)`, [ucc])
ok(!!r.error, 'roles: only super admins add admins', r.error)
r = await as(S, `select admin_grant_role('nobody@x.com', $1)`, [ucc])
ok(!!r.error && r.error.includes('sign up'), 'roles: unknown email is explained', r.error)
r = await as(S, `select admin_grant_role('NewAdmin@ucc.edu.gh', $1)`, [ucc])
r = await as(N, 'select * from admin_my_campuses()')
ok(r.rows?.length === 1, 'roles: super admin adds a campus admin by email', r.error)
r = await as(A, 'select * from admin_list_admins()')
ok(r.rows?.length === 2, 'roles: campus admins list their campus’s admins', JSON.stringify(r.rows))
r = await as(S, 'select admin_revoke_role($1, null)', [S])
ok(!!r.error, 'roles: you can’t remove your own super admin role', r.error)
r = await as(S, 'select admin_revoke_role($1, $2)', [N, ucc])
r = await as(N, 'select * from admin_my_campuses()')
ok(r.rows?.length === 0, 'roles: super admin removes an admin')

// ── Statuses ──
r = await as(C, `insert into stories (campus_id, kind, body) values ($1, 'text', 'Hi')`, [ucc])
ok(!!r.error, 'stories: customers can’t post', r.error)
r = await as(A, `insert into stories (campus_id, kind) values ($1, 'image')`, [ucc])
ok(!!r.error, 'stories: an image status needs its media', r.error)
r = await as(A, `insert into stories (campus_id, kind, body, group_title, sort_order) values
  ($1, 'text', 'Free delivery today!', 'Promos', 1),
  ($1, 'image', null, 'Promos', 2),
  ($1, 'text', 'Runners: bonus weekend', 'Runners', 0) returning id`, [ucc])
ok(!!r.error, 'stories: the whole insert fails when one slide is incomplete', r.error)
r = await as(A, `insert into stories (campus_id, kind, body, group_title, sort_order, boost_views, boost_likes) values
  ($1, 'text', 'Free delivery today!', 'Promos', 1, 500, 40) returning id`, [ucc])
const s1 = r.rows?.[0]?.id
r = await as(A, `insert into stories (campus_id, kind, media_url, group_title, sort_order) values
  ($1, 'image', 'https://x.supabase.co/storage/v1/object/public/media/a.jpg', 'Promos', 2) returning id`, [ucc])
const s2 = r.rows?.[0]?.id
await as(A, `insert into stories (campus_id, audience, kind, body, group_title) values ($1, 'runners', 'text', 'Bonus weekend', 'Runners')`, [ucc])
await as(A, `insert into stories (campus_id, kind, body, starts_at, expires_at) values ($1, 'text', 'Old', now() - interval '3 days', now() - interval '2 days')`, [ucc])
r = await as(A, `insert into stories (campus_id, kind, body) values ($1, 'text', 'Other campus')`, [other])
ok(!!r.error, 'stories: campus admins post only on their campus', r.error)
await as(S, `insert into stories (kind, body, group_title) values ('text', 'RunIt everywhere', 'RunIt')`)

r = await as(C, `select * from story_feed('user')`)
ok(r.rows?.length === 3 && r.rows.map(x => x.group_title).join() === 'Promos,Promos,RunIt',
  'feed: live, campus + everywhere, user audience, grouped and ordered', r.rows?.map(x => x.body ?? x.kind).join(' | ') ?? r.error)
ok(r.rows[0].views === 500 && r.rows[0].likes === 40 && r.rows[0].seen === false, 'feed: shown counts include the boost')
r = await as(R, `select * from story_feed('runner')`)
ok(r.rows?.some(x => x.body === 'Bonus weekend') && !r.rows.some(x => x.body === 'Free delivery today!'), 'feed: runners get runner statuses')
r = await as(K, `select * from story_feed('user')`)
ok(r.rows?.length === 1 && r.rows[0].body === 'RunIt everywhere', 'feed: other campuses only see campus-wide ones')

r = await as(C, 'select view_story($1) v', [s1])
ok(r.rows?.[0]?.v === 501, 'views: viewing counts once', r.error)
r = await as(C, 'select view_story($1) v', [s1])
ok(r.rows?.[0]?.v === 501, 'views: viewing again doesn’t double count')
r = await as(C, 'select * from toggle_story_like($1)', [s1])
ok(r.rows?.[0]?.liked === true && r.rows[0].likes === 41, 'likes: like', r.error)
r = await as(C, 'select * from toggle_story_like($1)', [s1])
ok(r.rows?.[0]?.liked === false && r.rows[0].likes === 40, 'likes: tap again to unlike')
await as(C, 'select * from toggle_story_like($1)', [s1])
r = await as(C, `select seen, liked from story_feed('user') where id = $1`, [s1])
ok(r.rows?.[0]?.seen === true && r.rows[0].liked === true, 'feed: remembers what I saw and liked')
r = await as(C, 'select * from story_views')
ok(r.rows?.length === 0, 'views: customers can’t list who viewed')
r = await as(A, 'select user_id from story_views where story_id = $1', [s1])
ok(r.rows?.length === 1 && r.rows[0].user_id === C, 'views: admins see who viewed')
r = await as(A, 'update stories set boost_views = 2000 where id = $1 returning view_count + boost_views as shown', [s1])
ok(r.rows?.[0]?.shown === 2001, 'boost: admin raises the shown views', r.error)
r = await as(C, 'update stories set boost_likes = 99999 where id = $1 returning id', [s1])
ok(!r.error && r.rows.length === 0, 'boost: customers can’t boost')
void s2

// ── Announcements ──
r = await as(C, `insert into announcements (title) values ('Hack')`)
ok(!!r.error, 'announcements: customers can’t post', r.error)
r = await as(A, `insert into announcements (campus_id, title, body, style, audience) values
  ($1, 'Exams week hours', 'We close at 9pm', 'popup', 'all') returning id`, [ucc])
const a1 = r.rows?.[0]?.id
ok(!!a1, 'announcements: campus admin posts', r.error)
await as(A, `insert into announcements (campus_id, title, is_active) values ($1, 'Draft', false)`, [ucc])
await as(A, `insert into announcements (campus_id, title, starts_at) values ($1, 'Next week', now() + interval '7 days')`, [ucc])
await as(S, `insert into announcements (title, audience) values ('RunIt is in Kumasi!', 'users')`)
r = await as(C, 'select title from announcements order by created_at')
ok(r.rows?.map(x => x.title).join() === 'Exams week hours,RunIt is in Kumasi!', 'announcements: users see live ones for their campus + everywhere', r.rows?.map(x => x.title).join())
r = await as(K, 'select title from announcements')
ok(r.rows?.length === 1, 'announcements: other campuses don’t see UCC ones')
r = await as(A, 'select title from announcements')
ok(r.rows?.length === 4, 'announcements: admins see drafts and scheduled too')

// ── Boost limit ──
for (const [n, fine] of [[10000000, true], [10000001, false], [-1, false]]) {
  const e = await db.query('update stories set boost_likes = $1, boost_views = $1', [n]).then(() => null, (x) => x.message)
  ok(fine ? !e : !!e, `boost: ${n} is ${fine ? 'accepted' : 'refused'}`)
}

process.exit(done() ? 1 : 0)
