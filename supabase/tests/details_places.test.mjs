import { createDb, checker, actor, addUser } from './harness.mjs'

const db = await createDb()
const as = actor(db)
const { ok, done } = checker()
console.log('✓ all migrations applied')

await db.exec(`update campuses set opens_at = '00:00', closes_at = '23:59:59' where code = 'UCC'`)
const ucc = (await db.query("select id from campuses where code = 'UCC'")).rows[0].id

const C = await addUser(db, 'customer@ucc.edu.gh', { full_name: 'Ama Customer' })
const D = await addUser(db, 'other@ucc.edu.gh', { full_name: 'Dede Other' })
const R = await addUser(db, 'runner@ucc.edu.gh', { full_name: 'Kofi Runner' })
const R2 = await addUser(db, 'runner2@ucc.edu.gh', { full_name: 'Yaw Runner' })
const A = await addUser(db, 'admin@ucc.edu.gh', { full_name: 'Admin Person' })
await db.query(`update profiles set campus_id = $1, phone = '0241111111'`, [ucc])
for (const r of [R, R2]) {
  await db.query(`insert into runner_profiles (id, campus_id, status, momo_number, is_online)
                  values ($1, $2, 'active', '0240000000', true)`, [r, ucc])
}
await db.query(`insert into admin_roles (user_id, campus_id) values ($1, $2)`, [A, ucc])

const pickup = [5.1170, -1.2930], drop = [5.108787, -1.300098]

// ── Details + parcel ──
const details = { size: '12.5kg', fill: 'full', handover: 'At the porter’s lodge' }
let r = await as(C, `select * from create_order('gas', 'Refill 12.5 kg gas cylinder', 'Valco Hall Rm 2',
                     $1, $2, 15, null, 'Total, Kwaprow', null, null, $3::jsonb)`, [...drop, JSON.stringify(details)])
ok(r.rows?.[0]?.details?.size === '12.5kg' && r.rows[0].details.fill === 'full', 'create: stores per-category details', r.error)
const gasOrder = r.rows?.[0]

r = await as(C, `select * from create_order('food', 'Jollof', 'Valco', $1, $2, 0, null, null, null, null, '[1,2]'::jsonb)`, drop)
ok(!!r.error, 'create: details must be a JSON object', r.error)

r = await as(C, `select * from create_order('parcel', 'Send my laptop charger', 'Atlantic Hall', $1, $2, 30)`, drop)
ok(!!r.error && r.error.includes('collect'), 'parcel: refused without a pickup pin', r.error)

r = await as(C, `select * from create_order('parcel', 'Send my laptop charger', 'Atlantic Hall', $1, $2, 30,
                 null, 'Casely-Hayford Hall', $3, $4, '{"size":"small","fragile":false}'::jsonb)`, [...drop, ...pickup])
const parcel = r.rows?.[0]
ok(parcel?.category === 'parcel' && Number(parcel.item_budget) === 0 && parcel.distance_m > 0,
  'parcel: created with pickup, item budget forced to 0', r.error)

// ── Campus places ──
r = await as(C, `insert into campus_places (campus_id, name, kind, lat, lng) values ($1, 'Fake', 'hall', 5.11, -1.29)`, [ucc])
ok(!!r.error, 'places: customers cannot add campus places', r.error)

for (const [name, kind, lat, lng, aliases] of [
  ['Casely-Hayford Hall', 'hall', 5.1101, -1.2955, ['Casford']],
  ['Valco Hall', 'hall', 5.1140, -1.2890, []],
  ['Science Market', 'food', 5.1170, -1.2930, ['Sci market']],
  ['Atlantic Hall', 'hall', 5.1088, -1.3001, []],
  ['Old Site Gate', 'gate', 5.1050, -1.2800, []],
]) {
  r = await as(A, `insert into campus_places (campus_id, name, kind, lat, lng, aliases) values ($1, $2, $3, $4, $5, $6)`,
    [ucc, name, kind, lat, lng, aliases])
  if (r.error) console.log(r.error)
}
r = await db.query('select count(*)::int n from campus_places')
ok(r.rows[0].n === 5, 'places: campus admin adds places')

r = await as(C, `select name from search_places($1, 'hall', 5.1090, -1.3000)`, [ucc])
ok(r.rows?.length === 3 && r.rows[0].name === 'Atlantic Hall', 'search: word match, nearest first', r.rows?.map(x => x.name).join(', ') || r.error)
r = await as(C, `select name from search_places($1, 'Val')`, [ucc])
ok(r.rows?.[0]?.name === 'Valco Hall', 'search: prefix match')
r = await as(C, `select name from search_places($1, 'casford')`, [ucc])
ok(r.rows?.[0]?.name === 'Casely-Hayford Hall', 'search: matches an alias')
r = await as(C, `select name from search_places($1, '%')`, [ucc])
ok(r.rows?.length === 0, 'search: LIKE wildcards are escaped')
r = await as(C, `select name, distance_m from nearest_place(5.11702, -1.29302)`)
ok(r.rows?.[0]?.name === 'Science Market' && r.rows[0].distance_m < 10, 'nearest: finds the closest place')
r = await as(C, `select name from nearest_place(5.1300, -1.2700)`)
ok(r.rows?.length === 0, 'nearest: nothing when no place is close')

await db.query(`update campus_places set is_active = false where name = 'Old Site Gate'`)
r = await as(C, `select name from campus_places where name = 'Old Site Gate'`)
ok(r.rows?.length === 0, 'places: hidden places are invisible to customers')

// ── Saved places ──
r = await as(C, `insert into saved_places (label, name, icon, lat, lng) values ('Home', 'Valco Hall Rm 214', 'home', 5.114, -1.289) returning user_id`)
ok(r.rows?.[0]?.user_id === C, 'saved: user_id defaults to the caller', r.error)
r = await as(C, `insert into saved_places (label, lat, lng) values ('home', 5.1, -1.2)`)
ok(!!r.error, 'saved: labels are unique per user (case-insensitive)', r.error)
r = await as(D, `select * from saved_places`)
ok(r.rows?.length === 0, 'saved: others cannot see my places')
r = await as(D, `insert into saved_places (user_id, label, lat, lng) values ($1, 'Sneaky', 5.1, -1.2)`, [C])
ok(!!r.error, 'saved: cannot save places for someone else', r.error)
for (let i = 0; i < 11; i++) await as(C, `insert into saved_places (label, lat, lng) values ($1, 5.1, -1.2)`, [`P${i}`])
r = await as(C, `insert into saved_places (label, lat, lng) values ('One too many', 5.1, -1.2)`)
ok(!!r.error && r.error.includes('12'), 'saved: limited to 12', r.error)
r = await as(C, `delete from saved_places where label = 'P0' returning id`)
ok(r.rows?.length === 1, 'saved: can delete own place')

// ── Live tracking ──
r = await as(R, 'select update_my_location(5.1171, -1.2931, 90, 1.4)')
ok(!r.error, 'location: runner reports with heading and speed', r.error)
r = await as(R, 'select update_my_location(5.1171, -1.2931)')
ok(!r.error, 'location: heading/speed are optional', r.error)
await as(R2, 'select update_my_location(5.1180, -1.2940)')

r = await as(C, 'select * from runner_locations')
ok(r.rows?.length === 0, 'tracking: customer sees no runner before one is assigned')

// Runner takes the parcel order (it rang them or it is in the feed).
r = await as(R, 'select * from accept_order($1)', [parcel.id])
ok(r.rows?.[0]?.status === 'accepted', 'accept: runner takes the parcel order', r.error)

r = await as(C, 'select runner_id from runner_locations')
ok(r.rows?.length === 1 && r.rows[0].runner_id === R, 'tracking: customer sees only their runner during the delivery')
r = await as(D, 'select * from runner_locations')
ok(r.rows?.length === 0, 'tracking: other customers see nothing')

r = await as(R, 'select * from advance_order($1, 0)', [parcel.id])
r = await as(R, 'select * from advance_order($1)', [parcel.id])
r = await as(R, 'select * from advance_order($1)', [parcel.id])
ok(r.rows?.[0]?.status === 'delivered', 'advance: parcel delivered', r.error)
r = await as(C, 'select * from runner_locations')
ok(r.rows?.length === 0, 'tracking: access ends when the delivery ends')

r = await db.query(`select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'runner_locations'`)
ok(r.rows.length === 1, 'realtime: runner_locations is published')

void gasOrder
process.exit(done() ? 1 : 0)
