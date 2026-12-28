import { createDb, checker, actor, addUser } from './harness.mjs'

const db = await createDb()
const as = actor(db)
const { ok, done } = checker()
console.log('✓ all migrations applied')

await db.exec(`update campuses set opens_at = '00:00', closes_at = '23:59:59', item_cap_base = 100 where code = 'UCC'`)
const ucc = (await db.query("select id from campuses where code = 'UCC'")).rows[0].id
const other = (await db.query(`insert into campuses (code, name, city, center_lat, center_lng)
  values ('KNUST', 'KNUST', 'Kumasi', 6.67, -1.57) returning id`)).rows[0].id

const C = await addUser(db, 'customer@ucc.edu.gh', { full_name: 'Ama Customer' })
const D = await addUser(db, 'dede@ucc.edu.gh', { full_name: 'Dede' })
const K = await addUser(db, 'kumasi@knust.edu.gh', { full_name: 'Kwame' })
const R = await addUser(db, 'runner@ucc.edu.gh', { full_name: 'Kofi Runner' })
const A = await addUser(db, 'admin@ucc.edu.gh', { full_name: 'Campus Admin' })
await db.query(`update profiles set campus_id = $1`, [ucc])
await db.query(`update profiles set campus_id = $1 where id = $2`, [other, K])
await db.query(`insert into runner_profiles (id, campus_id, status, momo_number, is_online) values ($1, $2, 'active', '0240000000', true)`, [R, ucc])
await db.query(`insert into runner_locations (runner_id, lat, lng) values ($1, 5.1171, -1.2931)`, [R])
await db.query(`insert into admin_roles (user_id, campus_id) values ($1, $2)`, [A, ucc])
const drop = [5.108787, -1.300098]
const img = (n) => `https://x.supabase.co/storage/v1/object/public/media/shops/${n}.jpg`

// ── Admin builds a shop ──
let r = await as(C, `insert into shops (campus_id, name, lat, lng) values ($1, 'Hack', 5.11, -1.29)`, [ucc])
ok(!!r.error, 'shops: customers can’t add shops', r.error)
r = await as(A, `insert into shops (campus_id, name, kind, tagline, lat, lng, location_label, boost_views, boost_likes, is_featured)
  values ($1, 'Auntie Esi’s Kitchen', 'food', 'Jollof that slaps', 5.117, -1.293, 'Science Market', 900, 120, true) returning id`, [ucc])
const shop = r.rows?.[0]?.id
ok(!!shop, 'shops: campus admin adds a shop', r.error)
r = await as(A, `insert into shops (campus_id, name, kind, lat, lng) values ($1, 'Copy Corner', 'printing', 5.112, -1.291) returning id`, [ucc])
const printShop = r.rows?.[0]?.id
r = await as(A, `insert into shops (campus_id, name, lat, lng) values ($1, 'Elsewhere', 6.67, -1.57)`, [other])
ok(!!r.error, 'shops: campus admins can’t add shops on other campuses', r.error)
await db.query(`insert into shops (campus_id, name, lat, lng) values ($1, 'KNUST Snacks', 6.67, -1.57)`, [other])

r = await as(A, `insert into shop_items (shop_id, name, price, images) values ($1, 'Bad', 5, array['http://insecure.jpg'])`, [shop])
ok(!!r.error, 'items: photos must be https', r.error)
r = await as(A, `insert into shop_items (shop_id, name, price, images) values ($1, 'Too many', 5, $2)`, [shop, Array.from({ length: 9 }, (_, i) => img(i))])
ok(!!r.error, 'items: at most 8 photos', r.error)
r = await as(A, `insert into shop_items (shop_id, name, price, compare_at_price) values ($1, 'Bad price', 10, 8)`, [shop])
ok(!!r.error, 'items: old price must be higher than the price', r.error)
r = await as(A, `insert into shop_items (shop_id, name, description, price, compare_at_price, unit, images, is_featured, boost_views, boost_likes) values
  ($1, 'Jollof with chicken', 'Smoky party jollof', 30, 35, 'per pack', $2, true, 2000, 300) returning id`, [shop, [img(1), img(2), img(3)]])
const jollof = r.rows?.[0]?.id
ok(!!jollof, 'items: admin adds an item with 3 photos', r.error)
r = await as(A, `insert into shop_items (shop_id, name, price) values ($1, 'Sobolo', 5) returning id`, [shop])
const sobolo = r.rows?.[0]?.id
r = await as(A, `insert into shop_items (shop_id, name, price, in_stock) values ($1, 'Waakye', 20, false) returning id`, [shop])
const waakye = r.rows?.[0]?.id
r = await as(A, `insert into shop_items (shop_id, name, price, is_active) values ($1, 'Hidden', 1, false) returning id`, [shop])
const hidden = r.rows?.[0]?.id
r = await as(A, `insert into shop_items (shop_id, name, price, unit) values ($1, 'B&W print', 0.5, 'per page') returning id`, [printShop])
const page = r.rows?.[0]?.id

// ── Customers browse ──
r = await as(C, 'select * from shops')
ok(r.rows?.length === 0, 'shops: customers read through the market functions only')
r = await as(C, 'select * from market_shops()')
ok(r.rows?.length === 2 && r.rows[0].name === 'Auntie Esi’s Kitchen' && r.rows[0].views === 900 && r.rows[0].items_count === 3,
  'market_shops: my campus, featured first, boosted counts, active item count', JSON.stringify(r.rows?.[0]) ?? r.error)
r = await as(C, `select name from market_shops('printing')`)
ok(r.rows?.length === 1 && r.rows[0].name === 'Copy Corner', 'market_shops: filter by kind')
r = await as(C, `select name from market_shops(null, 'esi')`)
ok(r.rows?.length === 1, 'market_shops: search')
r = await as(K, 'select name from market_shops()')
ok(r.rows?.length === 1 && r.rows[0].name === 'KNUST Snacks', 'market_shops: other campuses see their own shops')

r = await as(C, 'select name, images, views, likes, liked from market_items(p_shop_id => $1)', [shop])
ok(r.rows?.length === 3 && r.rows[0].name === 'Jollof with chicken' && r.rows[0].images.length === 3 && r.rows[0].views === 2000,
  'market_items: a shop’s active items, featured first, with photos and boosted counts', r.rows?.map(x => x.name).join(', ') ?? r.error)
ok(r.rows.at(-1).name === 'Waakye', 'market_items: out-of-stock items last')
r = await as(C, `select name from market_items(p_featured => true)`)
ok(r.rows?.length === 1, 'market_items: featured only')
r = await as(C, `select name from market_items(p_search => 'print')`)
ok(r.rows?.length === 1 && r.rows[0].name === 'B&W print', 'market_items: search by item name')
r = await as(C, `select name from market_items(p_item_id => $1)`, [hidden])
ok(r.rows?.length === 0, 'market_items: hidden items stay hidden')

// ── Views & likes ──
r = await as(C, `select market_view('item', $1) v`, [jollof])
ok(r.rows?.[0]?.v === 2001, 'views: first view counts', r.error)
r = await as(C, `select market_view('item', $1) v`, [jollof])
ok(r.rows?.[0]?.v === 2001, 'views: once per person')
r = await as(D, `select market_view('item', $1) v`, [jollof])
ok(r.rows?.[0]?.v === 2002, 'views: another person counts')
r = await as(C, `select market_view('item', $1) v`, [hidden])
ok(!!r.error, 'views: hidden items can’t be viewed', r.error)
r = await as(C, `select * from market_toggle_like('item', $1)`, [jollof])
ok(r.rows?.[0]?.liked === true && r.rows[0].likes === 301, 'likes: like', r.error)
r = await as(C, `select liked from market_items(p_item_id => $1)`, [jollof])
ok(r.rows?.[0]?.liked === true, 'likes: remembered for me')
r = await as(C, `select * from market_toggle_like('item', $1)`, [jollof])
ok(r.rows?.[0]?.liked === false && r.rows[0].likes === 300, 'likes: tap again to unlike')
r = await as(C, `select * from market_toggle_like('shop', $1)`, [shop])
ok(r.rows?.[0]?.likes === 121, 'likes: shops can be liked too')
r = await as(A, 'update shop_items set boost_views = 5000 where id = $1 returning view_count + boost_views as shown', [jollof])
ok(r.rows?.[0]?.shown === 5002, 'boost: admin raises shown views', r.error)
r = await as(C, 'update shop_items set boost_likes = 1 where id = $1 returning id', [jollof])
ok(!!r.error || r.rows?.length === 0, 'boost: customers can’t boost')

// ── Ordering ──
r = await as(C, `select * from create_shop_order($1, '[]', 'Valco', $2, $3)`, [shop, ...drop])
ok(!!r.error && r.error.includes('empty'), 'order: empty cart refused', r.error)
r = await as(C, `select * from create_shop_order($1, $2, 'Valco', $3, $4)`, [shop, JSON.stringify([{ item_id: page, qty: 1 }]), ...drop])
ok(!!r.error, 'order: items must come from that shop', r.error)
r = await as(C, `select * from create_shop_order($1, $2, 'Valco', $3, $4)`, [shop, JSON.stringify([{ item_id: waakye, qty: 1 }]), ...drop])
ok(!!r.error && r.error.includes('out of stock'), 'order: out-of-stock refused', r.error)
r = await as(C, `select * from create_shop_order($1, $2, 'Valco', $3, $4)`, [shop, JSON.stringify([{ item_id: jollof, qty: 4 }]), ...drop])
ok(!!r.error && r.error.includes('limit'), 'order: over my item limit, with a clear message', r.error)
r = await as(K, `select * from create_shop_order($1, $2, 'Valco', $3, $4)`, [shop, JSON.stringify([{ item_id: jollof, qty: 1 }]), ...drop])
ok(!!r.error, 'order: can’t order from another campus’s shop', r.error)

r = await as(C, `select * from create_shop_order($1, $2, 'Valco Hall Rm 214', $3, $4, 'Call me')`,
  [shop, JSON.stringify([{ item_id: jollof, qty: 2, note: 'extra shito', price: 0.01 }, { item_id: sobolo, qty: 3 }]), ...drop])
const o = r.rows?.[0]
ok(o?.category === 'shop' && Number(o.item_budget) === 75 && o.pickup_name.startsWith('Auntie Esi’s Kitchen'),
  'order: placed with prices from the database (client price ignored)', r.error ?? JSON.stringify(o))
ok(o?.details?.items?.length === 2 && o.details.items[0].note === 'extra shito' && o.details.total === 75,
  'order: items, notes and total saved for the runner')
ok(o?.description === 'Auntie Esi’s Kitchen: 2× Jollof with chicken, 3× Sobolo', 'order: readable description', o?.description)
r = await db.query(`select count(*)::int n from order_offers where order_id = $1 and status = 'ringing'`, [o.id])
ok(r.rows[0].n === 1, 'order: nearby runner is rung like any order')

await as(A, 'update shops set is_open = false where id = $1', [shop])
r = await as(C, `select * from create_shop_order($1, $2, 'Valco', $3, $4)`, [shop, JSON.stringify([{ item_id: sobolo, qty: 1 }]), ...drop])
ok(!!r.error && r.error.includes('closed'), 'order: closed shops can’t take orders', r.error)

r = await as(C, `select * from create_order('prints', 'x', 'Valco', $1, $2)`, drop)
ok(!!r.error, 'categories: retired categories still refused', r.error)

process.exit(done() ? 1 : 0)
