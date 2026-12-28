-- ════════════════════════════════════════════════════════════════════════════
-- RunIt · Migration 2 · Orders, dispatch and delivery
--
-- Flow
--   customer  create_order()  → status 'pending', suggested fee from distance
--   server    dispatch_wave() → rings the 3 nearest online runners (20 s each),
--                               then the next 3, … ; order is also in the feed
--   runner    accept_order() / counter_order() / decline_offer()
--   customer  accept_counter() (if a runner countered)
--   runner    advance_order(): accepted → on_the_way → arrived → delivered
--   either    cancel_order() / runner_release_order()
--   cron      dispatch_tick(): expires missed rings, starts next waves,
--                              expires orders nobody took
--
-- Clients never write these tables directly; every change goes through the
-- SECURITY DEFINER functions below, which check who is calling.
-- ════════════════════════════════════════════════════════════════════════════

-- ── Campus settings used by ordering ───────────────────────────────────────
alter table public.campuses
  add column item_cap_base  numeric(10, 2) not null default 50.00  check (item_cap_base >= 0),
  add column item_cap_step  numeric(10, 2) not null default 25.00  check (item_cap_step >= 0),
  add column item_cap_max   numeric(10, 2) not null default 400.00 check (item_cap_max >= 0),
  add column ring_seconds   integer not null default 20 check (ring_seconds between 5 and 120),
  add column ring_batch     integer not null default 3  check (ring_batch between 1 and 20),
  add column order_ttl_minutes integer not null default 15 check (order_ttl_minutes between 2 and 240);

-- ── Enums ───────────────────────────────────────────────────────────────────
create type public.order_status as enum
  ('pending', 'accepted', 'on_the_way', 'arrived', 'delivered', 'cancelled', 'expired');

create type public.order_category as enum
  ('food', 'prints', 'groceries', 'gas', 'pharmacy', 'other');

create type public.offer_status as enum
  ('ringing', 'accepted', 'declined', 'missed', 'countered', 'superseded');

-- ════════════════════════════════════════════════════════════════════════════
-- RUNNER LOCATIONS (latest position of each online runner)
-- Live tracking during a delivery uses Realtime broadcast (Milestone 5);
-- this table is the slower "where is everyone" snapshot used for dispatch.
-- ════════════════════════════════════════════════════════════════════════════
create table public.runner_locations (
  runner_id   uuid primary key references public.runner_profiles (id) on delete cascade,
  lat         double precision not null check (lat between -90 and 90),
  lng         double precision not null check (lng between -180 and 180),
  updated_at  timestamptz not null default now()
);

-- ════════════════════════════════════════════════════════════════════════════
-- ORDERS
-- ════════════════════════════════════════════════════════════════════════════
create table public.orders (
  id             uuid primary key default gen_random_uuid(),
  number         bigint generated always as identity unique,   -- shown as #1042
  campus_id      uuid not null references public.campuses (id),
  customer_id    uuid not null references public.profiles (id) on delete cascade,
  runner_id      uuid references public.runner_profiles (id) on delete set null,

  category       public.order_category not null default 'other',
  description    text not null check (char_length(description) between 3 and 600),

  pickup_name    text check (char_length(pickup_name) <= 120),   -- e.g. "Science Market"
  pickup_lat     double precision check (pickup_lat between -90 and 90),
  pickup_lng     double precision check (pickup_lng between -180 and 180),

  dropoff_label  text not null check (char_length(dropoff_label) between 2 and 120), -- "Valco Hall, Rm 214"
  dropoff_note   text check (char_length(dropoff_note) <= 300),
  dropoff_lat    double precision not null check (dropoff_lat between -90 and 90),
  dropoff_lng    double precision not null check (dropoff_lng between -180 and 180),

  distance_m     integer not null default 0 check (distance_m >= 0),
  item_budget    numeric(10, 2) not null default 0 check (item_budget >= 0), -- runner fronts this
  item_cost      numeric(10, 2) check (item_cost >= 0),                       -- actual, set at pickup
  suggested_fee  numeric(10, 2) not null check (suggested_fee >= 0),
  fee            numeric(10, 2) check (fee >= 0),                             -- agreed fee
  commission     numeric(10, 2) check (commission >= 0),                      -- set on delivery

  status         public.order_status not null default 'pending',
  dispatch_wave  integer not null default 0,
  cancel_reason  text check (char_length(cancel_reason) <= 300),
  cancelled_by   uuid references public.profiles (id) on delete set null,

  created_at     timestamptz not null default now(),
  accepted_at    timestamptz,
  picked_up_at   timestamptz,
  arrived_at     timestamptz,
  delivered_at   timestamptz,
  closed_at      timestamptz,
  updated_at     timestamptz not null default now(),

  constraint pickup_point_pair check ((pickup_lat is null) = (pickup_lng is null)),
  constraint runner_when_assigned check (
    status in ('pending', 'cancelled', 'expired') or runner_id is not null
  ),
  constraint not_own_runner check (runner_id is null or runner_id <> customer_id)
);

create index orders_campus_pending_idx on public.orders (campus_id, created_at) where status = 'pending';
create index orders_customer_idx on public.orders (customer_id, created_at desc);
create index orders_runner_idx on public.orders (runner_id, created_at desc);
-- A runner can carry one delivery at a time.
create unique index orders_one_active_per_runner
  on public.orders (runner_id) where status in ('accepted', 'on_the_way', 'arrived');

create trigger orders_touch before update on public.orders
  for each row execute function public.touch_updated_at();

-- ════════════════════════════════════════════════════════════════════════════
-- OFFERS (who was rung for which order, and how they answered)
-- ════════════════════════════════════════════════════════════════════════════
create table public.order_offers (
  id            bigint generated always as identity primary key,
  order_id      uuid not null references public.orders (id) on delete cascade,
  runner_id     uuid not null references public.runner_profiles (id) on delete cascade,
  wave          integer not null default 0,     -- 0 = came from the open feed
  status        public.offer_status not null default 'ringing',
  counter_fee   numeric(10, 2) check (counter_fee >= 0),
  distance_m    integer,                        -- runner → pickup when rung
  created_at    timestamptz not null default now(),
  expires_at    timestamptz,
  responded_at  timestamptz,
  unique (order_id, runner_id)
);

create index order_offers_runner_ringing_idx on public.order_offers (runner_id) where status = 'ringing';
create index order_offers_expiry_idx on public.order_offers (expires_at) where status = 'ringing';

-- ════════════════════════════════════════════════════════════════════════════
-- ORDER EVENTS (timeline shown in both apps)
-- ════════════════════════════════════════════════════════════════════════════
create table public.order_events (
  id          bigint generated always as identity primary key,
  order_id    uuid not null references public.orders (id) on delete cascade,
  kind        text not null,                   -- 'created', 'accepted', 'countered', …
  actor_id    uuid references public.profiles (id) on delete set null,
  note        text,
  created_at  timestamptz not null default now()
);

create index order_events_order_idx on public.order_events (order_id, id);

-- ════════════════════════════════════════════════════════════════════════════
-- HELPERS
-- ════════════════════════════════════════════════════════════════════════════

-- Metres between two points (great-circle).
create function public.distance_m(lat1 double precision, lng1 double precision,
                                  lat2 double precision, lng2 double precision)
returns integer
language sql
immutable
set search_path = ''
as $$
  select round(extensions.st_distancesphere(
    extensions.st_makepoint(lng1, lat1),
    extensions.st_makepoint(lng2, lat2)
  ))::integer;
$$;

-- Fee for a trip on a campus: base + per-km, rounded up to the nearest 50 pesewas.
create function public.fee_for(p_campus_id uuid, p_distance_m integer)
returns numeric
language sql
stable
set search_path = ''
as $$
  select round(ceil((c.base_fee + c.per_km_fee * greatest(p_distance_m, 0) / 1000.0) * 2) / 2, 2)
  from public.campuses c where c.id = p_campus_id;
$$;

-- How much a customer may ask a runner to front, based on completed orders.
create function public.item_cap_for(p_customer_id uuid, p_campus_id uuid)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
  select least(
    c.item_cap_max,
    c.item_cap_base + c.item_cap_step * (
      select count(*) from public.orders o
      where o.customer_id = p_customer_id and o.status = 'delivered'
    )
  )
  from public.campuses c where c.id = p_campus_id;
$$;

create function public.is_active_runner_on(p_campus_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.runner_profiles
    where id = (select auth.uid()) and campus_id = p_campus_id and status = 'active'
  );
$$;

-- RLS helpers (SECURITY DEFINER, so policies don't recurse into each other).
create function public.order_offered_to_me(p_order_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.order_offers
                 where order_id = p_order_id and runner_id = (select auth.uid()));
$$;

create function public.order_campus_id(p_order_id uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select campus_id from public.orders where id = p_order_id;
$$;

create function public.is_order_participant(p_order_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.orders
                 where id = p_order_id
                   and (customer_id = (select auth.uid()) or runner_id = (select auth.uid())));
$$;

create function public.log_order_event(p_order_id uuid, p_kind text, p_note text default null)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.order_events (order_id, kind, actor_id, note)
  values (p_order_id, p_kind, auth.uid(), p_note);
$$;

-- ════════════════════════════════════════════════════════════════════════════
-- QUOTE (what the order screen shows before placing)
-- ════════════════════════════════════════════════════════════════════════════
create function public.quote_order(
  p_dropoff_lat double precision,
  p_dropoff_lng double precision,
  p_pickup_lat  double precision default null,
  p_pickup_lng  double precision default null
)
returns table (
  campus_id uuid, campus_code text, distance_m integer,
  suggested_fee numeric, item_cap numeric, is_open boolean,
  opens_at time, closes_at time
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_campus public.campuses;
  v_dist integer := 0;
  v_now time := (now() at time zone 'Africa/Accra')::time;
begin
  select c.* into v_campus
  from public.campuses c
  where c.status = 'live'
    and extensions.st_covers(c.boundary,
          extensions.st_setsrid(extensions.st_makepoint(p_dropoff_lng, p_dropoff_lat), 4326))
  limit 1;

  if not found then
    raise exception 'RunIt doesn’t deliver to that spot yet' using errcode = '22023';
  end if;

  if p_pickup_lat is not null and p_pickup_lng is not null then
    v_dist := public.distance_m(p_pickup_lat, p_pickup_lng, p_dropoff_lat, p_dropoff_lng);
  end if;

  return query select
    v_campus.id, v_campus.code, v_dist,
    public.fee_for(v_campus.id, v_dist),
    public.item_cap_for(auth.uid(), v_campus.id),
    v_now between v_campus.opens_at and v_campus.closes_at,
    v_campus.opens_at, v_campus.closes_at;
end;
$$;

-- ════════════════════════════════════════════════════════════════════════════
-- DISPATCH
-- ════════════════════════════════════════════════════════════════════════════

-- Rings the next batch of nearest available runners. Returns how many rang.
create function public.dispatch_wave(p_order_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
  v_campus public.campuses;
  v_ref_lat double precision;
  v_ref_lng double precision;
  v_count integer;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found or v_order.status <> 'pending' then return 0; end if;

  -- Don't start a new wave while someone is still ringing.
  if exists (select 1 from public.order_offers
             where order_id = p_order_id and status = 'ringing' and expires_at > now()) then
    return 0;
  end if;

  select * into v_campus from public.campuses where id = v_order.campus_id;
  v_ref_lat := coalesce(v_order.pickup_lat, v_order.dropoff_lat);
  v_ref_lng := coalesce(v_order.pickup_lng, v_order.dropoff_lng);

  with candidates as (
    select r.id as runner_id,
           case when l.runner_id is not null and l.updated_at > now() - interval '10 minutes'
                then public.distance_m(l.lat, l.lng, v_ref_lat, v_ref_lng) end as dist
    from public.runner_profiles r
    left join public.runner_locations l on l.runner_id = r.id
    where r.campus_id = v_order.campus_id
      and r.status = 'active'
      and r.is_online
      and r.id <> v_order.customer_id
      -- not already asked for this order
      and not exists (select 1 from public.order_offers o
                      where o.order_id = p_order_id and o.runner_id = r.id)
      -- not busy with another delivery
      and not exists (select 1 from public.orders b
                      where b.runner_id = r.id and b.status in ('accepted', 'on_the_way', 'arrived'))
      -- not already ringing for another order
      and not exists (select 1 from public.order_offers x
                      where x.runner_id = r.id and x.status = 'ringing' and x.expires_at > now())
    order by dist nulls last, random()
    limit v_campus.ring_batch
  ), inserted as (
    insert into public.order_offers (order_id, runner_id, wave, status, distance_m, expires_at)
    select p_order_id, c.runner_id, v_order.dispatch_wave + 1, 'ringing', c.dist,
           now() + make_interval(secs => v_campus.ring_seconds)
    from candidates c
    returning 1
  )
  select count(*) into v_count from inserted;

  if v_count > 0 then
    update public.orders set dispatch_wave = dispatch_wave + 1 where id = p_order_id;
  end if;
  return v_count;
end;
$$;

-- Housekeeping, run every ~15 s by pg_cron (and opportunistically by apps):
-- missed rings → next wave; stale pending orders → expired.
create function public.dispatch_tick()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  r record;
begin
  update public.order_offers
  set status = 'missed', responded_at = now()
  where status = 'ringing' and expires_at <= now();

  for r in
    select o.id from public.orders o
    join public.campuses c on c.id = o.campus_id
    where o.status = 'pending'
      and o.created_at < now() - make_interval(mins => c.order_ttl_minutes)
  loop
    update public.orders
    set status = 'expired', closed_at = now()
    where id = r.id and status = 'pending';
    update public.order_offers set status = 'superseded'
    where order_id = r.id and status in ('ringing', 'countered');
    insert into public.order_events (order_id, kind, note)
    values (r.id, 'expired', 'No runner accepted in time');
  end loop;

  for r in select id from public.orders where status = 'pending' loop
    perform public.dispatch_wave(r.id);
  end loop;
end;
$$;

-- ════════════════════════════════════════════════════════════════════════════
-- CUSTOMER RPCs
-- ════════════════════════════════════════════════════════════════════════════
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
  p_pickup_lng     double precision default null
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
begin
  if uid is null then
    raise exception 'Not signed in' using errcode = '42501';
  end if;

  select * into q from public.quote_order(p_dropoff_lat, p_dropoff_lng, p_pickup_lat, p_pickup_lng);

  if not q.is_open then
    raise exception 'RunIt % is closed right now. Orders open % – %.',
      q.campus_code, to_char(q.opens_at, 'HH24:MI'), to_char(q.closes_at, 'HH24:MI')
      using errcode = '22023';
  end if;

  if coalesce(p_item_budget, 0) > q.item_cap then
    raise exception 'Item budget is above your limit of GH₵%. It goes up as you complete orders.',
      to_char(q.item_cap, 'FM999990.00') using errcode = '22023';
  end if;

  if (select count(*) from public.orders
      where customer_id = uid and status in ('pending', 'accepted', 'on_the_way', 'arrived')) >= 2 then
    raise exception 'You already have 2 orders in progress' using errcode = '22023';
  end if;

  insert into public.orders (
    campus_id, customer_id, category, description,
    pickup_name, pickup_lat, pickup_lng,
    dropoff_label, dropoff_note, dropoff_lat, dropoff_lng,
    distance_m, item_budget, suggested_fee
  ) values (
    q.campus_id, uid, p_category, btrim(p_description),
    nullif(btrim(p_pickup_name), ''), p_pickup_lat, p_pickup_lng,
    btrim(p_dropoff_label), nullif(btrim(p_dropoff_note), ''), p_dropoff_lat, p_dropoff_lng,
    q.distance_m, coalesce(p_item_budget, 0), q.suggested_fee
  ) returning * into v_order;

  perform public.log_order_event(v_order.id, 'created');
  perform public.dispatch_wave(v_order.id);

  select * into v_order from public.orders where id = v_order.id;
  return v_order;
end;
$$;

-- Take a runner's counter-offer.
create function public.accept_counter(p_order_id uuid, p_runner_id uuid)
returns public.orders
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
  v_offer public.order_offers;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found or v_order.customer_id is distinct from auth.uid() then
    raise exception 'Order not found' using errcode = 'P0002';
  end if;
  if v_order.status <> 'pending' then
    raise exception 'This order already has a runner' using errcode = '22023';
  end if;

  select * into v_offer from public.order_offers
  where order_id = p_order_id and runner_id = p_runner_id and status = 'countered';
  if not found then
    raise exception 'That offer is no longer available' using errcode = '22023';
  end if;

  if not exists (select 1 from public.runner_profiles
                 where id = p_runner_id and status = 'active' and is_online)
     or exists (select 1 from public.orders
                where runner_id = p_runner_id and status in ('accepted', 'on_the_way', 'arrived')) then
    update public.order_offers set status = 'superseded' where id = v_offer.id;
    raise exception 'That runner just became unavailable' using errcode = '22023';
  end if;

  update public.orders
  set runner_id = p_runner_id, fee = v_offer.counter_fee,
      status = 'accepted', accepted_at = now()
  where id = p_order_id
  returning * into v_order;

  update public.order_offers set status = 'accepted', responded_at = now() where id = v_offer.id;
  update public.order_offers set status = 'superseded'
  where order_id = p_order_id and id <> v_offer.id and status in ('ringing', 'countered');

  perform public.log_order_event(p_order_id, 'accepted',
    'Counter-offer GH₵' || to_char(v_offer.counter_fee, 'FM999990.00'));
  return v_order;
end;
$$;

create function public.cancel_order(p_order_id uuid, p_reason text default null)
returns public.orders
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found or v_order.customer_id is distinct from auth.uid() then
    raise exception 'Order not found' using errcode = 'P0002';
  end if;
  if v_order.status not in ('pending', 'accepted') then
    raise exception 'The runner is already on the way, so this order can’t be cancelled here'
      using errcode = '22023';
  end if;

  update public.orders
  set status = 'cancelled', cancelled_by = auth.uid(),
      cancel_reason = nullif(btrim(p_reason), ''), closed_at = now()
  where id = p_order_id
  returning * into v_order;

  update public.order_offers set status = 'superseded'
  where order_id = p_order_id and status in ('ringing', 'countered');

  perform public.log_order_event(p_order_id, 'cancelled', p_reason);
  return v_order;
end;
$$;

-- Called by the customer app every few seconds while waiting. Does the same
-- housekeeping as dispatch_tick, but only for this order. Makes dispatch work
-- even if pg_cron isn't enabled.
create function public.nudge_order(p_order_id uuid)
returns public.order_status
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
  v_ttl integer;
begin
  select * into v_order from public.orders where id = p_order_id;
  if not found or v_order.customer_id is distinct from auth.uid() then
    raise exception 'Order not found' using errcode = 'P0002';
  end if;
  if v_order.status <> 'pending' then return v_order.status; end if;

  update public.order_offers
  set status = 'missed', responded_at = now()
  where order_id = p_order_id and status = 'ringing' and expires_at <= now();

  select order_ttl_minutes into v_ttl from public.campuses where id = v_order.campus_id;
  if v_order.created_at < now() - make_interval(mins => v_ttl) then
    update public.orders set status = 'expired', closed_at = now()
    where id = p_order_id and status = 'pending';
    update public.order_offers set status = 'superseded'
    where order_id = p_order_id and status in ('ringing', 'countered');
    insert into public.order_events (order_id, kind, note)
    values (p_order_id, 'expired', 'No runner accepted in time');
    return 'expired';
  end if;

  perform public.dispatch_wave(p_order_id);
  return 'pending';
end;
$$;

-- ════════════════════════════════════════════════════════════════════════════
-- RUNNER RPCs
-- ════════════════════════════════════════════════════════════════════════════
create function public.update_my_location(p_lat double precision, p_lng double precision)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from public.runner_profiles where id = auth.uid() and status = 'active') then
    raise exception 'Not an active runner' using errcode = '42501';
  end if;
  insert into public.runner_locations (runner_id, lat, lng, updated_at)
  values (auth.uid(), p_lat, p_lng, now())
  on conflict (runner_id) do update
    set lat = excluded.lat, lng = excluded.lng, updated_at = now();
end;
$$;

-- Common checks for a runner acting on a pending order.
create function public.assert_runner_can_take(p_order public.orders)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from public.runner_profiles
                 where id = auth.uid() and campus_id = p_order.campus_id
                   and status = 'active' and is_online) then
    raise exception 'Go online on this campus to take orders' using errcode = '42501';
  end if;
  if p_order.customer_id = auth.uid() then
    raise exception 'You can’t deliver your own order' using errcode = '22023';
  end if;
  if exists (select 1 from public.orders
             where runner_id = auth.uid() and status in ('accepted', 'on_the_way', 'arrived')) then
    raise exception 'Finish your current delivery first' using errcode = '22023';
  end if;
  if p_order.status <> 'pending' then
    raise exception 'Too late, another runner took this order' using errcode = '22023';
  end if;
end;
$$;

create function public.accept_order(p_order_id uuid)
returns public.orders
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found then raise exception 'Order not found' using errcode = 'P0002'; end if;
  perform public.assert_runner_can_take(v_order);

  update public.orders
  set runner_id = auth.uid(), fee = suggested_fee, status = 'accepted', accepted_at = now()
  where id = p_order_id
  returning * into v_order;

  insert into public.order_offers (order_id, runner_id, status, responded_at)
  values (p_order_id, auth.uid(), 'accepted', now())
  on conflict (order_id, runner_id) do update set status = 'accepted', responded_at = now();

  update public.order_offers set status = 'superseded'
  where order_id = p_order_id and runner_id <> auth.uid() and status in ('ringing', 'countered');

  perform public.log_order_event(p_order_id, 'accepted');
  return v_order;
end;
$$;

-- One counter-offer per runner per order: between the suggested fee and double it.
create function public.counter_order(p_order_id uuid, p_fee numeric)
returns public.order_offers
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
  v_offer public.order_offers;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found then raise exception 'Order not found' using errcode = 'P0002'; end if;
  perform public.assert_runner_can_take(v_order);

  if p_fee <= v_order.suggested_fee or p_fee > v_order.suggested_fee * 2 then
    raise exception 'Counter-offer must be above GH₵% and at most GH₵%',
      to_char(v_order.suggested_fee, 'FM999990.00'),
      to_char(v_order.suggested_fee * 2, 'FM999990.00') using errcode = '22023';
  end if;

  if exists (select 1 from public.order_offers
             where order_id = p_order_id and runner_id = auth.uid() and counter_fee is not null) then
    raise exception 'You already sent a counter-offer for this order' using errcode = '22023';
  end if;

  insert into public.order_offers (order_id, runner_id, status, counter_fee, responded_at)
  values (p_order_id, auth.uid(), 'countered', round(p_fee, 2), now())
  on conflict (order_id, runner_id) do update
    set status = 'countered', counter_fee = round(p_fee, 2), responded_at = now()
  returning * into v_offer;

  perform public.log_order_event(p_order_id, 'countered',
    'GH₵' || to_char(v_offer.counter_fee, 'FM999990.00'));
  -- This runner has answered; ring the next batch.
  perform public.dispatch_wave(p_order_id);
  return v_offer;
end;
$$;

create function public.decline_offer(p_order_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.order_offers
  set status = 'declined', responded_at = now()
  where order_id = p_order_id and runner_id = auth.uid() and status = 'ringing';
  perform public.dispatch_wave(p_order_id);
end;
$$;

-- accepted → on_the_way (with actual item cost) → arrived → delivered
create function public.advance_order(p_order_id uuid, p_item_cost numeric default null)
returns public.orders
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
  v_rate numeric;
  v_next public.order_status;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found or v_order.runner_id is distinct from auth.uid() then
    raise exception 'Order not found' using errcode = 'P0002';
  end if;

  v_next := case v_order.status
    when 'accepted'   then 'on_the_way'
    when 'on_the_way' then 'arrived'
    when 'arrived'    then 'delivered'
  end;
  if v_next is null then
    raise exception 'This order is already %', v_order.status using errcode = '22023';
  end if;

  if v_next = 'on_the_way' then
    if p_item_cost is null or p_item_cost < 0 then
      raise exception 'Enter what you paid for the items (0 if nothing)' using errcode = '22023';
    end if;
    -- Allow a little over budget for price changes, but not a lot.
    if p_item_cost > v_order.item_budget * 1.25 + 5 then
      raise exception 'That’s well over the customer’s budget of GH₵%. Call them first.',
        to_char(v_order.item_budget, 'FM999990.00') using errcode = '22023';
    end if;
  end if;

  select commission_rate into v_rate from public.campuses where id = v_order.campus_id;

  update public.orders set
    status       = v_next,
    item_cost    = case when v_next = 'on_the_way' then round(p_item_cost, 2) else item_cost end,
    picked_up_at = case when v_next = 'on_the_way' then now() else picked_up_at end,
    arrived_at   = case when v_next = 'arrived' then now() else arrived_at end,
    delivered_at = case when v_next = 'delivered' then now() else delivered_at end,
    closed_at    = case when v_next = 'delivered' then now() else closed_at end,
    commission   = case when v_next = 'delivered' then round(fee * v_rate, 2) else commission end
  where id = p_order_id
  returning * into v_order;

  if v_next = 'delivered' then
    update public.runner_profiles set deliveries_count = deliveries_count + 1 where id = auth.uid();
  end if;

  perform public.log_order_event(p_order_id, v_next::text);
  return v_order;
end;
$$;

-- Runner gives an accepted order back (before pickup). It goes back to the pool.
create function public.runner_release_order(p_order_id uuid, p_reason text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found or v_order.runner_id is distinct from auth.uid() then
    raise exception 'Order not found' using errcode = 'P0002';
  end if;
  if v_order.status <> 'accepted' then
    raise exception 'You can only give back an order before picking it up' using errcode = '22023';
  end if;

  update public.orders
  set status = 'pending', runner_id = null, fee = null, accepted_at = null
  where id = p_order_id;
  update public.order_offers set status = 'declined', responded_at = now()
  where order_id = p_order_id and runner_id = auth.uid();

  perform public.log_order_event(p_order_id, 'released', p_reason);
  perform public.dispatch_wave(p_order_id);
end;
$$;

-- ════════════════════════════════════════════════════════════════════════════
-- READ HELPERS
-- ════════════════════════════════════════════════════════════════════════════

-- The other party's contact details, only while you share an active order.
create function public.order_contact(p_order_id uuid)
returns table (role text, full_name text, phone text, avatar_url text,
               delivery_method public.delivery_method, deliveries_count integer)
language sql
stable
security definer
set search_path = ''
as $$
  select 'runner', p.full_name, p.phone, p.avatar_url, r.delivery_method, r.deliveries_count
  from public.orders o
  join public.profiles p on p.id = o.runner_id
  join public.runner_profiles r on r.id = o.runner_id
  where o.id = p_order_id and o.customer_id = auth.uid()
  union all
  select 'customer', p.full_name, p.phone, p.avatar_url, null, null
  from public.orders o
  join public.profiles p on p.id = o.customer_id
  where o.id = p_order_id and o.runner_id = auth.uid();
$$;

-- Counter-offers on my order, with the runner's first name.
create function public.order_counters(p_order_id uuid)
returns table (runner_id uuid, first_name text, counter_fee numeric,
               delivery_method public.delivery_method, deliveries_count integer,
               created_at timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
  select f.runner_id, split_part(p.full_name, ' ', 1), f.counter_fee,
         r.delivery_method, r.deliveries_count, f.responded_at
  from public.order_offers f
  join public.orders o on o.id = f.order_id
  join public.profiles p on p.id = f.runner_id
  join public.runner_profiles r on r.id = f.runner_id
  where f.order_id = p_order_id and o.customer_id = auth.uid()
    and o.status = 'pending' and f.status = 'countered'
  order by f.counter_fee, f.responded_at;
$$;

-- ════════════════════════════════════════════════════════════════════════════
-- ROW LEVEL SECURITY (reads only; all writes go through the functions above)
-- ════════════════════════════════════════════════════════════════════════════
alter table public.orders           enable row level security;
alter table public.order_offers     enable row level security;
alter table public.order_events     enable row level security;
alter table public.runner_locations enable row level security;

create policy "orders: customer reads own"
  on public.orders for select to authenticated
  using (customer_id = (select auth.uid()));

create policy "orders: runner reads assigned"
  on public.orders for select to authenticated
  using (runner_id = (select auth.uid()));

-- The open feed: pending orders on my campus, for active runners.
create policy "orders: active runners read the campus feed"
  on public.orders for select to authenticated
  using (status = 'pending' and public.is_active_runner_on(campus_id));

-- Rung runners can read the order they're being rung for.
create policy "orders: rung runner reads"
  on public.orders for select to authenticated
  using (public.order_offered_to_me(id));

create policy "orders: campus admins read"
  on public.orders for select to authenticated
  using (public.is_campus_admin(campus_id));

create policy "offers: runner reads own"
  on public.order_offers for select to authenticated
  using (runner_id = (select auth.uid()));

create policy "offers: campus admins read"
  on public.order_offers for select to authenticated
  using (public.is_campus_admin(public.order_campus_id(order_id)));

create policy "events: participants read"
  on public.order_events for select to authenticated
  using (public.is_order_participant(order_id)
         or public.is_campus_admin(public.order_campus_id(order_id)));

create policy "locations: runner reads own"
  on public.runner_locations for select to authenticated
  using (runner_id = (select auth.uid()));

create policy "locations: campus admins read"
  on public.runner_locations for select to authenticated
  using (exists (select 1 from public.runner_profiles r
                 where r.id = runner_id and public.is_campus_admin(r.campus_id)));

-- ════════════════════════════════════════════════════════════════════════════
-- GRANTS
-- ════════════════════════════════════════════════════════════════════════════
revoke all on public.orders, public.order_offers, public.order_events, public.runner_locations
  from anon, authenticated;
grant select on public.orders, public.order_offers, public.order_events, public.runner_locations
  to authenticated;

-- Internal helpers: not callable from the apps.
revoke execute on function public.dispatch_wave(uuid)                 from public, anon, authenticated;
revoke execute on function public.dispatch_tick()                     from public, anon, authenticated;
revoke execute on function public.log_order_event(uuid, text, text)   from public, anon, authenticated;
revoke execute on function public.assert_runner_can_take(public.orders) from public, anon, authenticated;
revoke execute on function public.item_cap_for(uuid, uuid)            from public, anon, authenticated;
revoke execute on function public.order_campus_id(uuid)               from public, anon;
grant  execute on function public.order_campus_id(uuid)               to authenticated; -- used inside policies
revoke execute on function public.order_offered_to_me(uuid)           from public, anon;
revoke execute on function public.is_order_participant(uuid)          from public, anon;
grant  execute on function public.order_offered_to_me(uuid)           to authenticated;
grant  execute on function public.is_order_participant(uuid)          to authenticated;
revoke execute on function public.is_active_runner_on(uuid)           from public, anon;
grant  execute on function public.is_active_runner_on(uuid)           to authenticated;

-- App-callable functions: signed-in users only.
do $$
declare
  fn text;
begin
  foreach fn in array array[
    'public.quote_order(double precision, double precision, double precision, double precision)',
    'public.create_order(public.order_category, text, text, double precision, double precision, numeric, text, text, double precision, double precision)',
    'public.accept_counter(uuid, uuid)',
    'public.cancel_order(uuid, text)',
    'public.nudge_order(uuid)',
    'public.update_my_location(double precision, double precision)',
    'public.accept_order(uuid)',
    'public.counter_order(uuid, numeric)',
    'public.decline_offer(uuid)',
    'public.advance_order(uuid, numeric)',
    'public.runner_release_order(uuid, text)',
    'public.order_contact(uuid)',
    'public.order_counters(uuid)'
  ] loop
    execute format('revoke execute on function %s from public, anon', fn);
    execute format('grant execute on function %s to authenticated', fn);
  end loop;
end;
$$;

-- ════════════════════════════════════════════════════════════════════════════
-- REALTIME (RLS applies to what each subscriber receives)
-- ════════════════════════════════════════════════════════════════════════════
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.orders, public.order_offers, public.order_events;
  end if;
end;
$$;

-- ════════════════════════════════════════════════════════════════════════════
-- SCHEDULER: run dispatch_tick every 15 seconds with pg_cron.
-- Tries to enable pg_cron; if that isn't possible the apps' nudge_order()
-- keeps dispatch moving anyway.
-- ════════════════════════════════════════════════════════════════════════════
do $$
begin
  begin
    create extension if not exists pg_cron;
  exception when others then
    raise notice 'pg_cron not available (%). Dispatch will rely on nudge_order().', sqlerrm;
  end;

  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('runit-dispatch-tick', '15 seconds', 'select public.dispatch_tick()');
  end if;
end;
$$;
