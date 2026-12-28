import { createDb, checker, actor, addUser } from './harness.mjs'

const db = await createDb()
const as = actor(db)
const { ok, done } = checker()
console.log('✓ all migrations applied')

// Fake pg_net: records what would be sent to the push function.
await db.exec(`
  create schema net;
  create table net.calls (id serial primary key, url text, body jsonb, headers jsonb);
  create function net.http_post(url text, body jsonb default '{}', params jsonb default '{}',
                                headers jsonb default '{}', timeout_milliseconds integer default 5000)
  returns bigint language sql as $$
    insert into net.calls (url, body, headers) values (url, body, headers) returning id::bigint $$;
  insert into private.settings values ('functions_url', 'https://ref.supabase.co/functions/v1/'),
                                      ('push_secret', 'shh');
`)
const calls = async (where = 'true') =>
  (await db.query(`select body from net.calls where ${where} order by id`)).rows.map(r => r.body)
const clearCalls = () => db.exec('truncate net.calls')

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
await db.query(`insert into runner_locations (runner_id, lat, lng) values ($1, 5.1171, -1.2931), ($2, 5.1180, -1.2940)`, [R, R2])
const pickup = [5.1170, -1.2930], drop = [5.108787, -1.300098]

async function deliverOrder(fee = 10) {
  let r = await as(C, `select * from create_order('food', 'Jollof', 'Valco Hall', $1, $2, 20, null, 'Science Market', $3, $4)`, [...drop, ...pickup])
  const o = r.rows?.[0]
  r = await as(R, 'select * from accept_order($1)', [o.id])
  await as(R, 'select * from advance_order($1, 18)', [o.id])
  await as(R, 'select * from advance_order($1)', [o.id])
  r = await as(R, 'select * from advance_order($1)', [o.id])
  return r.rows?.[0] ?? { error: r.error }
}

// ── Categories ──
let r = await as(C, `select * from create_order('prints', 'Print stuff', 'Valco Hall', $1, $2, 0)`, drop)
ok(!!r.error, 'categories: retired categories are refused for new orders', r.error)

// ── Push: ring, accept, steps ──
await clearCalls()
r = await as(C, `select * from create_order('food', 'Jollof with chicken', 'Valco Hall', $1, $2, 20, null, 'Science Market', $3, $4)`, [...drop, ...pickup])
const o1 = r.rows?.[0]
let sent = await calls()
const ringR = sent.find(b => b.kind === 'ring' && b.user_id === R)
ok(!!ringR && ringR.app === 'runner' && ringR.order_id === o1.id && ringR.title.startsWith('New order'),
  'push: rung runner gets a ring push', JSON.stringify(ringR))
const h = (await db.query('select url, headers from net.calls limit 1')).rows[0]
ok(h.url === 'https://ref.supabase.co/functions/v1/push' && h.headers['x-push-secret'] === 'shh',
  'push: goes to the push function with the secret')

await clearCalls()
r = await as(R2, 'select counter_order($1, 9)', [o1.id])
sent = await calls()
ok(sent.some(b => b.kind === 'countered' && b.user_id === C && b.app === 'user'), 'push: customer told about a counter-offer', r.error)
ok(sent.some(b => b.kind === 'ring_end' && b.user_id === R2), 'push: countering stops that runner’s ring')

await clearCalls()
r = await as(R, 'select * from accept_order($1)', [o1.id])
sent = await calls()
ok(sent.some(b => b.kind === 'accepted' && b.user_id === C && b.title === 'Kofi is on it'), 'push: customer told the runner is on it', r.error)
ok(sent.some(b => b.kind === 'ring_end' && b.user_id === R), 'push: accepting stops the ring')

await clearCalls()
await as(R, 'select * from advance_order($1, 18)', [o1.id])
await as(R, 'select * from advance_order($1)', [o1.id])
r = await as(R, 'select * from advance_order($1)', [o1.id])
sent = (await calls()).map(b => b.kind)
ok(JSON.stringify(sent) === JSON.stringify(['on_the_way', 'arrived', 'delivered']), 'push: customer gets picked up / arrived / delivered', sent.join(','))
const delivered = r.rows?.[0]

// ── Ledger ──
r = await as(R, 'select kind, amount::float as amount, order_id from runner_ledger')
ok(r.rows?.length === 1 && r.rows[0].kind === 'commission' && r.rows[0].amount === Number(delivered.commission),
  'ledger: delivery adds its commission', JSON.stringify(r.rows))
r = await as(R, 'select * from my_wallet()')
ok(Number(r.rows?.[0]?.owed) === Number(delivered.commission) && r.rows[0].locked === false, 'wallet: shows what I owe, not locked yet')
r = await as(R2, 'select * from runner_ledger')
ok(r.rows?.length === 0, 'ledger: runners can’t see each other’s')
r = await as(R, `insert into runner_ledger (runner_id, kind, amount) values ($1, 'payment', -100)`, [R])
ok(!!r.error, 'ledger: runners can’t write to it', r.error)
await db.query(`update orders set status = 'arrived' where id = $1`, [o1.id])
await db.query(`update orders set status = 'delivered' where id = $1`, [o1.id])
r = await db.query('select count(*)::int n from runner_ledger')
ok(r.rows[0].n === 1, 'ledger: one commission per order, even if re-delivered')

// ── Debt limit ──
await db.query(`update campuses set debt_limit = 1 where id = $1`, [ucc])
const o2 = await deliverOrder()
ok(o2.status === 'delivered', 'second delivery', o2.error)
r = await db.query('select is_online from runner_profiles where id = $1', [R])
ok(r.rows[0].is_online === false, 'limit: going over the debt limit takes the runner offline')
r = await as(R, 'select set_runner_online(true)')
ok(!!r.error && r.error.includes('Pay with MoMo'), 'limit: Go online is locked while over the limit', r.error)
r = await as(R, 'select * from my_wallet()')
const owed = Number(r.rows?.[0]?.owed)
ok(r.rows?.[0]?.locked === true, 'wallet: shows locked', `owes ${owed}`)

// ── Paying ──
r = await as(R, 'select * from start_commission_payment(1000)')
ok(!!r.error && r.error.includes('more than you owe'), 'pay: can’t pay more than owed', r.error)
r = await as(R2, 'select * from start_commission_payment()')
ok(!!r.error, 'pay: nothing to pay when you owe nothing', r.error)
r = await as(R, 'select * from start_commission_payment()')
const p1 = r.rows?.[0]
ok(p1?.status === 'pending' && Number(p1.amount) === owed && /^RUNIT-[0-9A-F]{14}$/.test(p1.reference),
  'pay: starts a pending payment for the full amount', p1?.reference)
r = await as(R, 'select * from start_commission_payment()')
const p2 = r.rows?.[0]
r = await db.query('select status from commission_payments where id = $1', [p1.id])
ok(r.rows[0].status === 'abandoned', 'pay: starting again abandons the earlier attempt')
r = await as(R, 'select * from my_wallet()')
ok(r.rows?.[0]?.pending_reference === p2.reference, 'wallet: shows the open payment')

r = await as(R, `select * from confirm_commission_payment($1, $2)`, [p2.reference, Math.round(owed * 100)])
ok(!!r.error, 'pay: runners can’t confirm their own payment', r.error)
r = await as('service', `select * from confirm_commission_payment($1, 1)`, [p2.reference])
ok(r.rows?.[0]?.status === 'failed', 'pay: wrong amount is marked failed', r.error)

r = await as(R, 'select * from start_commission_payment()')
const p3 = r.rows?.[0]
r = await as('service', `select * from confirm_commission_payment($1, $2, 'mobile_money')`, [p3.reference, Math.round(owed * 100)])
ok(r.rows?.[0]?.status === 'success' && r.rows[0].channel === 'mobile_money', 'pay: correct amount succeeds', r.error)
r = await as('service', `select * from confirm_commission_payment($1, $2)`, [p3.reference, Math.round(owed * 100)])
r = await as(R, 'select * from my_wallet()')
ok(Number(r.rows?.[0]?.owed) === 0 && r.rows[0].locked === false, 'pay: balance cleared once (confirming twice is safe)', JSON.stringify(r.rows?.[0]))
r = await as(R, 'select set_runner_online(true)')
ok(!r.error, 'limit: back online after paying', r.error)

// ── Admin adjustments ──
r = await as(A, `select * from admin_adjust_ledger($1, 5, 'Cash handed to admin')`, [R])
ok(Number(r.rows?.[0]?.amount) === 5, 'admin: campus admin can adjust a runner’s balance', r.error)
r = await as(R, `select * from admin_adjust_ledger($1, -50, 'Forgive me')`, [R])
ok(!!r.error, 'admin: runners can’t adjust their own balance', r.error)

// ── Tokens ──
const token = 'fcm-token-' + 'x'.repeat(40)
r = await as(C, `select register_push_token($1, 'user')`, [token])
ok(!r.error, 'tokens: register', r.error)
r = await as(D, `select register_push_token($1, 'user')`, [token])
r = await db.query('select user_id from push_tokens where token = $1', [token])
ok(r.rows[0].user_id === D, 'tokens: signing in as someone else on the same phone moves the token')
r = await as(C, 'select * from push_tokens')
ok(r.rows?.length === 0, 'tokens: only your own are visible')
r = await as(D, `select unregister_push_token($1)`, [token])
r = await db.query('select count(*)::int n from push_tokens')
ok(r.rows[0].n === 0, 'tokens: sign-out removes it')

// ── Cancel with a runner assigned ──
await db.query(`update campuses set debt_limit = 1000 where id = $1`, [ucc])
r = await as(C, `select * from create_order('groceries', 'Bread', 'Valco Hall', $1, $2, 10, null, 'Shop', $3, $4)`, [...drop, ...pickup])
const o3 = r.rows?.[0]
await as(R, 'select * from accept_order($1)', [o3.id])
await clearCalls()
r = await as(C, `select cancel_order($1, 'Changed my mind')`, [o3.id])
sent = await calls()
ok(sent.some(b => b.kind === 'cancelled' && b.user_id === R && b.app === 'runner'), 'push: runner told when the customer cancels', r.error)
ok(!sent.some(b => b.user_id === C), 'push: the customer isn’t told about their own cancel')

// ── No settings → silently off ──
await db.exec('delete from private.settings')
await clearCalls()
r = await as(C, `select * from create_order('food', 'Kenkey', 'Valco Hall', $1, $2, 5)`, drop)
ok(!r.error && (await calls()).length === 0, 'push: missing settings skip push without breaking orders', r.error)

r = await as(C, 'select * from private.settings')
ok(!!r.error, 'private settings are not readable from the apps', r.error)

process.exit(done() ? 1 : 0)
