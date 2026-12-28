// Shared test setup: an in-memory Postgres (PGlite + PostGIS) that mimics
// Supabase's auth schema, roles and default grants, with our migrations applied.
import { PGlite } from '@electric-sql/pglite'
import { postgis } from '@electric-sql/pglite-postgis'
import { readFileSync, readdirSync } from 'node:fs'

export async function createDb({ upTo } = {}) {
  const db = await PGlite.create({ extensions: { postgis } })
  await db.exec(`
    create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls;
    create schema extensions; create schema auth;
    grant usage on schema public, extensions, auth to anon, authenticated, service_role;
    create table auth.users (id uuid primary key default gen_random_uuid(), email text, raw_user_meta_data jsonb);
    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
    grant execute on function auth.uid() to anon, authenticated;
    alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
    alter default privileges in schema public grant all on functions to anon, authenticated;
    alter default privileges in schema public grant all on sequences to anon, authenticated;
    create publication supabase_realtime;
  `)
  const dir = new URL('../migrations/', import.meta.url)
  for (const f of readdirSync(dir).filter(f => f.endsWith('.sql')).sort()) {
    if (upTo && f > upTo) break
    await db.exec(readFileSync(new URL(f, dir), 'utf8'))
  }
  return db
}

export function checker() {
  let pass = 0, fail = 0
  const ok = (cond, name, extra = '') => {
    cond ? pass++ : fail++
    console.log(`${cond ? '✓' : '✗'} ${name}${extra ? '  → ' + extra : ''}`)
  }
  const done = () => { console.log(`\n${pass} passed, ${fail} failed`); return fail }
  return { ok, done }
}

export function actor(db) {
  return async function as(uid, sql, params = []) {
    await db.exec(`reset role; select set_config('request.jwt.claim.sub', '', false);`)
    if (uid === 'anon') await db.exec('set role anon')
    else if (uid === 'service') await db.exec('set role service_role')
    else if (uid) await db.exec(`select set_config('request.jwt.claim.sub', '${uid}', false); set role authenticated;`)
    try { return { rows: (await db.query(sql, params)).rows } }
    catch (e) { return { error: e.message } }
    finally { await db.exec('reset role') }
  }
}

export async function addUser(db, email, meta = {}) {
  return (await db.query('insert into auth.users (email, raw_user_meta_data) values ($1, $2) returning id',
    [email, meta])).rows[0].id
}
