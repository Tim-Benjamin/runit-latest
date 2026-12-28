-- ════════════════════════════════════════════════════════════════════════════
-- RunIt · Migration 6 · Marketplace
--
--   • shops + shop_items   — added by admins; items have up to 8 photos
--   • views & likes        — one view / like per person; admins can boost both
--   • shop orders          — a cart from one shop becomes an order (category
--                            'shop'); prices come from the database, not the app
-- ════════════════════════════════════════════════════════════════════════════

-- New order category. (Used only inside function bodies below, which are
-- checked when they run, so adding it in this transaction is fine.)
alter type public.order_category add value if not exists 'shop';

-- Compare as text so this constraint doesn't touch the brand-new enum value.
alter table public.orders drop constraint if exists orders_category_current;
alter table public.orders
  add constraint orders_category_current
  check (category::text in ('food', 'groceries', 'gas', 'parcel', 'shop')) not valid;

create type public.shop_kind as enum
  ('food', 'printing', 'gadgets', 'groceries', 'fashion', 'beauty', 'stationery', 'services', 'other');

create function public.all_https(urls text[])
returns boolean
language sql
immutable
set search_path = ''
as $$
  select coalesce(bool_and(u ~ '^https://'), true) from unnest(urls) u;
$$;

-- ── Shops ──────────────────────────────────────────────────────────────────
create table public.shops (
  id              uuid primary key default gen_random_uuid(),
  campus_id       uuid not null references public.campuses (id) on delete cascade,
  name            text not null check (char_length(btrim(name)) between 2 and 80),
  kind            public.shop_kind not null default 'other',
  tagline         text check (char_length(tagline) <= 120),
  description     text check (char_length(description) <= 1000),
  logo_url        text check (logo_url is null or logo_url ~ '^https://'),
  cover_url       text check (cover_url is null or cover_url ~ '^https://'),
  phone           text check (phone is null or phone ~ '^\+?[0-9]{9,15}$'),
  location_label  text check (char_length(location_label) <= 120),
  lat             double precision not null check (lat between -90 and 90),
  lng             double precision not null check (lng between -180 and 180),
  hours           text check (char_length(hours) <= 80),          -- "Mon–Sat · 8am–9pm"
  is_open         boolean not null default true,                    -- quick "closed today" switch
  is_active       boolean not null default true,                    -- hidden from the app when false
  is_featured     boolean not null default false,
  sort_order      integer not null default 0,
  view_count      integer not null default 0 check (view_count >= 0),
  like_count      integer not null default 0 check (like_count >= 0),
  boost_views     integer not null default 0 check (boost_views between 0 and 10000000),
  boost_likes     integer not null default 0 check (boost_likes between 0 and 10000000),
  created_by      uuid references public.profiles (id) on delete set null,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);

create index shops_campus_idx on public.shops (campus_id) where is_active;
create trigger shops_touch before update on public.shops
  for each row execute function public.touch_updated_at();

-- ── Items ──────────────────────────────────────────────────────────────────
create table public.shop_items (
  id                uuid primary key default gen_random_uuid(),
  shop_id           uuid not null references public.shops (id) on delete cascade,
  name              text not null check (char_length(btrim(name)) between 2 and 80),
  description       text check (char_length(description) <= 1500),
  price             numeric(10, 2) not null check (price >= 0 and price <= 100000),
  compare_at_price  numeric(10, 2),                                  -- old price, shown struck through
  unit              text check (char_length(unit) <= 24),            -- "per plate", "per page"
  images            text[] not null default '{}'
                    check (cardinality(images) <= 8 and public.all_https(images)),
  in_stock          boolean not null default true,
  is_active         boolean not null default true,
  is_featured       boolean not null default false,
  sort_order        integer not null default 0,
  view_count        integer not null default 0 check (view_count >= 0),
  like_count        integer not null default 0 check (like_count >= 0),
  boost_views       integer not null default 0 check (boost_views between 0 and 10000000),
  boost_likes       integer not null default 0 check (boost_likes between 0 and 10000000),
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  constraint item_compare_above_price check (compare_at_price is null or compare_at_price > price)
);

create index shop_items_shop_idx on public.shop_items (shop_id) where is_active;
create trigger shop_items_touch before update on public.shop_items
  for each row execute function public.touch_updated_at();

create function public.shop_campus_id(p_shop_id uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select campus_id from public.shops where id = p_shop_id;
$$;

-- ── Views & likes ──────────────────────────────────────────────────────────
create table public.market_views (
  target     text not null check (target in ('shop', 'item')),
  target_id  uuid not null,
  user_id    uuid not null references public.profiles (id) on delete cascade,
  viewed_at  timestamptz not null default now(),
  primary key (target, target_id, user_id)
);

create table public.market_likes (
  target     text not null check (target in ('shop', 'item')),
  target_id  uuid not null,
  user_id    uuid not null references public.profiles (id) on delete cascade,
  liked_at   timestamptz not null default now(),
  primary key (target, target_id, user_id)
);

create function public.market_counts()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  r record := coalesce(new, old);
  d integer := case when tg_op = 'INSERT' then 1 else -1 end;
begin
  if tg_table_name = 'market_views' then
    if r.target = 'shop' then
      update public.shops set view_count = greatest(view_count + d, 0) where id = r.target_id;
    else
      update public.shop_items set view_count = greatest(view_count + d, 0) where id = r.target_id;
    end if;
  else
    if r.target = 'shop' then
      update public.shops set like_count = greatest(like_count + d, 0) where id = r.target_id;
    else
      update public.shop_items set like_count = greatest(like_count + d, 0) where id = r.target_id;
    end if;
  end if;
  return null;
end;
$$;

create trigger market_views_count after insert on public.market_views
  for each row execute function public.market_counts();
create trigger market_likes_count after insert or delete on public.market_likes
  for each row execute function public.market_counts();

-- Shown numbers = real + boost.
create function public.market_shown(p_target text, p_id uuid)
returns table (views integer, likes integer)
language sql
stable
security definer
set search_path = ''
as $$
  select view_count + boost_views, like_count + boost_likes from public.shops where p_target = 'shop' and id = p_id
  union all
  select view_count + boost_views, like_count + boost_likes from public.shop_items where p_target = 'item' and id = p_id;
$$;

create function public.market_target_exists(p_target text, p_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select case p_target
    when 'shop' then exists (select 1 from public.shops where id = p_id and is_active)
    when 'item' then exists (select 1 from public.shop_items i join public.shops s on s.id = i.shop_id
                             where i.id = p_id and i.is_active and s.is_active)
    else false end;
$$;

create function public.market_view(p_target text, p_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then raise exception 'Not signed in' using errcode = '42501'; end if;
  if not public.market_target_exists(p_target, p_id) then
    raise exception 'Not found' using errcode = 'P0002';
  end if;
  insert into public.market_views (target, target_id, user_id) values (p_target, p_id, auth.uid())
  on conflict do nothing;
  return (select views from public.market_shown(p_target, p_id));
end;
$$;

create function public.market_toggle_like(p_target text, p_id uuid)
returns table (liked boolean, likes integer)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then raise exception 'Not signed in' using errcode = '42501'; end if;
  if not public.market_target_exists(p_target, p_id) then
    raise exception 'Not found' using errcode = 'P0002';
  end if;
  delete from public.market_likes where target = p_target and target_id = p_id and user_id = auth.uid();
  liked := not found;
  if liked then
    insert into public.market_likes (target, target_id, user_id) values (p_target, p_id, auth.uid());
  end if;
  likes := (select s.likes from public.market_shown(p_target, p_id) s);
  return next;
end;
$$;

-- ── What the app reads ─────────────────────────────────────────────────────
-- Shops on my campus.
create function public.market_shops(p_kind text default null, p_search text default null)
returns table (
  id uuid, name text, kind public.shop_kind, tagline text, description text, logo_url text, cover_url text,
  phone text, location_label text, lat double precision, lng double precision, hours text,
  is_open boolean, is_featured boolean, views integer, likes integer, liked boolean, items_count integer
)
language sql
stable
security definer
set search_path = ''
as $$
  select s.id, s.name, s.kind, s.tagline, s.description, s.logo_url, s.cover_url, s.phone, s.location_label,
         s.lat, s.lng, s.hours, s.is_open, s.is_featured,
         s.view_count + s.boost_views, s.like_count + s.boost_likes,
         exists (select 1 from public.market_likes l where l.target = 'shop' and l.target_id = s.id and l.user_id = auth.uid()),
         (select count(*)::integer from public.shop_items i where i.shop_id = s.id and i.is_active)
  from public.shops s
  where auth.uid() is not null
    and s.is_active
    and s.campus_id = public.my_campus_id()
    and (p_kind is null or s.kind::text = p_kind)
    and (coalesce(btrim(p_search), '') = ''
         or lower(s.name) like '%' || public.like_escape(lower(btrim(p_search))) || '%'
         or lower(coalesce(s.tagline, '')) like '%' || public.like_escape(lower(btrim(p_search))) || '%')
  order by s.is_featured desc, s.is_open desc, s.sort_order, s.view_count + s.boost_views desc, s.name;
$$;

-- Items on my campus (optionally one shop, one item, a search, a kind).
create function public.market_items(
  p_shop_id   uuid default null,
  p_search    text default null,
  p_kind      text default null,
  p_featured  boolean default false,
  p_item_id   uuid default null,
  p_limit     integer default 60
)
returns table (
  id uuid, shop_id uuid, shop_name text, shop_logo_url text, shop_is_open boolean, shop_kind public.shop_kind,
  name text, description text, price numeric, compare_at_price numeric, unit text, images text[],
  in_stock boolean, is_featured boolean, views integer, likes integer, liked boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select i.id, s.id, s.name, s.logo_url, s.is_open, s.kind,
         i.name, i.description, i.price, i.compare_at_price, i.unit, i.images,
         i.in_stock, i.is_featured,
         i.view_count + i.boost_views, i.like_count + i.boost_likes,
         exists (select 1 from public.market_likes l where l.target = 'item' and l.target_id = i.id and l.user_id = auth.uid())
  from public.shop_items i
  join public.shops s on s.id = i.shop_id
  where auth.uid() is not null
    and i.is_active and s.is_active
    and s.campus_id = public.my_campus_id()
    and (p_shop_id is null or s.id = p_shop_id)
    and (p_item_id is null or i.id = p_item_id)
    and (p_kind is null or s.kind::text = p_kind)
    and (not coalesce(p_featured, false) or i.is_featured)
    and (coalesce(btrim(p_search), '') = ''
         or lower(i.name) like '%' || public.like_escape(lower(btrim(p_search))) || '%'
         or lower(s.name) like '%' || public.like_escape(lower(btrim(p_search))) || '%')
  order by i.is_featured desc, i.in_stock desc, i.sort_order, i.view_count + i.boost_views desc, i.name
  limit greatest(1, least(coalesce(p_limit, 60), 200));
$$;

-- ── Ordering from a shop ───────────────────────────────────────────────────
-- p_items: [{"item_id": "…", "qty": 2, "note": "no pepper"}, …]
create function public.create_shop_order(
  p_shop_id       uuid,
  p_items         jsonb,
  p_dropoff_label text,
  p_dropoff_lat   double precision,
  p_dropoff_lng   double precision,
  p_dropoff_note  text default null
)
returns public.orders
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_shop public.shops;
  v_lines jsonb := '[]'::jsonb;
  v_total numeric := 0;
  v_summary text := '';
  v_count integer := 0;
  q record;
  line jsonb;
  it public.shop_items;
  v_qty integer;
  v_note text;
begin
  if auth.uid() is null then raise exception 'Not signed in' using errcode = '42501'; end if;

  select * into v_shop from public.shops where id = p_shop_id and is_active;
  if not found or v_shop.campus_id is distinct from public.my_campus_id() then
    raise exception 'This shop isn’t available on your campus' using errcode = 'P0002';
  end if;
  if not v_shop.is_open then
    raise exception '% is closed right now', v_shop.name using errcode = '22023';
  end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Your cart is empty' using errcode = '22023';
  end if;
  if jsonb_array_length(p_items) > 30 then
    raise exception 'That’s a lot of items. Split it into two orders.' using errcode = '22023';
  end if;

  for line in select * from jsonb_array_elements(p_items) loop
    select * into it from public.shop_items
    where id = (line ->> 'item_id')::uuid and shop_id = p_shop_id and is_active;
    if not found then
      raise exception 'An item in your cart is no longer available' using errcode = 'P0002';
    end if;
    if not it.in_stock then
      raise exception '% is out of stock', it.name using errcode = '22023';
    end if;
    v_qty := coalesce((line ->> 'qty')::integer, 1);
    if v_qty < 1 or v_qty > 20 then
      raise exception 'Quantity for % must be between 1 and 20', it.name using errcode = '22023';
    end if;
    v_note := nullif(left(btrim(coalesce(line ->> 'note', '')), 120), '');
    v_total := v_total + it.price * v_qty;
    v_count := v_count + 1;
    v_lines := v_lines || jsonb_build_object(
      'item_id', it.id, 'name', it.name, 'qty', v_qty, 'price', it.price, 'unit', it.unit, 'note', v_note);
    v_summary := v_summary || case when v_count > 1 then ', ' else '' end || v_qty || '× ' || it.name;
  end loop;

  -- A clearer message than create_order's generic one.
  select * into q from public.quote_order(p_dropoff_lat, p_dropoff_lng, v_shop.lat, v_shop.lng);
  if v_total > q.item_cap then
    raise exception 'This cart is GH₵% but your limit is GH₵% for now. It grows as you complete orders.',
      to_char(v_total, 'FM999990.00'), to_char(q.item_cap, 'FM999990.00') using errcode = '22023';
  end if;

  return public.create_order(
    'shop'::public.order_category,
    left(v_shop.name || ': ' || v_summary, 600),
    p_dropoff_label,
    p_dropoff_lat,
    p_dropoff_lng,
    v_total,
    p_dropoff_note,
    coalesce(v_shop.name || coalesce(' · ' || v_shop.location_label, ''), v_shop.name),
    v_shop.lat,
    v_shop.lng,
    jsonb_build_object('shop_id', v_shop.id, 'shop_name', v_shop.name, 'shop_phone', v_shop.phone,
                       'items', v_lines, 'total', v_total)
  );
end;
$$;

-- ── Access ─────────────────────────────────────────────────────────────────
alter table public.shops enable row level security;
alter table public.shop_items enable row level security;
alter table public.market_views enable row level security;
alter table public.market_likes enable row level security;

create policy "shops: admins manage" on public.shops for all to authenticated
  using (public.is_campus_admin(campus_id)) with check (public.is_campus_admin(campus_id));
create policy "items: admins manage" on public.shop_items for all to authenticated
  using (public.is_campus_admin(public.shop_campus_id(shop_id)))
  with check (public.is_campus_admin(public.shop_campus_id(shop_id)));
create policy "market views: admins read" on public.market_views for select to authenticated
  using (public.is_any_admin());
create policy "market likes: admins read" on public.market_likes for select to authenticated
  using (public.is_any_admin());

-- The apps read through the market_* functions; direct table access is for admins.
revoke all on public.shops, public.shop_items, public.market_views, public.market_likes from anon, authenticated;
grant select, insert, update, delete on public.shops, public.shop_items to authenticated;
grant select on public.market_views, public.market_likes to authenticated;

revoke execute on function public.market_counts()                         from public, anon, authenticated;
revoke execute on function public.shop_campus_id(uuid)                     from public, anon;
revoke execute on function public.market_shown(text, uuid)                 from public, anon, authenticated;
revoke execute on function public.market_target_exists(text, uuid)         from public, anon, authenticated;
revoke execute on function public.market_view(text, uuid)                  from public, anon;
revoke execute on function public.market_toggle_like(text, uuid)           from public, anon;
revoke execute on function public.market_shops(text, text)                 from public, anon;
revoke execute on function public.market_items(uuid, text, text, boolean, uuid, integer) from public, anon;
revoke execute on function public.create_shop_order(uuid, jsonb, text, double precision, double precision, text) from public, anon;
grant  execute on function public.shop_campus_id(uuid)                     to authenticated;
grant  execute on function public.market_view(text, uuid)                  to authenticated;
grant  execute on function public.market_toggle_like(text, uuid)           to authenticated;
grant  execute on function public.market_shops(text, text)                 to authenticated;
grant  execute on function public.market_items(uuid, text, text, boolean, uuid, integer) to authenticated;
grant  execute on function public.create_shop_order(uuid, jsonb, text, double precision, double precision, text) to authenticated;

-- Live counts on the admin dashboard.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.shops, public.shop_items;
  end if;
end;
$$;
