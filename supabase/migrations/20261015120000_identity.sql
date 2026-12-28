-- ════════════════════════════════════════════════════════════════════════════
-- RunIt · Migration 1 · Identity layer
--
-- campuses ─┬─ profiles (1 per auth user)
--           ├─ runner_profiles (runner application / status, 1 per runner)
--           ├─ admin_roles (campus admins; NULL campus = super admin)
--           └─ campus_waitlist (demand from campuses we're not on yet)
--
-- Roles are capabilities, not a single column:
--   everyone signed in      → can order (customer)
--   has a runner_profiles row, status 'active' → can run
--   has an admin_roles row  → can administer that campus (or all, if NULL)
--
-- Security model: RLS on every table; clients can only write what the column
-- grants and policies below allow. Anything sensitive goes through
-- SECURITY DEFINER functions that check permissions themselves.
-- ════════════════════════════════════════════════════════════════════════════

create extension if not exists postgis with schema extensions;

-- ── Enums ───────────────────────────────────────────────────────────────────
create type public.campus_status as enum ('coming_soon', 'live', 'paused');
create type public.runner_status as enum ('pending', 'active', 'suspended', 'rejected');
create type public.delivery_method as enum ('walking', 'bicycle', 'motorbike', 'car');

-- ── Shared trigger: keep updated_at fresh ───────────────────────────────────
create function public.touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- ════════════════════════════════════════════════════════════════════════════
-- CAMPUSES
-- ════════════════════════════════════════════════════════════════════════════
create table public.campuses (
  id                 uuid primary key default gen_random_uuid(),
  code               text not null unique check (code ~ '^[A-Z0-9]{2,12}$'),
  name               text not null check (char_length(name) between 2 and 120),
  city               text not null,
  status             public.campus_status not null default 'coming_soon',
  -- Delivery area. Covers hostels around campus, not just the campus walls.
  boundary           extensions.geometry(MultiPolygon, 4326),
  center_lat         double precision not null check (center_lat between -90 and 90),
  center_lng         double precision not null check (center_lng between -180 and 180),
  default_zoom       real not null default 15,
  -- Per-campus economics.
  base_fee           numeric(10, 2) not null default 5.00 check (base_fee >= 0),
  per_km_fee         numeric(10, 2) not null default 2.00 check (per_km_fee >= 0),
  commission_rate    numeric(5, 4)  not null default 0.20 check (commission_rate between 0 and 1),
  runner_debt_limit  numeric(10, 2) not null default 50.00 check (runner_debt_limit >= 0),
  opens_at           time not null default '07:00',
  closes_at          time not null default '22:00',
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now()
);

create index campuses_boundary_gix on public.campuses using gist (boundary);

create trigger campuses_touch before update on public.campuses
  for each row execute function public.touch_updated_at();

-- ════════════════════════════════════════════════════════════════════════════
-- PROFILES (one per auth user, created automatically on sign-up)
-- ════════════════════════════════════════════════════════════════════════════
create table public.profiles (
  id          uuid primary key references auth.users (id) on delete cascade,
  full_name   text not null default '' check (char_length(full_name) <= 80),
  phone       text check (phone ~ '^\+?[0-9]{9,15}$'),
  avatar_url  text check (avatar_url is null or avatar_url ~ '^https://'),
  campus_id   uuid references public.campuses (id) on delete set null,
  signup_app  text check (signup_app in ('user', 'runner')),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create index profiles_campus_idx on public.profiles (campus_id);

create trigger profiles_touch before update on public.profiles
  for each row execute function public.touch_updated_at();

-- ════════════════════════════════════════════════════════════════════════════
-- ADMIN ROLES
-- ════════════════════════════════════════════════════════════════════════════
create table public.admin_roles (
  id          bigint generated always as identity primary key,
  user_id     uuid not null references public.profiles (id) on delete cascade,
  campus_id   uuid references public.campuses (id) on delete cascade, -- NULL = super admin
  created_at  timestamptz not null default now(),
  unique nulls not distinct (user_id, campus_id)
);

create index admin_roles_user_idx on public.admin_roles (user_id);

-- ════════════════════════════════════════════════════════════════════════════
-- RUNNER PROFILES (the runner application + live status)
-- ════════════════════════════════════════════════════════════════════════════
create table public.runner_profiles (
  id                uuid primary key references public.profiles (id) on delete cascade,
  campus_id         uuid not null references public.campuses (id),
  status            public.runner_status not null default 'pending',
  delivery_method   public.delivery_method not null default 'walking',
  momo_number       text not null check (momo_number ~ '^\+?[0-9]{9,15}$'),
  momo_name         text check (char_length(momo_name) <= 80),
  student_id        text check (char_length(student_id) <= 40),
  is_online         boolean not null default false,
  deliveries_count  integer not null default 0 check (deliveries_count >= 0),
  rating            numeric(3, 2) check (rating between 0 and 5),
  reviewed_by       uuid references public.profiles (id) on delete set null,
  reviewed_at       timestamptz,
  rejection_reason  text check (char_length(rejection_reason) <= 300),
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  -- Only approved runners can be online.
  constraint online_requires_active check (not is_online or status = 'active')
);

create index runner_profiles_campus_status_idx
  on public.runner_profiles (campus_id, status);
create index runner_profiles_online_idx
  on public.runner_profiles (campus_id) where is_online;

create trigger runner_profiles_touch before update on public.runner_profiles
  for each row execute function public.touch_updated_at();

-- ════════════════════════════════════════════════════════════════════════════
-- CAMPUS WAITLIST
-- ════════════════════════════════════════════════════════════════════════════
create table public.campus_waitlist (
  id           bigint generated always as identity primary key,
  user_id      uuid not null references public.profiles (id) on delete cascade,
  campus_id    uuid references public.campuses (id) on delete cascade, -- a 'coming_soon' campus, if known
  school_name  text check (char_length(school_name) between 2 and 120),
  lat          double precision check (lat between -90 and 90),
  lng          double precision check (lng between -180 and 180),
  created_at   timestamptz not null default now(),
  check (campus_id is not null or school_name is not null)
);

create unique index campus_waitlist_user_campus_uniq
  on public.campus_waitlist (user_id, campus_id) where campus_id is not null;

-- ════════════════════════════════════════════════════════════════════════════
-- PERMISSION HELPERS
-- SECURITY DEFINER so policies can call them without recursive RLS.
-- ════════════════════════════════════════════════════════════════════════════
create function public.is_super_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.admin_roles
    where user_id = (select auth.uid()) and campus_id is null
  );
$$;

create function public.is_campus_admin(p_campus_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.admin_roles
    where user_id = (select auth.uid())
      and (campus_id is null or campus_id = p_campus_id)
  );
$$;

-- Live (or coming-soon) campus whose delivery area contains a point.
create function public.campus_at(p_lat double precision, p_lng double precision)
returns table (id uuid, code text, name text, status public.campus_status)
language sql
stable
set search_path = ''
as $$
  select c.id, c.code, c.name, c.status
  from public.campuses c
  where c.status <> 'paused'
    and c.boundary is not null
    and extensions.st_covers(
          c.boundary,
          extensions.st_setsrid(extensions.st_makepoint(p_lng, p_lat), 4326)
        )
  order by (c.status = 'live') desc
  limit 1;
$$;

-- ════════════════════════════════════════════════════════════════════════════
-- NEW USER → PROFILE
-- Reads sign-up metadata: full_name (email sign-up) or name (Google/Apple),
-- avatar_url / picture, and app ('user' | 'runner').
-- ════════════════════════════════════════════════════════════════════════════
create function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  meta jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  avatar text := coalesce(meta ->> 'avatar_url', meta ->> 'picture');
begin
  insert into public.profiles (id, full_name, avatar_url, signup_app)
  values (
    new.id,
    left(coalesce(
      nullif(btrim(meta ->> 'full_name'), ''),
      nullif(btrim(meta ->> 'name'), ''),
      split_part(coalesce(new.email, ''), '@', 1)
    ), 80),
    case when avatar ~ '^https://' then avatar end,
    case when meta ->> 'app' in ('user', 'runner') then meta ->> 'app' end
  );
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ════════════════════════════════════════════════════════════════════════════
-- RUNNER RPCs
-- ════════════════════════════════════════════════════════════════════════════

-- Apply (or re-apply after a rejection) to run on a campus.
create function public.submit_runner_application(
  p_campus_id        uuid,
  p_delivery_method  public.delivery_method,
  p_momo_number      text,
  p_momo_name        text default null,
  p_student_id       text default null,
  p_phone            text default null
)
returns public.runner_profiles
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  existing public.runner_profiles;
  result public.runner_profiles;
begin
  if uid is null then
    raise exception 'Not signed in' using errcode = '42501';
  end if;

  if not exists (
    select 1 from public.campuses
    where id = p_campus_id and status in ('live', 'coming_soon')
  ) then
    raise exception 'That campus is not accepting runners' using errcode = '22023';
  end if;

  select * into existing from public.runner_profiles where id = uid;
  if found and existing.status in ('active', 'suspended') then
    raise exception 'You already have a runner account' using errcode = '23505';
  end if;

  insert into public.runner_profiles
    (id, campus_id, status, delivery_method, momo_number, momo_name, student_id)
  values
    (uid, p_campus_id, 'pending', p_delivery_method, btrim(p_momo_number),
     nullif(btrim(p_momo_name), ''), nullif(btrim(p_student_id), ''))
  on conflict (id) do update set
    campus_id        = excluded.campus_id,
    status           = 'pending',
    delivery_method  = excluded.delivery_method,
    momo_number      = excluded.momo_number,
    momo_name        = excluded.momo_name,
    student_id       = excluded.student_id,
    rejection_reason = null,
    reviewed_by      = null,
    reviewed_at      = null
  returning * into result;

  update public.profiles
  set campus_id = p_campus_id,
      phone = coalesce(nullif(btrim(p_phone), ''), phone)
  where id = uid;

  return result;
end;
$$;

-- Go online / offline. Only active runners can go online.
-- (The commission-debt limit check is added with the payments migration.)
create function public.set_runner_online(p_online boolean)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  current_status public.runner_status;
begin
  select status into current_status from public.runner_profiles where id = uid;
  if not found then
    raise exception 'No runner account' using errcode = '42501';
  end if;
  if p_online and current_status <> 'active' then
    raise exception 'Your runner account is %', current_status using errcode = '42501';
  end if;

  update public.runner_profiles set is_online = p_online where id = uid;
  return p_online;
end;
$$;

-- Admin: approve / suspend / reject a runner on a campus they manage.
create function public.review_runner(
  p_runner_id  uuid,
  p_status     public.runner_status,
  p_reason     text default null
)
returns public.runner_profiles
language plpgsql
security definer
set search_path = ''
as $$
declare
  target public.runner_profiles;
begin
  select * into target from public.runner_profiles where id = p_runner_id;
  if not found then
    raise exception 'Runner not found' using errcode = 'P0002';
  end if;
  if not public.is_campus_admin(target.campus_id) then
    raise exception 'Not allowed' using errcode = '42501';
  end if;

  update public.runner_profiles
  set status = p_status,
      is_online = case when p_status = 'active' then is_online else false end,
      rejection_reason = case when p_status = 'rejected' then nullif(btrim(p_reason), '') end,
      reviewed_by = auth.uid(),
      reviewed_at = now()
  where id = p_runner_id
  returning * into target;

  return target;
end;
$$;

-- ════════════════════════════════════════════════════════════════════════════
-- ROW LEVEL SECURITY
-- ════════════════════════════════════════════════════════════════════════════
alter table public.campuses        enable row level security;
alter table public.profiles        enable row level security;
alter table public.admin_roles     enable row level security;
alter table public.runner_profiles enable row level security;
alter table public.campus_waitlist enable row level security;

-- Campuses: public catalogue. Admins edit their own; super admins add/remove.
create policy "campuses: anyone can read"
  on public.campuses for select
  to anon, authenticated
  using (true);

create policy "campuses: campus admins update"
  on public.campuses for update
  to authenticated
  using (public.is_campus_admin(id))
  with check (public.is_campus_admin(id));

create policy "campuses: super admins insert"
  on public.campuses for insert
  to authenticated
  with check (public.is_super_admin());

create policy "campuses: super admins delete"
  on public.campuses for delete
  to authenticated
  using (public.is_super_admin());

-- Profiles: read your own; admins read people on their campus.
create policy "profiles: read own"
  on public.profiles for select
  to authenticated
  using (id = (select auth.uid()));

create policy "profiles: admins read their campus"
  on public.profiles for select
  to authenticated
  using (
    public.is_super_admin()
    or (campus_id is not null and public.is_campus_admin(campus_id))
  );

-- Update own profile. Home campus must be a live campus (or cleared).
-- Which columns can change is limited by the column grants further down.
create policy "profiles: update own"
  on public.profiles for update
  to authenticated
  using (id = (select auth.uid()))
  with check (
    id = (select auth.uid())
    and (
      campus_id is null
      or exists (
        select 1 from public.campuses c
        where c.id = campus_id and c.status = 'live'
      )
    )
  );

-- Admin roles: see your own; super admins see all.
create policy "admin_roles: read own"
  on public.admin_roles for select
  to authenticated
  using (user_id = (select auth.uid()) or public.is_super_admin());

-- Runner profiles: read your own; campus admins read their campus.
-- All writes go through the RPCs above.
create policy "runner_profiles: read own"
  on public.runner_profiles for select
  to authenticated
  using (id = (select auth.uid()));

create policy "runner_profiles: admins read their campus"
  on public.runner_profiles for select
  to authenticated
  using (public.is_campus_admin(campus_id));

-- Waitlist: add and read your own; admins read all.
create policy "waitlist: insert own"
  on public.campus_waitlist for insert
  to authenticated
  with check (user_id = (select auth.uid()));

create policy "waitlist: read own or admin"
  on public.campus_waitlist for select
  to authenticated
  using (user_id = (select auth.uid()) or public.is_super_admin());

-- ════════════════════════════════════════════════════════════════════════════
-- GRANTS
-- Supabase grants everything to anon/authenticated by default; narrow it.
-- ════════════════════════════════════════════════════════════════════════════
revoke all on public.campuses        from anon, authenticated;
revoke all on public.profiles        from anon, authenticated;
revoke all on public.admin_roles     from anon, authenticated;
revoke all on public.runner_profiles from anon, authenticated;
revoke all on public.campus_waitlist from anon, authenticated;

grant select on public.campuses to anon, authenticated;
grant insert, update, delete on public.campuses to authenticated; -- RLS: admins only

grant select on public.profiles to authenticated;
grant update (full_name, phone, avatar_url, campus_id) on public.profiles to authenticated;

grant select on public.admin_roles     to authenticated;
grant select on public.runner_profiles to authenticated;
grant select, insert on public.campus_waitlist to authenticated;

revoke execute on function public.is_super_admin()                 from public, anon;
revoke execute on function public.is_campus_admin(uuid)            from public, anon;
revoke execute on function public.handle_new_user()                from public, anon, authenticated;
revoke execute on function public.submit_runner_application(uuid, public.delivery_method, text, text, text, text) from public, anon;
revoke execute on function public.set_runner_online(boolean)       from public, anon;
revoke execute on function public.review_runner(uuid, public.runner_status, text) from public, anon;

grant execute on function public.is_super_admin()                  to authenticated;
grant execute on function public.is_campus_admin(uuid)             to authenticated;
grant execute on function public.campus_at(double precision, double precision) to anon, authenticated;
grant execute on function public.submit_runner_application(uuid, public.delivery_method, text, text, text, text) to authenticated;
grant execute on function public.set_runner_online(boolean)        to authenticated;
grant execute on function public.review_runner(uuid, public.runner_status, text) to authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- SEED: University of Cape Coast
-- Boundary is a deliberately generous rectangle around the campus and the
-- hostel areas next to it (Amamoma, Kwaprow, Apewosika, Ayensu). Redraw it
-- precisely from the admin dashboard later.
-- ════════════════════════════════════════════════════════════════════════════
insert into public.campuses (code, name, city, status, boundary, center_lat, center_lng, default_zoom)
values (
  'UCC',
  'University of Cape Coast',
  'Cape Coast',
  'live',
  extensions.st_geomfromtext(
    'MULTIPOLYGON(((-1.3140 5.0940, -1.2680 5.0940, -1.2680 5.1340, -1.3140 5.1340, -1.3140 5.0940)))',
    4326
  ),
  5.115788,
  -1.290810,
  15
)
on conflict (code) do nothing;

-- ════════════════════════════════════════════════════════════════════════════
-- REALTIME: runners see approval the moment it happens (RLS still applies).
-- ════════════════════════════════════════════════════════════════════════════
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.runner_profiles;
  end if;
end;
$$;
