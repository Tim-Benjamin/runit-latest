-- ════════════════════════════════════════════════════════════════════════════
-- RunIt · Migration 7 · Contact privacy, scheduler history cleanup
--
--   • order_contact — phone numbers are shared only while a delivery is in
--                     progress. Names stay, so past orders still read well.
--   • pg_cron       — dispatch_tick runs every 15 s and pg_cron keeps a row for
--                     every run. A daily job now removes rows older than 2 days.
-- ════════════════════════════════════════════════════════════════════════════

-- ── Contact details ────────────────────────────────────────────────────────
create or replace function public.order_contact(p_order_id uuid)
returns table (role text, full_name text, phone text, avatar_url text,
               delivery_method public.delivery_method, deliveries_count integer)
language sql
stable
security definer
set search_path = ''
as $$
  select 'runner', p.full_name,
         case when o.status in ('accepted', 'on_the_way', 'arrived') then p.phone end,
         p.avatar_url, r.delivery_method, r.deliveries_count
  from public.orders o
  join public.profiles p on p.id = o.runner_id
  join public.runner_profiles r on r.id = o.runner_id
  where o.id = p_order_id and o.customer_id = auth.uid()
  union all
  select 'customer', p.full_name,
         case when o.status in ('accepted', 'on_the_way', 'arrived') then p.phone end,
         p.avatar_url, null, null
  from public.orders o
  join public.profiles p on p.id = o.customer_id
  where o.id = p_order_id and o.runner_id = auth.uid();
$$;

-- ── Scheduler history ──────────────────────────────────────────────────────
-- Runs daily at 03:17 UTC. The first run clears the existing backlog.
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule(
      'runit-cron-history-cleanup',
      '17 3 * * *',
      $job$delete from cron.job_run_details where start_time < now() - interval '2 days'$job$
    );
  end if;
end;
$$;
