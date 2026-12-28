-- ════════════════════════════════════════════════════════════════════════════
-- RunIt · Migration 4 · Categories, commission wallet, Paystack, push
--
--   • categories   — new orders use the original four: food, groceries, gas,
--                    parcel (Pickup & drop). Old enum values stay for history.
--   • wallet       — every delivery adds its commission to the runner's
--                    ledger; MoMo payments (Paystack) take it off. Owing more
--                    than the campus debt limit locks "Go online".
--   • push         — device tokens, and triggers that ask the `push` Edge
--                    Function (via pg_net) to ring runners and update customers.
-- ════════════════════════════════════════════════════════════════════════════

-- ── Categories ─────────────────────────────────────────────────────────────
alter table public.orders alter column category set default 'food';
-- NOT VALID: applies to new and changed rows; earlier test orders are kept.
alter table public.orders
  add constraint orders_category_current
  check (category in ('food', 'groceries', 'gas', 'parcel')) not valid;

-- ════════════════════════════════════════════════════════════════════════════
-- WALLET
-- ════════════════════════════════════════════════════════════════════════════
alter table public.campuses
  add column debt_limit numeric(10, 2) not null default 50.00 check (debt_limit >= 0);

create type public.ledger_kind as enum ('commission', 'payment', 'adjustment');
create type public.payment_status as enum ('pending', 'success', 'failed', 'abandoned');

-- MoMo payments of commission through Paystack.
create table public.commission_payments (
  id               uuid primary key default gen_random_uuid(),
  runner_id        uuid not null references public.runner_profiles (id) on delete cascade,
  amount           numeric(10, 2) not null check (amount >= 1),
  reference        text not null unique,
  status           public.payment_status not null default 'pending',
  channel          text,
  gateway_response text,
  paid_at          timestamptz,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);

create index commission_payments_runner_idx on public.commission_payments (runner_id, created_at desc);

create trigger commission_payments_touch before update on public.commission_payments
  for each row execute function public.touch_updated_at();

-- What each runner owes: + adds to the debt, − pays it down.
create table public.runner_ledger (
  id          bigint generated always as identity primary key,
  runner_id   uuid not null references public.runner_profiles (id) on delete cascade,
  kind        public.ledger_kind not null,
  amount      numeric(10, 2) not null check (amount <> 0),
  order_id    uuid references public.orders (id) on delete set null,
  payment_id  uuid references public.commission_payments (id) on delete set null,
  note        text check (char_length(note) <= 300),
  created_by  uuid references public.profiles (id) on delete set null,
  created_at  timestamptz not null default now()
);

create index runner_ledger_runner_idx on public.runner_ledger (runner_id, created_at desc);
create unique index runner_ledger_one_commission_per_order
  on public.runner_ledger (order_id) where kind = 'commission';
create unique index runner_ledger_one_entry_per_payment
  on public.runner_ledger (payment_id) where payment_id is not null;

create function public.runner_balance(p_runner_id uuid)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(sum(amount), 0)::numeric(10, 2) from public.runner_ledger where runner_id = p_runner_id;
$$;

create function public.runner_debt_limit(p_runner_id uuid)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
  select c.debt_limit from public.runner_profiles r join public.campuses c on c.id = r.campus_id
  where r.id = p_runner_id;
$$;

-- Delivery → commission goes on the ledger. Over the limit → off the road.
create function public.ledger_on_delivery()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status = 'delivered' and old.status is distinct from 'delivered'
     and new.runner_id is not null and coalesce(new.commission, 0) > 0 then
    insert into public.runner_ledger (runner_id, kind, amount, order_id, note)
    values (new.runner_id, 'commission', new.commission, new.id, 'Order #' || new.number)
    on conflict do nothing;

    if public.runner_balance(new.runner_id) > coalesce(public.runner_debt_limit(new.runner_id), 0) then
      update public.runner_profiles set is_online = false where id = new.runner_id;
    end if;
  end if;
  return new;
end;
$$;

create trigger orders_ledger_on_delivery after update of status on public.orders
  for each row execute function public.ledger_on_delivery();

-- Commission from deliveries made before the ledger existed.
insert into public.runner_ledger (runner_id, kind, amount, order_id, note, created_at)
select o.runner_id, 'commission', o.commission, o.id, 'Order #' || o.number, coalesce(o.delivered_at, now())
from public.orders o
where o.status = 'delivered' and o.runner_id is not null and coalesce(o.commission, 0) > 0
on conflict do nothing;

-- Going online now also checks the wallet.
create or replace function public.set_runner_online(p_online boolean)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  current_status public.runner_status;
  v_owed numeric;
  v_limit numeric;
begin
  select status into current_status from public.runner_profiles where id = uid;
  if not found then
    raise exception 'No runner account' using errcode = '42501';
  end if;
  if p_online and current_status <> 'active' then
    raise exception 'Your runner account is %', current_status using errcode = '42501';
  end if;
  if p_online then
    v_owed := public.runner_balance(uid);
    v_limit := coalesce(public.runner_debt_limit(uid), 0);
    if v_owed > v_limit then
      raise exception 'You owe GH₵% in commission (limit GH₵%). Pay with MoMo to go online.',
        to_char(v_owed, 'FM999990.00'), to_char(v_limit, 'FM999990.00')
        using errcode = 'P0001', hint = 'wallet_locked';
    end if;
  end if;

  update public.runner_profiles set is_online = p_online where id = uid;
  return p_online;
end;
$$;

-- The runner's wallet at a glance.
create function public.my_wallet()
returns table (owed numeric, debt_limit numeric, locked boolean, pending_reference text)
language sql
stable
security definer
set search_path = ''
as $$
  select b.owed, l.lim, b.owed > l.lim,
         (select p.reference from public.commission_payments p
          where p.runner_id = auth.uid() and p.status = 'pending'
            and p.created_at > now() - interval '30 minutes'
          order by p.created_at desc limit 1)
  from (select public.runner_balance(auth.uid()) as owed) b,
       (select coalesce(public.runner_debt_limit(auth.uid()), 0) as lim) l
  where exists (select 1 from public.runner_profiles where id = auth.uid());
$$;

-- Step 1 of paying (called by the `paystack` Edge Function as the runner):
-- records a pending payment and returns its reference.
create function public.start_commission_payment(p_amount numeric default null)
returns public.commission_payments
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  v_owed numeric;
  v_amount numeric;
  v_payment public.commission_payments;
begin
  if not exists (select 1 from public.runner_profiles where id = uid) then
    raise exception 'No runner account' using errcode = '42501';
  end if;
  v_owed := public.runner_balance(uid);
  if v_owed < 1 then
    raise exception 'You don’t owe any commission right now' using errcode = '22023';
  end if;
  v_amount := round(coalesce(p_amount, v_owed), 2);
  if v_amount < 1 then
    raise exception 'Pay at least GH₵1.00' using errcode = '22023';
  end if;
  if v_amount > v_owed then
    raise exception 'That’s more than you owe (GH₵%)', to_char(v_owed, 'FM999990.00') using errcode = '22023';
  end if;

  -- One open payment at a time.
  update public.commission_payments set status = 'abandoned'
  where runner_id = uid and status = 'pending';

  insert into public.commission_payments (runner_id, amount, reference)
  values (uid, v_amount,
          'RUNIT-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 14)))
  returning * into v_payment;
  return v_payment;
end;
$$;

-- Step 2 (service role only: the Paystack webhook / verify call).
-- Idempotent: confirming twice records the payment once.
create function public.confirm_commission_payment(
  p_reference      text,
  p_amount_pesewas bigint,
  p_channel        text default null,
  p_paid_at        timestamptz default null
)
returns public.commission_payments
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_payment public.commission_payments;
begin
  select * into v_payment from public.commission_payments where reference = p_reference for update;
  if not found then
    raise exception 'Unknown payment reference %', p_reference using errcode = 'P0002';
  end if;
  if v_payment.status = 'success' then
    return v_payment;
  end if;
  if p_amount_pesewas <> round(v_payment.amount * 100)::bigint then
    update public.commission_payments
    set status = 'failed', gateway_response = 'Amount mismatch: ' || p_amount_pesewas
    where id = v_payment.id returning * into v_payment;
    return v_payment;
  end if;

  update public.commission_payments
  set status = 'success', channel = p_channel, paid_at = coalesce(p_paid_at, now()), gateway_response = 'Approved'
  where id = v_payment.id returning * into v_payment;

  insert into public.runner_ledger (runner_id, kind, amount, payment_id, note)
  values (v_payment.runner_id, 'payment', -v_payment.amount, v_payment.id, 'MoMo · ' || v_payment.reference)
  on conflict do nothing;
  return v_payment;
end;
$$;

create function public.fail_commission_payment(p_reference text, p_reason text default null)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.commission_payments set status = 'failed', gateway_response = left(p_reason, 300)
  where reference = p_reference and status = 'pending';
$$;

-- Campus admins: record cash handed over, waive a fee, correct a mistake.
create function public.admin_adjust_ledger(p_runner_id uuid, p_amount numeric, p_note text)
returns public.runner_ledger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.runner_ledger;
begin
  if not exists (select 1 from public.runner_profiles r
                 where r.id = p_runner_id and public.is_campus_admin(r.campus_id)) then
    raise exception 'Not allowed' using errcode = '42501';
  end if;
  if coalesce(p_amount, 0) = 0 or char_length(btrim(coalesce(p_note, ''))) < 3 then
    raise exception 'Give an amount and a reason' using errcode = '22023';
  end if;
  insert into public.runner_ledger (runner_id, kind, amount, note, created_by)
  values (p_runner_id, 'adjustment', round(p_amount, 2), btrim(p_note), auth.uid())
  returning * into v_row;
  return v_row;
end;
$$;

alter table public.runner_ledger enable row level security;
alter table public.commission_payments enable row level security;

create policy "ledger: runner reads own" on public.runner_ledger for select to authenticated
  using (runner_id = (select auth.uid()));
create policy "ledger: campus admins read" on public.runner_ledger for select to authenticated
  using (exists (select 1 from public.runner_profiles r
                 where r.id = runner_id and public.is_campus_admin(r.campus_id)));
create policy "payments: runner reads own" on public.commission_payments for select to authenticated
  using (runner_id = (select auth.uid()));
create policy "payments: campus admins read" on public.commission_payments for select to authenticated
  using (exists (select 1 from public.runner_profiles r
                 where r.id = runner_id and public.is_campus_admin(r.campus_id)));

revoke all on public.runner_ledger, public.commission_payments from anon, authenticated;
grant select on public.runner_ledger, public.commission_payments to authenticated;

revoke execute on function public.runner_balance(uuid)                 from public, anon, authenticated;
revoke execute on function public.runner_debt_limit(uuid)              from public, anon, authenticated;
revoke execute on function public.ledger_on_delivery()                 from public, anon, authenticated;
revoke execute on function public.confirm_commission_payment(text, bigint, text, timestamptz) from public, anon, authenticated;
revoke execute on function public.fail_commission_payment(text, text)  from public, anon, authenticated;
grant  execute on function public.confirm_commission_payment(text, bigint, text, timestamptz) to service_role;
grant  execute on function public.fail_commission_payment(text, text)  to service_role;
revoke execute on function public.my_wallet()                          from public, anon;
grant  execute on function public.my_wallet()                          to authenticated;
revoke execute on function public.start_commission_payment(numeric)    from public, anon;
grant  execute on function public.start_commission_payment(numeric)    to authenticated;
revoke execute on function public.admin_adjust_ledger(uuid, numeric, text) from public, anon;
grant  execute on function public.admin_adjust_ledger(uuid, numeric, text) to authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- PUSH
-- ════════════════════════════════════════════════════════════════════════════
create table public.push_tokens (
  token       text primary key check (char_length(token) between 20 and 4096),
  user_id     uuid not null references public.profiles (id) on delete cascade,
  app         text not null check (app in ('user', 'runner')),
  platform    text not null default 'android' check (platform in ('android', 'ios')),
  updated_at  timestamptz not null default now()
);

create index push_tokens_user_idx on public.push_tokens (user_id, app);

alter table public.push_tokens enable row level security;
create policy "push tokens: read own" on public.push_tokens for select to authenticated
  using (user_id = (select auth.uid()));
revoke all on public.push_tokens from anon, authenticated;
grant select on public.push_tokens to authenticated;

-- A phone signs in: its token now belongs to this user (and app).
create function public.register_push_token(p_token text, p_app text, p_platform text default 'android')
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Not signed in' using errcode = '42501';
  end if;
  insert into public.push_tokens (token, user_id, app, platform, updated_at)
  values (p_token, auth.uid(), p_app, coalesce(p_platform, 'android'), now())
  on conflict (token) do update
    set user_id = excluded.user_id, app = excluded.app, platform = excluded.platform, updated_at = now();
end;
$$;

create function public.unregister_push_token(p_token text)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.push_tokens where token = p_token and user_id = auth.uid();
$$;

revoke execute on function public.register_push_token(text, text, text) from public, anon;
grant  execute on function public.register_push_token(text, text, text) to authenticated;
revoke execute on function public.unregister_push_token(text)           from public, anon;
grant  execute on function public.unregister_push_token(text)           to authenticated;

-- Where the push Edge Function lives and the secret it expects. Not reachable
-- from the apps (the `private` schema isn't exposed by the API).
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;
create table if not exists private.settings (
  key   text primary key,
  value text not null
);
revoke all on private.settings from public, anon, authenticated;

-- Queue a push (pg_net sends it after the transaction commits).
-- Never fails the caller: no settings / no pg_net → silently skipped.
create function private.send_push(p_user_id uuid, p_app text, p_payload jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_url text;
  v_secret text;
begin
  if p_user_id is null then return; end if;
  select value into v_url from private.settings where key = 'functions_url';
  select value into v_secret from private.settings where key = 'push_secret';
  if v_url is null or v_secret is null or to_regnamespace('net') is null then
    return;
  end if;
  perform net.http_post(
    url := rtrim(v_url, '/') || '/push',
    body := jsonb_build_object('user_id', p_user_id, 'app', p_app) || p_payload,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-secret', v_secret),
    timeout_milliseconds := 5000
  );
exception when others then
  raise warning 'push skipped: %', sqlerrm;
end;
$$;

revoke execute on function private.send_push(uuid, text, jsonb) from public, anon, authenticated;

-- Runner rung / no longer rung / counter-offer made.
create function private.push_on_offer()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  o public.orders;
begin
  select * into o from public.orders where id = new.order_id;
  if not found then return new; end if;

  if new.status = 'ringing' and (tg_op = 'INSERT' or old.status is distinct from 'ringing') then
    perform private.send_push(new.runner_id, 'runner', jsonb_build_object(
      'kind', 'ring',
      'order_id', o.id,
      'expires_at', new.expires_at,
      'title', 'New order · ' || to_char(o.suggested_fee, 'FM"GH₵"999990.00'),
      'body', left(o.description, 120) || ' → ' || o.dropoff_label
    ));
  elsif tg_op = 'UPDATE' and old.status = 'ringing' and new.status <> 'ringing' then
    perform private.send_push(new.runner_id, 'runner', jsonb_build_object(
      'kind', 'ring_end', 'order_id', o.id));
  end if;

  if tg_op = 'UPDATE' and new.status = 'countered' and old.status is distinct from 'countered' then
    perform private.send_push(o.customer_id, 'user', jsonb_build_object(
      'kind', 'countered',
      'order_id', o.id,
      'title', 'Counter-offer: ' || to_char(new.counter_fee, 'FM"GH₵"999990.00'),
      'body', 'A runner will take order #' || o.number || ' for this fee. Tap to accept.'
    ));
  end if;
  return new;
end;
$$;

create trigger order_offers_push after insert or update of status on public.order_offers
  for each row execute function private.push_on_offer();

-- Order moved along: tell the other side.
create function private.push_on_order()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_runner text;
  v_title text;
  v_body text;
begin
  if new.status is not distinct from old.status then return new; end if;
  select split_part(full_name, ' ', 1) into v_runner from public.profiles where id = new.runner_id;
  v_runner := coalesce(nullif(v_runner, ''), 'Your runner');

  case new.status
    when 'accepted' then
      v_title := v_runner || ' is on it';
      v_body := 'Order #' || new.number || ' has a runner. Fee ' || to_char(coalesce(new.fee, new.suggested_fee), 'FM"GH₵"999990.00') || '.';
    when 'on_the_way' then
      v_title := 'Picked up';
      v_body := v_runner || ' is bringing order #' || new.number || ' to you.';
    when 'arrived' then
      v_title := v_runner || ' is here';
      v_body := 'Meet them at ' || new.dropoff_label || '. Have ' ||
                to_char(coalesce(new.item_cost, new.item_budget) + coalesce(new.fee, new.suggested_fee), 'FM"GH₵"999990.00') || ' ready.';
    when 'delivered' then
      v_title := 'Delivered';
      v_body := 'Order #' || new.number || ' is done. Thanks for using RunIt!';
    when 'expired' then
      v_title := 'No runner took it';
      v_body := 'Order #' || new.number || ' expired. Try again in a few minutes.';
    when 'pending' then
      if old.status = 'accepted' then
        v_title := 'Finding another runner';
        v_body := 'Your runner couldn’t do order #' || new.number || '. We’re ringing others.';
      end if;
    when 'cancelled' then
      -- Customer cancelled while a runner was assigned → tell the runner.
      if old.runner_id is not null and new.cancelled_by is distinct from old.runner_id then
        perform private.send_push(old.runner_id, 'runner', jsonb_build_object(
          'kind', 'cancelled', 'order_id', new.id,
          'title', 'Order #' || new.number || ' was cancelled',
          'body', coalesce(new.cancel_reason, 'The customer cancelled it. You’re free for the next one.')));
      end if;
      if new.cancelled_by is distinct from new.customer_id then
        v_title := 'Order cancelled';
        v_body := coalesce(new.cancel_reason, 'Order #' || new.number || ' was cancelled.');
      end if;
    else
      null;
  end case;

  if v_title is not null then
    perform private.send_push(new.customer_id, 'user', jsonb_build_object(
      'kind', new.status::text, 'order_id', new.id, 'title', v_title, 'body', v_body));
  end if;
  return new;
end;
$$;

create trigger orders_push after update of status on public.orders
  for each row execute function private.push_on_order();

revoke execute on function private.push_on_offer() from public, anon, authenticated;
revoke execute on function private.push_on_order() from public, anon, authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- REALTIME: the wallet updates live when a payment lands.
-- ════════════════════════════════════════════════════════════════════════════
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.runner_ledger, public.commission_payments;
  end if;
end;
$$;

-- pg_net (needed for push). Ignored where it isn't available.
do $$
begin
  create extension if not exists pg_net;
exception when others then
  raise notice 'pg_net not available (%). Push notifications stay off.', sqlerrm;
end;
$$;
