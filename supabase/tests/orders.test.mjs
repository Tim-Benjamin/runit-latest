import { createDb, checker, actor, addUser } from './harness.mjs'

const db = await createDb()
const as = actor(db)
const { ok, done } = checker()
console.log('✓ both migrations applied')

// ── World ──
// Open all day for tests; base 5, 2/km (defaults).
await db.exec(`update campuses set opens_at = '00:00', closes_at = '23:59:59' where code = 'UCC'`)
const ucc = (await db.query("select id from campuses where code = 'UCC'")).rows[0].id

const C = await addUser(db, 'customer@ucc.edu.gh', { full_name: 'Ama Customer' })
const D = await addUser(db, 'other@ucc.edu.gh', { full_name: 'Dede Other' })
const R = []
for (let i = 1; i <= 5; i++) R.push(await addUser(db, `r${i}@ucc.edu.gh`, { full_name: `Runner${i} Test` }))
await db.query(`update profiles set campus_id = $1, phone = '0241111111'`, [ucc])
for (const r of R) {
  await db.query(`insert into runner_profiles (id, campus_id, status, momo_number, is_online)
                  values ($1, $2, 'active', '0240000000', true)`, [r, ucc])
}
await db.query(`update runner_profiles set is_online = false where id = $1`, [R[4]]) // R5 offline

// Pickup: Science market-ish; dropoff: Amamoma hostel. Runners at increasing distances.
const pickup = [5.1170, -1.2930], drop = [5.108787, -1.300098]
const spots = [[5.1171, -1.2931], [5.1180, -1.2940], [5.1200, -1.2950], [5.1300, -1.2800], [5.1172, -1.2932]]
for (let i = 0; i < 5; i++) {
  await db.query(`insert into runner_locations (runner_id, lat, lng) values ($1, $2, $3)`, [R[i], ...spots[i]])
}

// ── Quote ──
let r = await as(C, 'select * from quote_order($1, $2, $3, $4)', [...drop, ...pickup])
const quote = r.rows?.[0]
ok(quote?.campus_code === 'UCC' && quote.distance_m > 900 && quote.distance_m < 1500,
  'quote: finds UCC and measures pickup → drop-off', `${quote?.distance_m} m`)
const expectedFee = Math.ceil((5 + 2 * quote.distance_m / 1000) * 2) / 2
ok(Number(quote.suggested_fee) === expectedFee, 'quote: fee = base + per-km, rounded up to 0.50', `GH₵${quote.suggested_fee}`)
ok(Number(quote.item_cap) === 50, 'quote: new customer item cap is GH₵50')
r = await as(C, 'select * from quote_order(5.6037, -0.1870)')
ok(!!r.error, 'quote: refuses drop-off outside every campus', r.error)

// ── Create ──
r = await as(C, `select * from create_order('food', 'Jollof + chicken from Auntie Esi', 'Amamoma, White Hostel Rm 12',
                 $1, $2, 80, null, 'Science Market', $3, $4)`, [...drop, ...pickup])
ok(!!r.error && r.error.includes('limit'), 'create: item budget above cap is refused', r.error)

r = await as(C, `select * from create_order('food', 'Jollof + chicken from Auntie Esi', 'Amamoma, White Hostel Rm 12',
                 $1, $2, 40, 'Call when outside', 'Science Market', $3, $4)`, [...drop, ...pickup])
const o1 = r.rows?.[0]
ok(o1?.status === 'pending' && o1.dispatch_wave === 1, 'create: order is pending and wave 1 rang', r.error)

r = await db.query(`select runner_id from order_offers where order_id = $1 and status = 'ringing' order by distance_m`, [o1.id])
const rung = r.rows.map(x => x.runner_id)
ok(rung.length === 3 && rung[0] === R[0] && rung[1] === R[1] && rung[2] === R[2],
  'dispatch: rings the 3 nearest online runners, nearest first')
ok(!rung.includes(R[4]), 'dispatch: offline runner is not rung')

r = await as(C, 'insert into orders (campus_id, customer_id, description, dropoff_label, dropoff_lat, dropoff_lng, suggested_fee) values ($1,$2,$3,$4,1,1,1)', [ucc, C, 'xxx', 'yy'])
ok(!!r.error, 'customers cannot insert orders directly', r.error)

// ── Visibility ──
r = await as(R[3], 'select id from orders where id = $1', [o1.id])
ok(r.rows?.length === 1, 'feed: an un-rung active runner on the campus can see the pending order')
r = await as(D, 'select id from orders where id = $1', [o1.id])
ok(r.rows?.length === 0, 'another customer cannot see the order')
r = await as(R[0], 'select status from order_offers where order_id = $1', [o1.id])
ok(r.rows?.length === 1 && r.rows[0].status === 'ringing', 'a rung runner sees only their own offer')
r = await as(R[0], "update orders set fee = 1 where id = $1", [o1.id])
ok(!!r.error, 'runners cannot update orders directly', r.error)

// ── Decline / waves ──
r = await as(R[0], 'select decline_offer($1)', [o1.id])
r = await db.query(`select count(*)::int n from order_offers where order_id = $1 and status = 'ringing'`, [o1.id])
ok(r.rows[0].n === 2, 'decline: no new wave while others are still ringing')

await db.query(`update order_offers set expires_at = now() - interval '1 second' where order_id = $1 and status = 'ringing'`, [o1.id])
await db.query('select dispatch_tick()')
r = await db.query(`select runner_id, status, wave from order_offers where order_id = $1 order by id`, [o1.id])
const byRunner = Object.fromEntries(r.rows.map(x => [x.runner_id, x]))
ok(byRunner[R[1]]?.status === 'missed' && byRunner[R[2]]?.status === 'missed', 'tick: unanswered rings become missed')
ok(byRunner[R[3]]?.status === 'ringing' && byRunner[R[3]]?.wave === 2, 'tick: wave 2 rings the next runner')

// ── Counter ──
r = await as(R[1], 'select * from counter_order($1, $2)', [o1.id, Number(o1.suggested_fee)])
ok(!!r.error, 'counter: must be above the suggested fee', r.error)
r = await as(R[1], 'select * from counter_order($1, $2)', [o1.id, Number(o1.suggested_fee) * 3])
ok(!!r.error, 'counter: capped at double the suggested fee', r.error)
const counterFee = Number(o1.suggested_fee) + 3
r = await as(R[1], 'select status, counter_fee from counter_order($1, $2)', [o1.id, counterFee])
ok(r.rows?.[0]?.status === 'countered', 'counter: valid counter-offer recorded', r.error)
r = await as(R[1], 'select * from counter_order($1, $2)', [o1.id, counterFee + 1])
ok(!!r.error, 'counter: only one counter-offer per runner', r.error)
r = await as(C, 'select * from order_counters($1)', [o1.id])
ok(r.rows?.length === 1 && r.rows[0].first_name === 'Runner2', 'customer sees the counter-offer with runner name')
r = await as(D, 'select * from order_counters($1)', [o1.id])
ok(r.rows?.length === 0, "others can't see counter-offers on someone else's order")

// ── Accept (R4 takes it at the suggested fee) ──
r = await as(R[3], 'select status, fee, runner_id from accept_order($1)', [o1.id])
ok(r.rows?.[0]?.status === 'accepted' && Number(r.rows[0].fee) === Number(o1.suggested_fee), 'accept: runner takes order at suggested fee', r.error)
r = await as(R[0], 'select * from accept_order($1)', [o1.id])
ok(!!r.error, 'accept: second runner is too late', r.error)
r = await as(C, 'select * from accept_counter($1, $2)', [o1.id, R[1]])
ok(!!r.error, 'counter can no longer be taken once a runner accepted', r.error)
r = await db.query(`select count(*)::int n from order_offers where order_id = $1 and status in ('ringing','countered')`, [o1.id])
ok(r.rows[0].n === 0, 'accept: all other offers are superseded')

r = await as(C, 'select * from order_contact($1)', [o1.id])
ok(r.rows?.[0]?.role === 'runner' && r.rows[0].full_name === 'Runner4 Test', 'customer gets the runner’s contact')
r = await as(R[3], 'select * from order_contact($1)', [o1.id])
ok(r.rows?.[0]?.role === 'customer' && r.rows[0].phone === '0241111111', 'runner gets the customer’s contact')
r = await as(R[0], 'select * from order_contact($1)', [o1.id])
ok(r.rows?.length === 0, 'outsiders get no contact details')

// ── Second order while R4 is busy ──
r = await as(C, `select * from create_order('groceries', 'Bread and eggs', 'Valco Hall', $1, $2, 10)`, drop)
const o2 = r.rows?.[0]
ok(o2?.status === 'pending', 'create: second order', r.error)
r = await db.query(`select runner_id from order_offers where order_id = $1`, [o2.id])
ok(!r.rows.some(x => x.runner_id === R[3]), 'dispatch: busy runner is not rung')
r = await as(R[3], 'select * from accept_order($1)', [o2.id])
ok(!!r.error && r.error.includes('current delivery'), 'busy runner cannot take a second order', r.error)
r = await as(C, `select * from create_order('gas', 'Refill 6kg', 'Valco Hall', $1, $2, 0)`, drop)
ok(!!r.error && r.error.includes('2 orders'), 'customer limited to 2 active orders', r.error)

// ── Delivery steps for order 1 ──
r = await as(R[3], 'select * from advance_order($1)', [o1.id])
ok(!!r.error, 'pickup requires the actual item cost', r.error)
r = await as(R[3], 'select * from advance_order($1, 200)', [o1.id])
ok(!!r.error, 'item cost far over budget is refused', r.error)
r = await as(R[3], 'select status, item_cost from advance_order($1, 42)', [o1.id])
ok(r.rows?.[0]?.status === 'on_the_way' && Number(r.rows[0].item_cost) === 42, 'picked up → on the way (small overage allowed)', r.error)
r = await as(C, 'select * from cancel_order($1)', [o1.id])
ok(!!r.error, 'customer cannot cancel once runner is on the way', r.error)
r = await as(R[3], 'select status from advance_order($1)', [o1.id])
ok(r.rows?.[0]?.status === 'arrived', 'arrived')
r = await as(R[0], 'select * from advance_order($1)', [o1.id])
ok(!!r.error, 'another runner cannot advance the order', r.error)
r = await as(R[3], 'select status, commission, fee from advance_order($1)', [o1.id])
const delivered = r.rows?.[0]
ok(delivered?.status === 'delivered' && Number(delivered.commission) === Math.round(Number(delivered.fee) * 0.2 * 100) / 100,
  'delivered: 20% commission recorded', `fee ${delivered?.fee}, commission ${delivered?.commission}`)
r = await db.query('select deliveries_count from runner_profiles where id = $1', [R[3]])
ok(r.rows[0].deliveries_count === 1, 'runner delivery count goes up')
r = await as(R[3], 'select * from advance_order($1)', [o1.id])
ok(!!r.error, 'cannot advance past delivered', r.error)
r = await as(C, 'select item_cap from quote_order($1, $2)', drop)
ok(Number(r.rows?.[0]?.item_cap) === 75, 'item cap grows after a completed order', `GH₵${r.rows?.[0]?.item_cap}`)
r = await as(C, 'select kind from order_events where order_id = $1 order by id', [o1.id])
ok(JSON.stringify(r.rows?.map(x => x.kind)) === JSON.stringify(['created','countered','accepted','on_the_way','arrived','delivered']),
  'timeline records every step', r.rows?.map(x => x.kind).join(' → '))

// ── Counter accepted by customer (order 2) ──
r = await as(R[0], 'select * from counter_order($1, $2)', [o2.id, Number(o2.suggested_fee) + 2])
ok(!r.error, 'runner 1 counters order 2', r.error)
r = await as(D, 'select * from accept_counter($1, $2)', [o2.id, R[0]])
ok(!!r.error, "someone else can't accept counters on your order", r.error)
r = await as(C, 'select status, fee, runner_id from accept_counter($1, $2)', [o2.id, R[0]])
ok(r.rows?.[0]?.status === 'accepted' && Number(r.rows[0].fee) === Number(o2.suggested_fee) + 2 && r.rows[0].runner_id === R[0],
  'customer accepts counter: runner assigned at counter price', r.error)

// ── Release puts it back in the pool, without ringing the same runner ──
r = await as(R[0], 'select runner_release_order($1, $2)', [o2.id, 'Bike puncture'])
ok(!r.error, 'runner gives the order back before pickup', r.error)
r = await db.query('select status, runner_id, fee from orders where id = $1', [o2.id])
ok(r.rows[0].status === 'pending' && r.rows[0].runner_id === null && r.rows[0].fee === null, 'released order is pending again')
r = await db.query(`select count(*)::int n from order_offers where order_id = $1 and runner_id = $2 and status = 'ringing'`, [o2.id, R[0]])
ok(r.rows[0].n === 0, 'releasing runner is not rung again')

// ── Cancel ──
r = await as(D, 'select * from cancel_order($1)', [o2.id])
ok(!!r.error, "others can't cancel your order", r.error)
r = await as(C, "select status from cancel_order($1, 'Changed my mind')", [o2.id])
ok(r.rows?.[0]?.status === 'cancelled', 'customer cancels a pending order', r.error)
r = await db.query(`select count(*)::int n from order_offers where order_id = $1 and status = 'ringing'`, [o2.id])
ok(r.rows[0].n === 0, 'cancel stops all ringing')

// ── Expiry via nudge (works without pg_cron) ──
r = await as(C, `select * from create_order('groceries', 'Bread and milk', 'Valco Hall', $1, $2, 20)`, drop)
const o3 = r.rows?.[0]
await db.query(`update orders set created_at = now() - interval '20 minutes' where id = $1`, [o3.id])
r = await as(C, 'select nudge_order($1) as s', [o3.id])
ok(r.rows?.[0]?.s === 'expired', 'nudge: stale order expires', r.error)
r = await as(D, 'select nudge_order($1)', [o3.id])
ok(!!r.error, "others can't nudge your order", r.error)

// ── Opening hours ──
await db.exec(`update campuses set opens_at = '00:00', closes_at = '00:00:01' where code = 'UCC'`)
r = await as(C, `select * from create_order('food', 'Late snack', 'Valco Hall', $1, $2, 0)`, drop)
ok(!!r.error && r.error.includes('closed'), 'orders refused outside opening hours', r.error)

// ── Internal functions are not callable from the apps ──
r = await as(C, 'select dispatch_tick()')
ok(!!r.error, 'apps cannot call dispatch_tick', r.error)
r = await as(R[0], 'select dispatch_wave($1)', [o3.id])
ok(!!r.error, 'apps cannot call dispatch_wave', r.error)

r = await db.query(`select tablename from pg_publication_tables where pubname = 'supabase_realtime' order by 1`)
ok(['order_events','order_offers','orders'].every(t => r.rows.some(x => x.tablename === t)), 'orders, offers and events are published to Realtime')

process.exit(done() ? 1 : 0)
