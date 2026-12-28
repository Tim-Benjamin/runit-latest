import { PGlite } from '@electric-sql/pglite'
import { postgis } from '@electric-sql/pglite-postgis'
import { readFileSync } from 'node:fs'

// Runs the migration in an in-memory Postgres (PGlite + PostGIS) that mimics
// Supabase's auth schema and roles, then checks the security rules.
const migration = readFileSync(new URL('../migrations/20261015120000_identity.sql', import.meta.url), 'utf8')
const db = await PGlite.create({ extensions: { postgis } })

// ── Minimal Supabase look-alike ──
await db.exec(`
  create role anon nologin; create role authenticated nologin;
  create schema extensions; create schema auth;
  grant usage on schema public, extensions, auth to anon, authenticated;
  create table auth.users (id uuid primary key default gen_random_uuid(), email text, raw_user_meta_data jsonb);
  create function auth.uid() returns uuid language sql stable as $$
    select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
  grant execute on function auth.uid() to anon, authenticated;
  alter default privileges in schema public grant all on tables to anon, authenticated;
  alter default privileges in schema public grant all on functions to anon, authenticated;
  alter default privileges in schema public grant all on sequences to anon, authenticated;
  create publication supabase_realtime;
`)
await db.exec(migration)
console.log('✓ migration applied')

let pass = 0, fail = 0
const ok = (cond, name, extra = '') => { cond ? pass++ : fail++; console.log(`${cond ? '✓' : '✗'} ${name}${extra ? '  → ' + extra : ''}`) }
async function as(uid, sql, params = []) {
  await db.exec('reset role; select set_config(\'request.jwt.claim.sub\', \'\', false);')
  if (uid === 'anon') await db.exec('set role anon')
  else if (uid) await db.exec(`select set_config('request.jwt.claim.sub', '${uid}', false); set role authenticated;`)
  try { return { rows: (await db.query(sql, params)).rows } }
  catch (e) { return { error: e.message } }
  finally { await db.exec('reset role') }
}

// Users
const ins = async (email, meta) => (await db.query(
  'insert into auth.users (email, raw_user_meta_data) values ($1, $2) returning id', [email, meta])).rows[0].id
const A = await ins('ama@ucc.edu.gh', { full_name: '  Ama Mensah ', app: 'runner' })
const B = await ins('kofi@gmail.com', { name: 'Kofi Admin', picture: 'https://lh3.googleusercontent.com/x' })
const C = await ins('esi@ucc.edu.gh', { app: 'hacker' })
const ucc = (await db.query("select id from campuses where code='UCC'")).rows[0].id

let r = await db.query('select * from profiles order by full_name')
ok(r.rows.length === 3, 'trigger creates a profile per user')
const pa = r.rows.find(p => p.id === A), pb = r.rows.find(p => p.id === B), pc = r.rows.find(p => p.id === C)
ok(pa.full_name === 'Ama Mensah' && pa.signup_app === 'runner', 'email sign-up: name trimmed, app recorded', JSON.stringify([pa.full_name, pa.signup_app]))
ok(pb.full_name === 'Kofi Admin' && pb.avatar_url?.startsWith('https://'), 'Google sign-up: name + picture used')
ok(pc.full_name === 'esi' && pc.signup_app === null, 'no name → email prefix; unknown app ignored')

// Campus lookup
r = await as(A, 'select * from campus_at(5.108787, -1.300098)')
ok(r.rows?.[0]?.code === 'UCC', 'campus_at: Amamoma hostel is inside UCC')
r = await as(A, 'select * from campus_at(5.6037, -0.1870)')
ok(r.rows?.length === 0, 'campus_at: Accra is outside every campus')
r = await as('anon', 'select code from campuses')
ok(r.rows?.length === 1, 'anon can read campuses')

// Profiles
r = await as('anon', 'select * from profiles')
ok(!!r.error, 'anon cannot read profiles', r.error)
r = await as(A, 'select id from profiles')
ok(r.rows?.length === 1 && r.rows[0].id === A, 'user sees only own profile')
r = await as(A, 'update profiles set full_name = $1, campus_id = $2 where id = $3 returning full_name', ['Ama M.', ucc, A])
ok(r.rows?.length === 1, 'user updates own name + live campus', r.error)
r = await as(A, 'update profiles set full_name = $1 where id = $2 returning id', ['pwned', B])
ok(r.rows?.length === 0, "user cannot update someone else's profile")
r = await as(A, "update profiles set signup_app = 'user' where id = $1", [A])
ok(!!r.error, 'user cannot change non-editable columns', r.error)
r = await as(A, "insert into profiles (id) values (gen_random_uuid())")
ok(!!r.error, 'user cannot insert profiles', r.error)
await db.exec(`insert into campuses (code, name, city, status, center_lat, center_lng) values ('KNUST','KNUST','Kumasi','coming_soon',6.67,-1.57)`)
const knust = (await db.query("select id from campuses where code='KNUST'")).rows[0].id
r = await as(A, 'update profiles set campus_id = $1 where id = $2', [knust, A])
ok(!!r.error, 'cannot set home campus to a coming-soon campus', r.error)

// Runner flow
r = await as(A, "update runner_profiles set status='active'")
ok(!!r.error, 'runner cannot write runner_profiles directly', r.error)
r = await as(A, "select status from submit_runner_application($1, 'bicycle', '0241234567', 'Ama Mensah', 'PS/CSC/21/0001', '0241234567')", [ucc])
ok(r.rows?.[0]?.status === 'pending', 'runner application submitted (pending)', r.error)
r = await as(A, 'select set_runner_online(true)')
ok(!!r.error, 'pending runner cannot go online', r.error)
r = await as(A, "select * from review_runner($1, 'active')", [A])
ok(!!r.error, 'runner cannot approve themselves', r.error)

// Admin
await db.query('insert into admin_roles (user_id, campus_id) values ($1, $2)', [B, ucc])
r = await as(B, 'select id from runner_profiles')
ok(r.rows?.length === 1, 'campus admin sees runners on their campus')
r = await as(B, 'select id from profiles')
ok(r.rows?.length >= 2, 'campus admin sees profiles on their campus', `${r.rows?.length} rows`)
r = await as(B, "select status from review_runner($1, 'active')", [A])
ok(r.rows?.[0]?.status === 'active', 'campus admin approves runner', r.error)
r = await as(A, 'select set_runner_online(true) as on')
ok(r.rows?.[0]?.on === true, 'active runner goes online', r.error)
r = await as(B, "select status, is_online from review_runner($1, 'suspended')", [A])
ok(r.rows?.[0]?.is_online === false, 'suspending forces runner offline')
r = await as(B, 'update campuses set base_fee = 6 where id = $1 returning base_fee', [ucc])
ok(r.rows?.length === 1, 'campus admin edits own campus fees', r.error)
r = await as(B, 'update campuses set base_fee = 1 where id = $1 returning id', [knust])
ok(r.rows?.length === 0, 'campus admin cannot edit another campus')
r = await as(A, 'update campuses set base_fee = 0 returning id')
ok(r.rows?.length === 0, 'normal user cannot edit campuses')
r = await as(A, 'select * from admin_roles')
ok(r.rows?.length === 0, 'normal user sees no admin roles')
r = await as(A, "insert into admin_roles (user_id) values ($1)", [A])
ok(!!r.error, 'user cannot make themselves admin', r.error)

// Re-apply after rejection
r = await as(B, "select status from review_runner($1, 'rejected', 'Blurry ID')", [A])
r = await as(A, "select status, rejection_reason from submit_runner_application($1, 'walking', '0241234567')", [ucc])
ok(r.rows?.[0]?.status === 'pending' && r.rows[0].rejection_reason === null, 'rejected runner can re-apply', r.error)

// Waitlist
r = await as(C, "insert into campus_waitlist (user_id, campus_id) values ($1, $2) returning id", [C, knust])
ok(r.rows?.length === 1, 'user joins waitlist', r.error)
r = await as(C, "insert into campus_waitlist (user_id, school_name) values ($1, 'UG') returning id", [A])
ok(!!r.error, 'cannot add someone else to waitlist', r.error)

// Cascade
await db.query('delete from auth.users where id = $1', [C])
r = await db.query('select count(*)::int n from profiles where id = $1', [C])
ok(r.rows[0].n === 0, 'deleting auth user removes profile')

r = await db.query("select count(*)::int n from pg_publication_tables where pubname='supabase_realtime' and tablename='runner_profiles'")
ok(r.rows[0].n === 1, 'runner_profiles is published to Realtime')

console.log(`\n${pass} passed, ${fail} failed`)
process.exit(fail ? 1 : 0)
