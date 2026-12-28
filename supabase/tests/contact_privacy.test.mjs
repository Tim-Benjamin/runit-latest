import { createDb, checker, actor, addUser } from './harness.mjs'

const db = await createDb()
const as = actor(db)
const { ok, done } = checker()

await db.exec(`update campuses set opens_at = '00:00', closes_at = '23:59:59' where code = 'UCC'`)
const ucc = (await db.query("select id from campuses where code = 'UCC'")).rows[0].id
const C = await addUser(db, 'customer@ucc.edu.gh', { full_name: 'Ama Customer' })
const R = await addUser(db, 'runner@ucc.edu.gh', { full_name: 'Kofi Runner' })
const X = await addUser(db, 'other@ucc.edu.gh', { full_name: 'Dede Other' })
await db.query(`update profiles set campus_id = $1, phone = '0241111111'`, [ucc])
await db.query(`insert into runner_profiles (id, campus_id, status, momo_number, is_online)
                values ($1, $2, 'active', '0240000000', true)`, [R, ucc])

const place = async () =>
  (await as(C, `select * from create_order('food', 'Jollof', 'Valco Hall', 5.108787, -1.300098, 20)`)).rows[0]
const contact = async (uid, id) => (await as(uid, 'select * from order_contact($1)', [id])).rows

let o = await place()
await as(R, 'select * from accept_order($1)', [o.id])
for (const [status, cost] of [['accepted', 15], ['on_the_way', null], ['arrived', null]]) {
  const a = await contact(C, o.id), b = await contact(R, o.id)
  ok(a[0]?.phone === '0241111111' && b[0]?.phone === '0241111111', `${status}: both sides see the phone number`)
  await as(R, 'select * from advance_order($1, $2)', [o.id, cost])
}
const status = (await db.query('select status from orders where id = $1', [o.id])).rows[0].status
ok(status === 'delivered', 'order was delivered')
let a = await contact(C, o.id), b = await contact(R, o.id)
ok(a[0]?.full_name === 'Kofi Runner' && a[0].phone === null, 'delivered: customer sees the name, not the phone')
ok(b[0]?.full_name === 'Ama Customer' && b[0].phone === null, 'delivered: runner sees the name, not the phone')

o = await place()
await as(R, 'select * from accept_order($1)', [o.id])
await as(C, 'select cancel_order($1)', [o.id])
a = await contact(C, o.id); b = await contact(R, o.id)
ok(a[0]?.phone === null && b[0]?.phone === null, 'cancelled: phone numbers are hidden')
ok((await contact(X, o.id)).length === 0, 'strangers see nothing')
ok(!!(await as('anon', 'select * from order_contact($1)', [o.id])).error, 'signed-out callers are refused')

process.exit(done() ? 1 : 0)
