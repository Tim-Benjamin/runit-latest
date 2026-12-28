import { readFileSync } from 'node:fs'
import { createDb, checker, actor, addUser } from './harness.mjs'

const MIGRATION = '20261228210000_parcel_privacy_buying_ratings.sql'
const { ok, done } = checker()

async function setup(db) {
  await db.exec(`update campuses set opens_at = '00:00', closes_at = '23:59:59' where code = 'UCC'`)
  const ucc = (await db.query("select id from campuses where code = 'UCC'")).rows[0].id
  const people = {}
  for (const [k, name] of [['C', 'Ama Customer'], ['D', 'Dede Other'], ['R', 'Kofi Runner'], ['R2', 'Yaw Runner'], ['A', 'Admin Person']]) {
    people[k] = await addUser(db, `${k}@ucc.edu.gh`, { full_name: name })
  }
  await db.query(`update profiles set campus_id = $1, phone = '0241111111'`, [ucc])
  for (const r of [people.R, people.R2]) {
    await db.query(`insert into runner_profiles (id, campus_id, status, momo_number, is_online)
                    values ($1, $2, 'active', '0240000000', true)`, [r, ucc])
  }
  await db.query('insert into admin_roles (user_id, campus_id) values ($1, $2)', [people.A, ucc])
  return { ucc, ...people }
}
const PARCEL = `select * from create_order('parcel', 'Move: charger', 'Valco Hall', 5.108787, -1.300098, 0, null,
  'Casford', 5.1170, -1.2930, '{"what":"charger","sender_name":"Esi","sender_phone":"0201234567","recipient_phone":"0207654321"}')`

// ── Numbers already saved on old orders move out ──
{
  const db = await createDb({ upTo: '20261228190000_contact_privacy_cron_cleanup.sql' })
  const as = actor(db)
  const { C } = await setup(db)
  const old = (await as(C, PARCEL)).rows[0]
  ok(old.details.sender_phone === '0201234567', 'before: the number is on the order')
  await db.exec(readFileSync(new URL(`../migrations/${MIGRATION}`, import.meta.url), 'utf8'))
  const row = (await db.query('select details from orders where id = $1', [old.id])).rows[0]
  ok(!('sender_phone' in row.details) && !('recipient_phone' in row.details) && row.details.sender_name === 'Esi',
    'migration: numbers removed from old orders, the rest kept')
  const r = await as(C, 'select * from order_parcel_phones($1)', [old.id])
  ok(r.rows[0]?.sender_phone === '0201234567', 'migration: numbers moved, not lost')
}

const db = await createDb()
const as = actor(db)
const { ucc, C, D, R, R2, A } = await setup(db)
const phones = async (uid, id) => (await as(uid, 'select * from order_parcel_phones($1)', [id])).rows ?? []
let r

// ── Parcel phones ──
const p = (await as(C, PARCEL)).rows[0]
ok(p && !JSON.stringify(p).includes('020'), 'parcel: no number in what create_order returns')
r = await as(R, 'select * from orders where id = $1', [p.id])
ok(r.rows.length === 1 && !JSON.stringify(r.rows[0]).includes('020'), 'parcel: runners browsing the feed see no number')
ok((await phones(R, p.id)).length === 0, 'parcel: a rung runner can’t fetch them before accepting')
ok(!!(await as(R, 'select * from order_parcel_contacts')).error, 'parcel: the table itself is closed')
await as(R, 'select * from accept_order($1)', [p.id])
ok((await phones(R, p.id))[0]?.recipient_phone === '0207654321', 'parcel: the assigned runner sees them')
ok((await phones(R2, p.id)).length === 0, 'parcel: other runners don’t')
ok((await phones(D, p.id)).length === 0, 'parcel: other customers don’t')
ok((await phones(A, p.id)).length === 1, 'parcel: campus admins do')
r = await as(R, 'select * from start_buying($1)', [p.id])
ok(!!r.error, 'buying: not for Pickup & drop', r.error)
for (const c of [0, null, null]) await as(R, 'select * from advance_order($1, $2)', [p.id, c])
ok((await phones(R, p.id)).length === 0, 'parcel: hidden from the runner after delivery')
ok((await phones(C, p.id)).length === 1, 'parcel: the customer keeps their own')

// ── Buying lock ──
const place = async (who = C) =>
  (await as(who, `select * from create_order('food', 'Jollof', 'Valco Hall', 5.108787, -1.300098, 20)`)).rows[0]
let o = await place()
r = await as(R, 'select * from start_buying($1)', [o.id])
ok(!!r.error, 'buying: only after accepting', r.error)
await as(R, 'select * from accept_order($1)', [o.id])
r = await as(R2, 'select * from start_buying($1)', [o.id])
ok(!!r.error, 'buying: only the assigned runner')
r = await as(C, 'select * from start_buying($1)', [o.id])
ok(!!r.error, 'buying: not the customer')
r = await as(R, 'select * from start_buying($1)', [o.id])
ok(!!r.rows?.[0]?.buying_at, 'buying: runner starts', r.error)
await as(R, 'select * from start_buying($1)', [o.id])
r = await db.query("select count(*)::int n from order_events where order_id = $1 and kind = 'buying'", [o.id])
ok(r.rows[0].n === 1, 'buying: tapping twice logs it once')
r = await as(C, 'select * from cancel_order($1)', [o.id])
ok(!!r.error && r.error.includes('already buying'), 'buying: the customer can’t cancel now', r.error)
await as(R, 'select runner_release_order($1)', [o.id])
r = await db.query('select status, buying_at from orders where id = $1', [o.id])
ok(r.rows[0].status === 'pending' && r.rows[0].buying_at === null, 'buying: giving it back clears the lock')
r = await as(C, 'select status from cancel_order($1)', [o.id])
ok(r.rows?.[0]?.status === 'cancelled', 'buying: then the customer can cancel', r.error)

o = await place()
await as(R, 'select * from accept_order($1)', [o.id])
r = await as(C, 'select status from cancel_order($1)', [o.id])
ok(r.rows?.[0]?.status === 'cancelled', 'cancel: still fine before the runner starts buying', r.error)

o = await place()
await as(R, 'select * from accept_order($1)', [o.id])
await as(R, 'select * from start_buying($1)', [o.id])
r = await as(A, `select status from admin_cancel_order($1, 'Shop burnt down')`, [o.id])
ok(r.rows?.[0]?.status === 'cancelled', 'buying: admins can still cancel', r.error)

// ── Ratings ──
const rate = (who, id, stars, comment = null) => as(who, 'select * from rate_runner($1, $2, $3)', [id, stars, comment])
o = await place()
await as(R, 'select * from accept_order($1)', [o.id])
r = await rate(C, o.id, 5)
ok(!!r.error, 'rating: not before delivery', r.error)
for (const c of [15, null, null]) await as(R, 'select * from advance_order($1, $2)', [o.id, c])
ok(!!(await rate(D, o.id, 1)).error, 'rating: only the customer who ordered')
ok(!!(await rate(R, o.id, 5)).error, 'rating: runners can’t rate themselves')
ok(!!(await rate(C, o.id, 6)).error, 'rating: 1 to 5 only')
r = await rate(C, o.id, 5, '  Very fast  ')
ok(r.rows?.[0]?.stars === 5 && r.rows[0].comment === 'Very fast', 'rating: saved', r.error)
r = await rate(C, o.id, 1)
ok(!!r.error && r.error.includes('already'), 'rating: once per delivery', r.error)
r = await rate(C, p.id, 4)
ok(!r.error, 'rating: works for Pickup & drop too', r.error)
r = await db.query('select rating, ratings_count from runner_profiles where id = $1', [R])
ok(Number(r.rows[0].rating) === 4.5 && r.rows[0].ratings_count === 2, 'rating: average and count updated')
r = await as(R, 'select * from order_ratings')
ok(r.rows?.length === 0, 'rating: runners can’t see who rated them')
r = await as(D, 'select * from order_ratings')
ok(r.rows?.length === 0, 'rating: other customers can’t either')
r = await as(A, 'select * from order_ratings')
ok(r.rows?.length === 2, 'rating: campus admins can')
r = await as(C, `insert into order_ratings values ($1, $2, $3, 5)`, [o.id, R, C])
ok(!!r.error, 'rating: no direct writes')
r = await as(C, 'select * from order_contact($1)', [o.id])
ok(Number(r.rows?.[0]?.rating) === 4.5 && r.rows[0].phone === null, 'rating: shown with the runner, phone still hidden')
r = await as(A, 'select * from admin_runner_roster($1)', [ucc])
ok(Number(r.rows?.find((x) => x.id === R)?.rating) === 4.5, 'rating: on the admin roster', r.error)
o = await place()
await as(R, 'select * from counter_order($1, $2)', [o.id, Number(o.suggested_fee) + 1])
r = await as(C, 'select * from order_counters($1)', [o.id])
ok(r.rows?.[0]?.ratings_count === 2, 'rating: shown on counter-offers', r.error)
ok(!!(await as('anon', 'select * from rate_runner($1, 5)', [o.id])).error, 'signed-out callers are refused')

process.exit(done() ? 1 : 0)
