-- ════════════════════════════════════════════════════════════════════════════
-- RunIt · Migration 8 · Parcel phone privacy, "I'm buying now", runner ratings
--
--   • order_parcel_contacts — the phone numbers of a Pickup & drop sender and
--                             recipient, out of orders.details (which every
--                             active runner on the campus can read)
--   • orders.buying_at      — set when the runner starts buying; from then on
--                             the customer can no longer cancel (admins can)
--   • order_ratings         — 1–5 stars and a comment per delivered order;
--                             the average lives on runner_profiles.rating
-- ════════════════════════════════════════════════════════════════════════════

-- ════════════════════════════════════════════════════════════════════════════
-- PARCEL PHONES
-- ════════════════════════════════════════════════════════════════════════════
create table public.order_parcel_contacts (
  order_id         uuid primary key references public.orders (id) on delete cascade,
  sender_phone     text check (char_length(sender_phone) <= 20),
  recipient_phone  text check (char_length(recipient_phone) <= 20)
);

-- No policies and no grants: only the functions below can read it.
alter table public.order_parcel_contacts enable row level security;
revoke all on public.order_parcel_contacts from anon, authenticated;

-- Move the numbers of existing orders, then remove them from the orders.
insert into public.order_parcel_contacts (order_id, sender_phone, recipient_phone)
select id, left(nullif(btrim(details ->> 'sender_phone'), ''), 20),
           left(nullif(btrim(details ->> 'recipient_phone'), ''), 20)
from public.orders
where category::text = 'parcel' and (details ? 'sender_phone' or details ? 'recipient_phone');

update public.orders
set details = details - 'sender_phone' - 'recipient_phone'
where category::text = 'parcel' and (details ? 'sender_phone' or details ? 'recipient_phone');

-- Same signature as before, so installed apps keep working.
create or replace function public.create_order(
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
  v_sender text;
  v_recipient text;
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
    v_sender := left(nullif(btrim(v_details ->> 'sender_phone'), ''), 20);
    v_recipient := left(nullif(btrim(v_details ->> 'recipient_phone'), ''), 20);
  end if;
  -- Never on the order itself: every active runner can read the open feed.
  v_details := v_details - 'sender_phone' - 'recipient_phone';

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

  if v_sender is not null or v_recipient is not null then
    insert into public.order_parcel_contacts (order_id, sender_phone, recipient_phone)
    values (v_order.id, v_sender, v_recipient);
  end if;

  perform public.log_order_event(v_order.id, 'created');
  perform public.dispatch_wave(v_order.id);

  select * into v_order from public.orders where id = v_order.id;
  return v_order;
end;
$$;

-- The customer who placed it, the assigned runner while delivering, and admins.
create function public.order_parcel_phones(p_order_id uuid)
returns table (sender_phone text, recipient_phone text)
language sql
stable
security definer
set search_path = ''
as $$
  select c.sender_phone, c.recipient_phone
  from public.order_parcel_contacts c
  join public.orders o on o.id = c.order_id
  where c.order_id = p_order_id
    and (o.customer_id = auth.uid()
         or (o.runner_id = auth.uid() and o.status in ('accepted', 'on_the_way', 'arrived'))
         or public.is_campus_admin(o.campus_id));
$$;

-- ════════════════════════════════════════════════════════════════════════════
-- "I'M BUYING NOW"
-- ════════════════════════════════════════════════════════════════════════════
alter table public.orders add column buying_at timestamptz;

create function public.start_buying(p_order_id uuid)
returns public.orders
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
  v_runner text;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found or v_order.runner_id is distinct from auth.uid() then
    raise exception 'Order not found' using errcode = 'P0002';
  end if;
  if v_order.category::text = 'parcel' then
    raise exception 'There’s nothing to buy for this order' using errcode = '22023';
  end if;
  if v_order.status <> 'accepted' then
    raise exception 'This order is already %', replace(v_order.status::text, '_', ' ') using errcode = '22023';
  end if;
  if v_order.buying_at is not null then return v_order; end if; -- double tap

  update public.orders set buying_at = now() where id = p_order_id returning * into v_order;
  perform public.log_order_event(p_order_id, 'buying');

  select nullif(split_part(full_name, ' ', 1), '') into v_runner from public.profiles where id = v_order.runner_id;
  perform private.send_push(v_order.customer_id, 'user', jsonb_build_object(
    'kind', 'buying', 'order_id', v_order.id,
    'title', coalesce(v_runner, 'Your runner') || ' is buying your items',
    'body', 'Order #' || v_order.number || ' can’t be cancelled now.'));
  return v_order;
end;
$$;

create or replace function public.cancel_order(p_order_id uuid, p_reason text default null)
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
  if v_order.buying_at is not null then
    raise exception 'Your runner is already buying your items, so this order can’t be cancelled. Call them if something is wrong.'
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

-- Giving an order back clears the lock: the next runner starts fresh.
create or replace function public.runner_release_order(p_order_id uuid, p_reason text default null)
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
  set status = 'pending', runner_id = null, fee = null, accepted_at = null, buying_at = null
  where id = p_order_id;
  update public.order_offers set status = 'declined', responded_at = now()
  where order_id = p_order_id and runner_id = auth.uid();

  perform public.log_order_event(p_order_id, 'released', p_reason);
  perform public.dispatch_wave(p_order_id);
end;
$$;

-- ════════════════════════════════════════════════════════════════════════════
-- RATINGS
-- ════════════════════════════════════════════════════════════════════════════
alter table public.runner_profiles
  add column ratings_count integer not null default 0 check (ratings_count >= 0);

create table public.order_ratings (
  order_id     uuid primary key references public.orders (id) on delete cascade,
  runner_id    uuid not null references public.runner_profiles (id) on delete cascade,
  customer_id  uuid not null references public.profiles (id) on delete cascade,
  stars        smallint not null check (stars between 1 and 5),
  comment      text check (char_length(comment) <= 300),
  created_at   timestamptz not null default now()
);

create index order_ratings_runner_idx on public.order_ratings (runner_id, created_at desc);
create index order_ratings_customer_idx on public.order_ratings (customer_id);

create function public.refresh_runner_rating()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_runner uuid := coalesce(new.runner_id, old.runner_id);
begin
  update public.runner_profiles r
  set rating = s.average, ratings_count = s.n
  from (select round(avg(stars), 2) as average, count(*)::integer as n
        from public.order_ratings where runner_id = v_runner) s
  where r.id = v_runner;
  return null;
end;
$$;

create trigger order_ratings_refresh after insert or delete on public.order_ratings
  for each row execute function public.refresh_runner_rating();

-- One rating per delivered order, by the customer who placed it.
create function public.rate_runner(p_order_id uuid, p_stars integer, p_comment text default null)
returns public.order_ratings
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
  v_rating public.order_ratings;
begin
  select * into v_order from public.orders where id = p_order_id;
  if not found or v_order.customer_id is distinct from auth.uid() then
    raise exception 'Order not found' using errcode = 'P0002';
  end if;
  if v_order.status <> 'delivered' or v_order.runner_id is null then
    raise exception 'You can rate your runner after the delivery' using errcode = '22023';
  end if;
  if p_stars is null or p_stars not between 1 and 5 then
    raise exception 'Pick 1 to 5 stars' using errcode = '22023';
  end if;

  insert into public.order_ratings (order_id, runner_id, customer_id, stars, comment)
  values (p_order_id, v_order.runner_id, auth.uid(), p_stars, left(nullif(btrim(p_comment), ''), 300))
  on conflict (order_id) do nothing
  returning * into v_rating;
  if v_rating.order_id is null then
    raise exception 'You already rated this delivery' using errcode = '22023';
  end if;
  return v_rating;
end;
$$;

-- Customers read their own; campus admins read their campus. Runners only see
-- their average, never who gave which rating.
alter table public.order_ratings enable row level security;
create policy "ratings: customer or campus admin reads" on public.order_ratings for select to authenticated
  using (customer_id = (select auth.uid()) or public.is_campus_admin(public.order_campus_id(order_id)));
revoke all on public.order_ratings from anon, authenticated;
grant select on public.order_ratings to authenticated;

-- ── Show the average where a runner is shown ───────────────────────────────
-- (Adding columns to a function's result means dropping it first.)
drop function public.order_contact(uuid);
create function public.order_contact(p_order_id uuid)
returns table (role text, full_name text, phone text, avatar_url text,
               delivery_method public.delivery_method, deliveries_count integer,
               rating numeric, ratings_count integer)
language sql
stable
security definer
set search_path = ''
as $$
  select 'runner', p.full_name,
         case when o.status in ('accepted', 'on_the_way', 'arrived') then p.phone end,
         p.avatar_url, r.delivery_method, r.deliveries_count, r.rating, r.ratings_count
  from public.orders o
  join public.profiles p on p.id = o.runner_id
  join public.runner_profiles r on r.id = o.runner_id
  where o.id = p_order_id and o.customer_id = auth.uid()
  union all
  select 'customer', p.full_name,
         case when o.status in ('accepted', 'on_the_way', 'arrived') then p.phone end,
         p.avatar_url, null, null, null, null
  from public.orders o
  join public.profiles p on p.id = o.customer_id
  where o.id = p_order_id and o.runner_id = auth.uid();
$$;

drop function public.order_counters(uuid);
create function public.order_counters(p_order_id uuid)
returns table (runner_id uuid, first_name text, counter_fee numeric,
               delivery_method public.delivery_method, deliveries_count integer,
               created_at timestamptz, rating numeric, ratings_count integer)
language sql
stable
security definer
set search_path = ''
as $$
  select f.runner_id, split_part(p.full_name, ' ', 1), f.counter_fee,
         r.delivery_method, r.deliveries_count, f.responded_at, r.rating, r.ratings_count
  from public.order_offers f
  join public.orders o on o.id = f.order_id
  join public.profiles p on p.id = f.runner_id
  join public.runner_profiles r on r.id = f.runner_id
  where f.order_id = p_order_id and o.customer_id = auth.uid()
    and o.status = 'pending' and f.status = 'countered'
  order by f.counter_fee, f.responded_at;
$$;

drop function public.admin_runner_roster(uuid);
create function public.admin_runner_roster(p_campus_id uuid)
returns table (
  id uuid, full_name text, phone text, email text, status public.runner_status,
  delivery_method public.delivery_method, momo_number text, momo_name text, student_id text,
  is_online boolean, deliveries_count integer, balance numeric, last_seen timestamptz,
  lat double precision, lng double precision, created_at timestamptz, rejection_reason text,
  rating numeric, ratings_count integer
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_campus_admin(p_campus_id) then
    raise exception 'Not allowed' using errcode = '42501';
  end if;
  return query
  select r.id, p.full_name, p.phone, u.email::text, r.status, r.delivery_method, r.momo_number, r.momo_name,
         r.student_id, r.is_online, r.deliveries_count,
         coalesce((select sum(l.amount) from public.runner_ledger l where l.runner_id = r.id), 0)::numeric,
         loc.updated_at, loc.lat, loc.lng, r.created_at, r.rejection_reason,
         r.rating::numeric, r.ratings_count
  from public.runner_profiles r
  join public.profiles p on p.id = r.id
  left join auth.users u on u.id = r.id
  left join public.runner_locations loc on loc.runner_id = r.id
  where r.campus_id = p_campus_id
  order by (r.status = 'pending') desc, r.is_online desc, p.full_name;
end;
$$;

-- ════════════════════════════════════════════════════════════════════════════
-- GRANTS
-- ════════════════════════════════════════════════════════════════════════════
revoke execute on function public.refresh_runner_rating()            from public, anon, authenticated;
revoke execute on function public.order_parcel_phones(uuid)          from public, anon;
revoke execute on function public.start_buying(uuid)                 from public, anon;
revoke execute on function public.rate_runner(uuid, integer, text)   from public, anon;
revoke execute on function public.order_contact(uuid)                from public, anon;
revoke execute on function public.order_counters(uuid)               from public, anon;
revoke execute on function public.admin_runner_roster(uuid)          from public, anon;
grant  execute on function public.order_parcel_phones(uuid)          to authenticated;
grant  execute on function public.start_buying(uuid)                 to authenticated;
grant  execute on function public.rate_runner(uuid, integer, text)   to authenticated;
grant  execute on function public.order_contact(uuid)                to authenticated;
grant  execute on function public.order_counters(uuid)               to authenticated;
grant  execute on function public.admin_runner_roster(uuid)          to authenticated;
