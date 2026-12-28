-- ════════════════════════════════════════════════════════════════════════════
-- RunIt · Migration 3 · Order details, Pickup & drop, places, live tracking
--
--   • orders.details     — per-category answers (pages, cylinder size, …)
--   • 'parcel' category  — "Pickup & drop": move something from A to B
--   • campus_places      — named spots on each campus (halls, joints, gates),
--                          searched first by the map picker
--   • saved_places       — a customer's own spots (Home, Hall, …)
--   • live tracking      — a customer can read their runner's position while
--                          the delivery is in progress (Realtime)
-- ════════════════════════════════════════════════════════════════════════════

-- ── Pickup & drop ───────────────────────────────────────────────────────────
-- (Not used elsewhere in this file: a new enum value can't be used in the
-- transaction that adds it. Functions compare against it at run time.)
alter type public.order_category add value if not exists 'parcel' before 'other';

-- ── Per-category details ────────────────────────────────────────────────────
alter table public.orders
  add column details jsonb not null default '{}'::jsonb,
  add constraint orders_details_object check (jsonb_typeof(details) = 'object'),
  add constraint orders_details_size   check (octet_length(details::text) <= 4000);

-- create_order gains p_details. Drop the old signature so calls stay unambiguous.
drop function if exists public.create_order(
  public.order_category, text, text, double precision, double precision,
  numeric, text, text, double precision, double precision);

create function public.create_order(
  p_category       public.order_category,
  p_description    text,
  p_dropoff_label  text,
  p_dropoff_lat    double precision,
  p_dropoff_lng    double precision,
  p_item_budget    numeric default 0,
  p_dropoff_note   text default null,
  p_pickup_name    text default null,
  p_pickup_lat     double precision default null,
  p_pickup_lng     double precision default null,
  p_details        jsonb default '{}'::jsonb
)
returns public.orders
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  q record;
  v_order public.orders;
  v_budget numeric := coalesce(p_item_budget, 0);
  v_details jsonb := coalesce(p_details, '{}'::jsonb);
begin
  if uid is null then
    raise exception 'Not signed in' using errcode = '42501';
  end if;

  if jsonb_typeof(v_details) <> 'object' then
    raise exception 'Order details are not valid' using errcode = '22023';
  end if;

  -- Pickup & drop: there must be a place to collect from, and nothing to buy.
  if p_category::text = 'parcel' then
    if p_pickup_lat is null or p_pickup_lng is null then
      raise exception 'Pin where the runner should collect the item' using errcode = '22023';
    end if;
    if nullif(btrim(coalesce(p_pickup_name, '')), '') is null then
      raise exception 'Say where the runner should collect the item' using errcode = '22023';
    end if;
    v_budget := 0;
  end if;

  select * into q from public.quote_order(p_dropoff_lat, p_dropoff_lng, p_pickup_lat, p_pickup_lng);

  if not q.is_open then
    raise exception 'RunIt % is closed right now. Orders open % – %.',
      q.campus_code, to_char(q.opens_at, 'HH24:MI'), to_char(q.closes_at, 'HH24:MI')
      using errcode = '22023';
  end if;

  if v_budget > q.item_cap then
    raise exception 'Item budget is above your limit of GH₵%. It goes up as you complete orders.',
      to_char(q.item_cap, 'FM999990.00') using errcode = '22023';
  end if;

  if (select count(*) from public.orders
      where customer_id = uid and status in ('pending', 'accepted', 'on_the_way', 'arrived')) >= 2 then
    raise exception 'You already have 2 orders in progress' using errcode = '22023';
  end if;

  insert into public.orders (
    campus_id, customer_id, category, description, details,
    pickup_name, pickup_lat, pickup_lng,
    dropoff_label, dropoff_note, dropoff_lat, dropoff_lng,
    distance_m, item_budget, suggested_fee
  ) values (
    q.campus_id, uid, p_category, btrim(p_description), v_details,
    nullif(btrim(p_pickup_name), ''), p_pickup_lat, p_pickup_lng,
    btrim(p_dropoff_label), nullif(btrim(p_dropoff_note), ''), p_dropoff_lat, p_dropoff_lng,
    q.distance_m, v_budget, q.suggested_fee
  ) returning * into v_order;

  perform public.log_order_event(v_order.id, 'created');
  perform public.dispatch_wave(v_order.id);

  select * into v_order from public.orders where id = v_order.id;
  return v_order;
end;
$$;

revoke execute on function public.create_order(
  public.order_category, text, text, double precision, double precision,
  numeric, text, text, double precision, double precision, jsonb) from public, anon;
grant execute on function public.create_order(
  public.order_category, text, text, double precision, double precision,
  numeric, text, text, double precision, double precision, jsonb) to authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- CAMPUS PLACES (curated by campus admins; searched by the map picker)
-- ════════════════════════════════════════════════════════════════════════════
create type public.place_kind as enum
  ('hall', 'hostel', 'faculty', 'food', 'shop', 'print', 'pharmacy', 'gas',
   'landmark', 'gate', 'other');

create table public.campus_places (
  id          uuid primary key default gen_random_uuid(),
  campus_id   uuid not null references public.campuses (id) on delete cascade,
  name        text not null check (char_length(btrim(name)) between 2 and 120),
  kind        public.place_kind not null default 'other',
  aliases     text[] not null default '{}',          -- "Casford", "Casely"
  lat         double precision not null check (lat between -90 and 90),
  lng         double precision not null check (lng between -180 and 180),
  is_active   boolean not null default true,
  created_by  uuid references public.profiles (id) on delete set null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create index campus_places_campus_idx on public.campus_places (campus_id) where is_active;
create unique index campus_places_unique_name on public.campus_places (campus_id, lower(name));

create trigger campus_places_touch before update on public.campus_places
  for each row execute function public.touch_updated_at();

-- Escape LIKE wildcards in user input.
create function public.like_escape(p text)
returns text
language sql
immutable
set search_path = ''
as $$
  select replace(replace(replace(coalesce(p, ''), '\', '\\'), '%', '\%'), '_', '\_');
$$;

-- Places matching a search, best first: name starts with it, a word in the
-- name starts with it, it appears anywhere, an alias matches. Ties → nearest.
create function public.search_places(
  p_campus_id uuid,
  p_query     text,
  p_lat       double precision default null,
  p_lng       double precision default null,
  p_limit     integer default 8
)
returns table (id uuid, name text, kind public.place_kind,
               lat double precision, lng double precision, distance_m integer)
language sql
stable
set search_path = ''
as $$
  with q as (select public.like_escape(lower(btrim(p_query))) as s)
  select p.id, p.name, p.kind, p.lat, p.lng,
         case when p_lat is null or p_lng is null then null
              else public.distance_m(p_lat, p_lng, p.lat, p.lng) end
  from public.campus_places p, q
  where p.campus_id = p_campus_id
    and p.is_active
    and char_length(q.s) >= 1
    and (lower(p.name) like '%' || q.s || '%'
         or exists (select 1 from unnest(p.aliases) a where lower(a) like '%' || q.s || '%'))
  order by
    case
      when lower(p.name) like q.s || '%'        then 0
      when lower(p.name) like '% ' || q.s || '%' then 1
      when lower(p.name) like '%' || q.s || '%'  then 2
      else 3
    end,
    case when p_lat is null or p_lng is null then 0
         else public.distance_m(p_lat, p_lng, p.lat, p.lng) end,
    p.name
  limit greatest(1, least(coalesce(p_limit, 8), 25));
$$;

-- The closest named place to a point (for the "Near …" label under the pin).
create function public.nearest_place(
  p_lat   double precision,
  p_lng   double precision,
  p_max_m integer default 150
)
returns table (id uuid, name text, kind public.place_kind,
               lat double precision, lng double precision, distance_m integer)
language sql
stable
set search_path = ''
as $$
  select * from (
    select p.id, p.name, p.kind, p.lat, p.lng,
           public.distance_m(p_lat, p_lng, p.lat, p.lng) as d
    from public.campus_places p
    where p.is_active
      -- cheap box first (~0.01° ≈ 1.1 km), exact distance after
      and p.lat between p_lat - 0.01 and p_lat + 0.01
      and p.lng between p_lng - 0.01 and p_lng + 0.01
  ) x
  where x.d <= coalesce(p_max_m, 150)
  order by x.d
  limit 1;
$$;

alter table public.campus_places enable row level security;

create policy "places: signed-in users read active"
  on public.campus_places for select to authenticated
  using (is_active or public.is_campus_admin(campus_id));

create policy "places: campus admins insert"
  on public.campus_places for insert to authenticated
  with check (public.is_campus_admin(campus_id));

create policy "places: campus admins update"
  on public.campus_places for update to authenticated
  using (public.is_campus_admin(campus_id))
  with check (public.is_campus_admin(campus_id));

create policy "places: campus admins delete"
  on public.campus_places for delete to authenticated
  using (public.is_campus_admin(campus_id));

revoke all on public.campus_places from anon, authenticated;
grant select, insert, update, delete on public.campus_places to authenticated;

revoke execute on function public.search_places(uuid, text, double precision, double precision, integer) from public, anon;
grant  execute on function public.search_places(uuid, text, double precision, double precision, integer) to authenticated;
revoke execute on function public.nearest_place(double precision, double precision, integer) from public, anon;
grant  execute on function public.nearest_place(double precision, double precision, integer) to authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- SAVED PLACES (a customer's own shortcuts)
-- ════════════════════════════════════════════════════════════════════════════
create table public.saved_places (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  label       text not null check (char_length(btrim(label)) between 1 and 40),  -- "Home", "Hall"
  name        text check (char_length(name) <= 120),        -- "Valco Hall, Block B"
  note        text check (char_length(note) <= 200),        -- "Room 214, 2nd floor"
  icon        text not null default 'star'
              check (icon in ('home', 'hall', 'work', 'star', 'heart', 'food')),
  lat         double precision not null check (lat between -90 and 90),
  lng         double precision not null check (lng between -180 and 180),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create unique index saved_places_label_per_user on public.saved_places (user_id, lower(label));

create trigger saved_places_touch before update on public.saved_places
  for each row execute function public.touch_updated_at();

-- Keep it a short list.
create function public.saved_places_limit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select count(*) from public.saved_places where user_id = new.user_id) >= 12 then
    raise exception 'You can save up to 12 places' using errcode = '22023';
  end if;
  return new;
end;
$$;

create trigger saved_places_limit before insert on public.saved_places
  for each row execute function public.saved_places_limit();

alter table public.saved_places enable row level security;

create policy "saved places: own rows"
  on public.saved_places for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

revoke all on public.saved_places from anon, authenticated;
grant select, delete on public.saved_places to authenticated;
grant insert (label, name, note, icon, lat, lng) on public.saved_places to authenticated;
grant update (label, name, note, icon, lat, lng) on public.saved_places to authenticated;
revoke execute on function public.saved_places_limit() from public, anon, authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- LIVE TRACKING
-- The runner app reports often while a delivery is in progress; the customer
-- on that delivery may read the runner's position (and only then).
-- ════════════════════════════════════════════════════════════════════════════
alter table public.runner_locations
  add column heading double precision check (heading >= 0 and heading < 360),
  add column speed   double precision check (speed >= 0);

drop function if exists public.update_my_location(double precision, double precision);

create function public.update_my_location(
  p_lat     double precision,
  p_lng     double precision,
  p_heading double precision default null,
  p_speed   double precision default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from public.runner_profiles where id = auth.uid() and status = 'active') then
    raise exception 'Not an active runner' using errcode = '42501';
  end if;
  insert into public.runner_locations (runner_id, lat, lng, heading, speed, updated_at)
  values (auth.uid(), p_lat, p_lng,
          case when p_heading >= 0 and p_heading < 360 then p_heading end,
          case when p_speed >= 0 then p_speed end,
          now())
  on conflict (runner_id) do update
    set lat = excluded.lat, lng = excluded.lng,
        heading = excluded.heading, speed = excluded.speed, updated_at = now();
end;
$$;

revoke execute on function public.update_my_location(double precision, double precision, double precision, double precision) from public, anon;
grant  execute on function public.update_my_location(double precision, double precision, double precision, double precision) to authenticated;

-- Is this runner on one of my deliveries right now?
create function public.is_my_active_runner(p_runner_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.orders
                 where runner_id = p_runner_id
                   and customer_id = (select auth.uid())
                   and status in ('accepted', 'on_the_way', 'arrived'));
$$;

revoke execute on function public.is_my_active_runner(uuid) from public, anon;
grant  execute on function public.is_my_active_runner(uuid) to authenticated;

create policy "locations: customer reads their runner during a delivery"
  on public.runner_locations for select to authenticated
  using (public.is_my_active_runner(runner_id));

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables
                     where pubname = 'supabase_realtime' and schemaname = 'public'
                       and tablename = 'runner_locations') then
    alter publication supabase_realtime add table public.runner_locations;
  end if;
end;
$$;
