-- ════════════════════════════════════════════════════════════════════════════
-- RunIt · Migration 5 · Admin tools, statuses, announcements
--
--   • admin RPCs     — dashboard numbers, runner roster, customers, cancel an
--                      order, draw a campus boundary, manage admins
--   • statuses       — admin-posted image / video / text slides grouped into
--                      rings; real views & likes plus admin "boost"
--   • announcements  — popup or banner in the apps (+ optional push)
--   • media storage  — public `media` bucket, admins upload
-- ════════════════════════════════════════════════════════════════════════════

-- M6 added campuses.debt_limit; this older, unused twin only confuses.
alter table public.campuses drop column if exists runner_debt_limit;

-- Any admin role at all (campus or super).
create function public.is_any_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.admin_roles where user_id = (select auth.uid()));
$$;

create function public.my_campus_id()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select campus_id from public.profiles where id = (select auth.uid());
$$;

revoke execute on function public.is_any_admin() from public, anon;
grant  execute on function public.is_any_admin() to authenticated;
revoke execute on function public.my_campus_id() from public, anon;
grant  execute on function public.my_campus_id() to authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- ADMIN
-- ════════════════════════════════════════════════════════════════════════════

-- Which campuses can I run? (super admin → all)
create function public.admin_my_campuses()
returns setof public.campuses
language sql
stable
security definer
set search_path = ''
as $$
  select c.* from public.campuses c
  where public.is_campus_admin(c.id)
  order by c.name;
$$;

-- Dashboard numbers for one campus, plus a 14-day series.
create function public.admin_overview(p_campus_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_today timestamptz := date_trunc('day', now());
  v jsonb;
begin
  if not public.is_campus_admin(p_campus_id) then
    raise exception 'Not allowed' using errcode = '42501';
  end if;

  select jsonb_build_object(
    'orders_today',     (select count(*) from public.orders where campus_id = p_campus_id and created_at >= v_today),
    'delivered_today',  (select count(*) from public.orders where campus_id = p_campus_id and delivered_at >= v_today),
    'active_orders',    (select count(*) from public.orders where campus_id = p_campus_id
                           and status in ('pending', 'accepted', 'on_the_way', 'arrived')),
    'fees_today',       (select coalesce(sum(fee), 0) from public.orders where campus_id = p_campus_id and delivered_at >= v_today),
    'commission_today', (select coalesce(sum(commission), 0) from public.orders where campus_id = p_campus_id and delivered_at >= v_today),
    'commission_month', (select coalesce(sum(commission), 0) from public.orders where campus_id = p_campus_id
                           and delivered_at >= date_trunc('month', now())),
    'online_runners',   (select count(*) from public.runner_profiles where campus_id = p_campus_id and is_online),
    'active_runners',   (select count(*) from public.runner_profiles where campus_id = p_campus_id and status = 'active'),
    'pending_runners',  (select count(*) from public.runner_profiles where campus_id = p_campus_id and status = 'pending'),
    'customers',        (select count(*) from public.profiles where campus_id = p_campus_id),
    'owed_total',       (select coalesce(sum(l.amount), 0) from public.runner_ledger l
                           join public.runner_profiles r on r.id = l.runner_id where r.campus_id = p_campus_id),
    'by_status',        (select coalesce(jsonb_object_agg(status, n), '{}'::jsonb) from (
                           select status::text, count(*) n from public.orders
                           where campus_id = p_campus_id and created_at >= now() - interval '30 days'
                           group by status) s),
    'series', (
      select jsonb_agg(jsonb_build_object('day', d::date, 'orders', coalesce(o.n, 0),
                                          'delivered', coalesce(o.done, 0), 'commission', coalesce(o.comm, 0))
                       order by d)
      from generate_series(v_today - interval '13 days', v_today, interval '1 day') d
      left join (
        select date_trunc('day', created_at) as day, count(*) n,
               count(*) filter (where status = 'delivered') done,
               coalesce(sum(commission) filter (where status = 'delivered'), 0) comm
        from public.orders
        where campus_id = p_campus_id and created_at >= v_today - interval '13 days'
        group by 1
      ) o on o.day = d
    )
  ) into v;
  return v;
end;
$$;

-- Every runner on a campus with what an admin needs to see.
create function public.admin_runner_roster(p_campus_id uuid)
returns table (
  id uuid, full_name text, phone text, email text, status public.runner_status,
  delivery_method public.delivery_method, momo_number text, momo_name text, student_id text,
  is_online boolean, deliveries_count integer, balance numeric, last_seen timestamptz,
  lat double precision, lng double precision, created_at timestamptz, rejection_reason text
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
         loc.updated_at, loc.lat, loc.lng, r.created_at, r.rejection_reason
  from public.runner_profiles r
  join public.profiles p on p.id = r.id
  left join auth.users u on u.id = r.id
  left join public.runner_locations loc on loc.runner_id = r.id
  where r.campus_id = p_campus_id
  order by (r.status = 'pending') desc, r.is_online desc, p.full_name;
end;
$$;

-- Customers on a campus, searchable.
create function public.admin_customers(p_campus_id uuid, p_search text default null, p_limit integer default 100)
returns table (
  id uuid, full_name text, phone text, email text, created_at timestamptz,
  orders_count bigint, delivered_count bigint, last_order_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  q text := '%' || public.like_escape(lower(btrim(coalesce(p_search, '')))) || '%';
begin
  if not public.is_campus_admin(p_campus_id) then
    raise exception 'Not allowed' using errcode = '42501';
  end if;
  return query
  select p.id, p.full_name, p.phone, u.email::text, p.created_at,
         count(o.id), count(o.id) filter (where o.status = 'delivered'), max(o.created_at)
  from public.profiles p
  left join auth.users u on u.id = p.id
  left join public.orders o on o.customer_id = p.id
  where p.campus_id = p_campus_id
    and (lower(p.full_name) like q or coalesce(p.phone, '') like q or lower(coalesce(u.email, '')) like q)
  group by p.id, u.email
  order by max(o.created_at) desc nulls last, p.created_at desc
  limit greatest(1, least(coalesce(p_limit, 100), 500));
end;
$$;

-- Step in on an order (any open state).
create function public.admin_cancel_order(p_order_id uuid, p_reason text)
returns public.orders
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found or not public.is_campus_admin(v_order.campus_id) then
    raise exception 'Order not found' using errcode = 'P0002';
  end if;
  if v_order.status in ('delivered', 'cancelled', 'expired') then
    raise exception 'This order is already closed' using errcode = '22023';
  end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'Give the customer a reason' using errcode = '22023';
  end if;

  update public.orders
  set status = 'cancelled', cancelled_by = auth.uid(),
      cancel_reason = 'RunIt support: ' || btrim(p_reason), closed_at = now()
  where id = p_order_id
  returning * into v_order;

  update public.order_offers set status = 'superseded'
  where order_id = p_order_id and status in ('ringing', 'countered');

  perform public.log_order_event(p_order_id, 'cancelled', 'Admin: ' || btrim(p_reason));
  return v_order;
end;
$$;

-- Save a boundary drawn on the admin map (GeoJSON Polygon or MultiPolygon).
create function public.admin_set_campus_boundary(p_campus_id uuid, p_geojson jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  g extensions.geometry;
begin
  if not public.is_campus_admin(p_campus_id) then
    raise exception 'Not allowed' using errcode = '42501';
  end if;
  g := extensions.st_setsrid(extensions.st_geomfromgeojson(p_geojson::text), 4326);
  if extensions.geometrytype(g) not in ('POLYGON', 'MULTIPOLYGON') then
    raise exception 'Draw an area (at least 3 points)' using errcode = '22023';
  end if;
  if not extensions.st_isvalid(g) then
    raise exception 'The shape crosses itself. Redraw it without crossing lines.' using errcode = '22023';
  end if;
  update public.campuses
  set boundary = extensions.st_multi(g),
      center_lat = extensions.st_y(extensions.st_pointonsurface(g)),
      center_lng = extensions.st_x(extensions.st_pointonsurface(g))
  where id = p_campus_id;
end;
$$;

-- The boundary as GeoJSON (for drawing it).
create function public.campus_boundary_geojson(p_campus_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select extensions.st_asgeojson(boundary)::jsonb from public.campuses where id = p_campus_id;
$$;

-- Admins on a campus (or everyone, for super admins).
create function public.admin_list_admins()
returns table (user_id uuid, full_name text, email text, campus_id uuid, campus_name text, created_at timestamptz)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_any_admin() then
    raise exception 'Not allowed' using errcode = '42501';
  end if;
  return query
  select a.user_id, p.full_name, u.email::text, a.campus_id, c.name, a.created_at
  from public.admin_roles a
  join public.profiles p on p.id = a.user_id
  left join auth.users u on u.id = a.user_id
  left join public.campuses c on c.id = a.campus_id
  where public.is_super_admin() or (a.campus_id is not null and public.is_campus_admin(a.campus_id))
  order by c.name nulls first, p.full_name;
end;
$$;

-- Super admins add/remove admins by email (they must have a RunIt account).
create function public.admin_grant_role(p_email text, p_campus_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid;
begin
  if not public.is_super_admin() then
    raise exception 'Only super admins can add admins' using errcode = '42501';
  end if;
  select id into v_user from auth.users where lower(email) = lower(btrim(p_email));
  if v_user is null then
    raise exception 'No RunIt account uses %. Ask them to sign up first.', p_email using errcode = 'P0002';
  end if;
  insert into public.admin_roles (user_id, campus_id) values (v_user, p_campus_id)
  on conflict do nothing;
end;
$$;

create function public.admin_revoke_role(p_user_id uuid, p_campus_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_super_admin() then
    raise exception 'Only super admins can remove admins' using errcode = '42501';
  end if;
  if p_user_id = auth.uid() and p_campus_id is null then
    raise exception 'You can’t remove your own super admin role' using errcode = '22023';
  end if;
  delete from public.admin_roles where user_id = p_user_id and campus_id is not distinct from p_campus_id;
end;
$$;

-- ════════════════════════════════════════════════════════════════════════════
-- STATUSES (stories)
-- ════════════════════════════════════════════════════════════════════════════
create type public.story_kind as enum ('image', 'video', 'text');
create type public.audience as enum ('users', 'runners', 'all');

create table public.stories (
  id            uuid primary key default gen_random_uuid(),
  campus_id     uuid references public.campuses (id) on delete cascade,     -- NULL = every campus
  audience      public.audience not null default 'users',
  group_title   text not null default 'RunIt' check (char_length(btrim(group_title)) between 1 and 40),
  kind          public.story_kind not null,
  media_url     text check (media_url is null or media_url ~ '^https://'),
  thumb_url     text check (thumb_url is null or thumb_url ~ '^https://'),
  body          text check (char_length(body) <= 500),                       -- text slides
  caption       text check (char_length(caption) <= 300),
  bg_color      text not null default '#004741' check (bg_color ~ '^#[0-9A-Fa-f]{6}$'),
  text_color    text not null default '#F0EDE4' check (text_color ~ '^#[0-9A-Fa-f]{6}$'),
  font          text not null default 'display' check (font in ('display', 'body', 'mono')),
  cta_label     text check (char_length(cta_label) <= 30),
  cta_url       text check (cta_url is null or cta_url ~ '^https?://'),
  seconds       integer not null default 6 check (seconds between 3 and 30),  -- image/text display time
  sort_order    integer not null default 0,
  starts_at     timestamptz not null default now(),
  expires_at    timestamptz not null default now() + interval '24 hours',
  view_count    integer not null default 0 check (view_count >= 0),
  like_count    integer not null default 0 check (like_count >= 0),
  boost_views   integer not null default 0 check (boost_views between 0 and 1000000),
  boost_likes   integer not null default 0 check (boost_likes between 0 and 1000000),
  created_by    uuid references public.profiles (id) on delete set null,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  constraint story_has_content check (
    (kind = 'text' and char_length(btrim(coalesce(body, ''))) > 0)
    or (kind in ('image', 'video') and media_url is not null)
  ),
  constraint story_window check (expires_at > starts_at)
);

create index stories_live_idx on public.stories (expires_at) ;
create trigger stories_touch before update on public.stories
  for each row execute function public.touch_updated_at();

create table public.story_views (
  story_id   uuid not null references public.stories (id) on delete cascade,
  user_id    uuid not null references public.profiles (id) on delete cascade,
  viewed_at  timestamptz not null default now(),
  primary key (story_id, user_id)
);

create table public.story_likes (
  story_id   uuid not null references public.stories (id) on delete cascade,
  user_id    uuid not null references public.profiles (id) on delete cascade,
  liked_at   timestamptz not null default now(),
  primary key (story_id, user_id)
);

-- Keep the counters in step.
create function public.story_counts()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_table_name = 'story_views' then
    update public.stories set view_count = view_count + 1 where id = new.story_id;
  elsif tg_op = 'INSERT' then
    update public.stories set like_count = like_count + 1 where id = new.story_id;
  else
    update public.stories set like_count = greatest(like_count - 1, 0) where id = old.story_id;
  end if;
  return null;
end;
$$;

create trigger story_views_count after insert on public.story_views
  for each row execute function public.story_counts();
create trigger story_likes_count after insert or delete on public.story_likes
  for each row execute function public.story_counts();

-- Is this story meant for me (campus + app)?
create function public.story_is_for_me(s public.stories, p_app text)
returns boolean
language sql
stable
set search_path = ''
as $$
  select now() between s.starts_at and s.expires_at
     and (s.campus_id is null or s.campus_id = public.my_campus_id())
     and (s.audience = 'all'
          or (s.audience = 'users' and p_app = 'user')
          or (s.audience = 'runners' and p_app = 'runner'));
$$;

-- What the app shows: live slides, oldest first within each ring, with my
-- seen/liked flags and the displayed (real + boost) counts.
create function public.story_feed(p_app text default 'user')
returns table (
  id uuid, group_title text, kind public.story_kind, media_url text, thumb_url text,
  body text, caption text, bg_color text, text_color text, font text,
  cta_label text, cta_url text, seconds integer, created_at timestamptz, expires_at timestamptz,
  views integer, likes integer, seen boolean, liked boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select s.id, s.group_title, s.kind, s.media_url, s.thumb_url, s.body, s.caption, s.bg_color, s.text_color,
         s.font, s.cta_label, s.cta_url, s.seconds, s.created_at, s.expires_at,
         s.view_count + s.boost_views, s.like_count + s.boost_likes,
         exists (select 1 from public.story_views v where v.story_id = s.id and v.user_id = auth.uid()),
         exists (select 1 from public.story_likes l where l.story_id = s.id and l.user_id = auth.uid())
  from public.stories s
  where auth.uid() is not null and public.story_is_for_me(s, p_app)
  order by s.group_title, s.sort_order, s.created_at;
$$;

create function public.view_story(p_story_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v integer;
begin
  if auth.uid() is null then raise exception 'Not signed in' using errcode = '42501'; end if;
  insert into public.story_views (story_id, user_id) values (p_story_id, auth.uid())
  on conflict do nothing;
  select view_count + boost_views into v from public.stories where id = p_story_id;
  return coalesce(v, 0);
end;
$$;

-- Returns (liked, likes shown).
create function public.toggle_story_like(p_story_id uuid)
returns table (liked boolean, likes integer)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then raise exception 'Not signed in' using errcode = '42501'; end if;
  if not exists (select 1 from public.stories where id = p_story_id) then
    raise exception 'Status not found' using errcode = 'P0002';
  end if;
  delete from public.story_likes where story_id = p_story_id and user_id = auth.uid();
  if not found then
    insert into public.story_likes (story_id, user_id) values (p_story_id, auth.uid());
    liked := true;
  else
    liked := false;
  end if;
  select like_count + boost_likes into likes from public.stories where id = p_story_id;
  return next;
end;
$$;

alter table public.stories enable row level security;
alter table public.story_views enable row level security;
alter table public.story_likes enable row level security;

create policy "stories: admins manage" on public.stories for all to authenticated
  using (case when campus_id is null then public.is_super_admin() else public.is_campus_admin(campus_id) end)
  with check (case when campus_id is null then public.is_super_admin() else public.is_campus_admin(campus_id) end);
create policy "story views: admins read" on public.story_views for select to authenticated
  using (exists (select 1 from public.stories s where s.id = story_id
                 and (s.campus_id is null and public.is_super_admin() or public.is_campus_admin(s.campus_id))));
create policy "story likes: admins read" on public.story_likes for select to authenticated
  using (exists (select 1 from public.stories s where s.id = story_id
                 and (s.campus_id is null and public.is_super_admin() or public.is_campus_admin(s.campus_id))));

revoke all on public.stories, public.story_views, public.story_likes from anon, authenticated;
grant select, insert, update, delete on public.stories to authenticated;   -- RLS: admins only
grant select on public.story_views, public.story_likes to authenticated;

revoke execute on function public.story_counts() from public, anon, authenticated;
revoke execute on function public.story_feed(text) from public, anon;
grant  execute on function public.story_feed(text) to authenticated;
revoke execute on function public.view_story(uuid) from public, anon;
grant  execute on function public.view_story(uuid) to authenticated;
revoke execute on function public.toggle_story_like(uuid) from public, anon;
grant  execute on function public.toggle_story_like(uuid) to authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- ANNOUNCEMENTS
-- ════════════════════════════════════════════════════════════════════════════
create type public.announcement_style as enum ('banner', 'popup');

create table public.announcements (
  id            uuid primary key default gen_random_uuid(),
  campus_id     uuid references public.campuses (id) on delete cascade,      -- NULL = every campus
  audience      public.audience not null default 'all',
  style         public.announcement_style not null default 'banner',
  title         text not null check (char_length(btrim(title)) between 2 and 80),
  body          text check (char_length(body) <= 600),
  image_url     text check (image_url is null or image_url ~ '^https://'),
  cta_label     text check (char_length(cta_label) <= 30),
  cta_url       text check (cta_url is null or cta_url ~ '^https?://'),
  tone          text not null default 'info' check (tone in ('info', 'promo', 'warning', 'success')),
  is_active     boolean not null default true,
  starts_at     timestamptz not null default now(),
  ends_at       timestamptz,
  push_sent_at  timestamptz,
  created_by    uuid references public.profiles (id) on delete set null,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  constraint announcement_window check (ends_at is null or ends_at > starts_at)
);

create trigger announcements_touch before update on public.announcements
  for each row execute function public.touch_updated_at();

alter table public.announcements enable row level security;

create policy "announcements: everyone reads live ones for their campus" on public.announcements
  for select to authenticated
  using (is_active and now() >= starts_at and (ends_at is null or now() < ends_at)
         and (campus_id is null or campus_id = public.my_campus_id()));
create policy "announcements: admins manage" on public.announcements for all to authenticated
  using (case when campus_id is null then public.is_super_admin() else public.is_campus_admin(campus_id) end)
  with check (case when campus_id is null then public.is_super_admin() else public.is_campus_admin(campus_id) end);

revoke all on public.announcements from anon, authenticated;
grant select, insert, update, delete on public.announcements to authenticated;

-- ── Grants for the admin RPCs ──────────────────────────────────────────────
revoke execute on function public.admin_my_campuses()                       from public, anon;
revoke execute on function public.admin_overview(uuid)                      from public, anon;
revoke execute on function public.admin_runner_roster(uuid)                 from public, anon;
revoke execute on function public.admin_customers(uuid, text, integer)      from public, anon;
revoke execute on function public.admin_cancel_order(uuid, text)            from public, anon;
revoke execute on function public.admin_set_campus_boundary(uuid, jsonb)    from public, anon;
revoke execute on function public.campus_boundary_geojson(uuid)             from public;
revoke execute on function public.admin_list_admins()                       from public, anon;
revoke execute on function public.admin_grant_role(text, uuid)              from public, anon;
revoke execute on function public.admin_revoke_role(uuid, uuid)             from public, anon;
grant  execute on function public.admin_my_campuses()                       to authenticated;
grant  execute on function public.admin_overview(uuid)                      to authenticated;
grant  execute on function public.admin_runner_roster(uuid)                 to authenticated;
grant  execute on function public.admin_customers(uuid, text, integer)      to authenticated;
grant  execute on function public.admin_cancel_order(uuid, text)            to authenticated;
grant  execute on function public.admin_set_campus_boundary(uuid, jsonb)    to authenticated;
grant  execute on function public.campus_boundary_geojson(uuid)             to anon, authenticated;
grant  execute on function public.admin_list_admins()                       to authenticated;
grant  execute on function public.admin_grant_role(text, uuid)              to authenticated;
grant  execute on function public.admin_revoke_role(uuid, uuid)             to authenticated;

-- Push for a cancel by an admin reaches the customer (and runner) through the
-- existing orders trigger: cancelled_by is neither of them.

-- ── Realtime ───────────────────────────────────────────────────────────────
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.stories, public.announcements;
  end if;
end;
$$;

-- ════════════════════════════════════════════════════════════════════════════
-- MEDIA STORAGE (status images/videos, announcement images, shop photos later)
-- ════════════════════════════════════════════════════════════════════════════
do $$
begin
  if to_regclass('storage.buckets') is null then
    raise notice 'No storage schema here (tests). Skipping the media bucket.';
    return;
  end if;

  insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('media', 'media', true, 52428800,
          array['image/jpeg', 'image/png', 'image/webp', 'image/gif', 'video/mp4', 'video/quicktime', 'video/webm'])
  on conflict (id) do nothing;

  begin
    execute $p$
      create policy "media: public read" on storage.objects for select
        using (bucket_id = 'media')
    $p$;
    execute $p$
      create policy "media: admins upload" on storage.objects for insert to authenticated
        with check (bucket_id = 'media' and public.is_any_admin())
    $p$;
    execute $p$
      create policy "media: admins update" on storage.objects for update to authenticated
        using (bucket_id = 'media' and public.is_any_admin())
    $p$;
    execute $p$
      create policy "media: admins delete" on storage.objects for delete to authenticated
        using (bucket_id = 'media' and public.is_any_admin())
    $p$;
  exception
    when duplicate_object then null;
    when insufficient_privilege then
      raise warning 'Could not create storage policies here. Create them in Dashboard → Storage → media → Policies (see SETUP.md, Milestone 7).';
  end;
end;
$$;
