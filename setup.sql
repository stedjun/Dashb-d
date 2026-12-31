-- Dachbòd by Batisè: installation (run once, in a NEW Supabase project)
begin;
set check_function_bodies = off;
create extension if not exists pgcrypto with schema extensions;
create extension if not exists pg_cron;

create table public.settings (
  id int primary key default 1 check (id = 1),
  business_name text not null default 'Biznis mwen',
  timezone text not null default 'America/Port-au-Prince',
  setup_code text default replace(gen_random_uuid()::text, '-', '')
);
insert into public.settings default values;

create function public.tz() returns text language sql stable security definer set search_path to 'public'
as $$ select timezone from public.settings $$;

CREATE TABLE public.activity_logs (
    id bigint NOT NULL,
    entry_text text NOT NULL,
    amount_htg integer DEFAULT 0 NOT NULL,
    category text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    item_type text,
    item_id text,
    qty integer
);

ALTER TABLE public.activity_logs ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.activity_logs_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE public.app_version (
    id integer NOT NULL,
    n bigint DEFAULT 0 NOT NULL
);

CREATE TABLE public.backups (
    day date NOT NULL,
    data jsonb NOT NULL
);

CREATE TABLE public.boissons (
    id text NOT NULL,
    name text NOT NULL,
    price integer DEFAULT 0 NOT NULL,
    stock integer DEFAULT 0 NOT NULL,
    low_at integer DEFAULT 5 NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.employees (
    name text NOT NULL,
    pass_hash text NOT NULL,
    is_admin boolean DEFAULT false NOT NULL,
    perms text[] DEFAULT '{sell,credit,purchase}'::text[] NOT NULL
);

CREATE TABLE public.history_archive (
    id bigint NOT NULL,
    deleted_at timestamp with time zone DEFAULT now() NOT NULL,
    data jsonb NOT NULL
);

CREATE SEQUENCE public.history_archive_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.history_archive_id_seq OWNED BY public.history_archive.id;

CREATE TABLE public.login_fails (
    name text NOT NULL,
    n integer DEFAULT 0 NOT NULL,
    locked_until timestamp with time zone
);

CREATE TABLE public.price_log (
    kind text,
    item_id text,
    price integer,
    until timestamp with time zone DEFAULT now()
);

CREATE TABLE public.sale_ids (
    uid uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.services (
    id text NOT NULL,
    name text NOT NULL,
    price integer DEFAULT 0 NOT NULL,
    count_today integer DEFAULT 0 NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.sessions (
    token uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.treasury_moves (
    id bigint NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    kind text NOT NULL,
    amount numeric NOT NULL,
    note text DEFAULT ''::text NOT NULL,
    actor text DEFAULT ''::text NOT NULL,
    hidden boolean DEFAULT false NOT NULL,
    purged boolean DEFAULT false NOT NULL
);

CREATE SEQUENCE public.treasury_moves_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.treasury_moves_id_seq OWNED BY public.treasury_moves.id;

ALTER TABLE ONLY public.history_archive ALTER COLUMN id SET DEFAULT nextval('public.history_archive_id_seq'::regclass);

ALTER TABLE ONLY public.treasury_moves ALTER COLUMN id SET DEFAULT nextval('public.treasury_moves_id_seq'::regclass);

ALTER TABLE public.activity_logs
    ADD CONSTRAINT activity_logs_category_check CHECK ((category = ANY (ARRAY['boisson'::text, 'service'::text, 'credit'::text, 'paid_credit'::text, 'reset'::text, 'cancelled'::text]))) NOT VALID;

ALTER TABLE ONLY public.activity_logs
    ADD CONSTRAINT activity_logs_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.app_version
    ADD CONSTRAINT app_version_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.backups
    ADD CONSTRAINT backups_pkey PRIMARY KEY (day);

ALTER TABLE ONLY public.boissons
    ADD CONSTRAINT boissons_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.employees
    ADD CONSTRAINT employees_pkey PRIMARY KEY (name);

ALTER TABLE ONLY public.history_archive
    ADD CONSTRAINT history_archive_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.login_fails
    ADD CONSTRAINT login_fails_pkey PRIMARY KEY (name);

ALTER TABLE ONLY public.sale_ids
    ADD CONSTRAINT sale_ids_pkey PRIMARY KEY (uid);

ALTER TABLE ONLY public.services
    ADD CONSTRAINT services_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.sessions
    ADD CONSTRAINT sessions_pkey PRIMARY KEY (token);

ALTER TABLE ONLY public.treasury_moves
    ADD CONSTRAINT treasury_moves_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.sessions
    ADD CONSTRAINT sessions_name_fkey FOREIGN KEY (name) REFERENCES public.employees(name) ON DELETE CASCADE;

ALTER TABLE public.activity_logs ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.app_version ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.backups ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.boissons ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.employees ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.history_archive ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.login_fails ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.price_log ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.sale_ids ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.services ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.sessions ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.treasury_moves ENABLE ROW LEVEL SECURITY;

CREATE FUNCTION public.app_data(p_token uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  perform public.who(p_token);
  return jsonb_build_object(
    'boissons', (select coalesce(jsonb_agg(to_jsonb(b) order by b.name), '[]') from public.boissons b),
    'services', (select coalesce(jsonb_agg(to_jsonb(s) order by s.name), '[]') from public.services s),
    'logs', (select coalesce(jsonb_agg(to_jsonb(l) order by l.created_at desc), '[]')
             from (select * from public.activity_logs order by created_at desc limit 1000) l));
end $$;

CREATE FUNCTION public.backup_data() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select jsonb_build_object(
    'made_at', now(),
    'boissons', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.boissons x),
    'services', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.services x),
    'activity_logs', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.activity_logs x),
    'treasury_moves', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.treasury_moves x),
    'employees', (select coalesce(jsonb_agg(jsonb_build_object('name', name, 'is_admin', is_admin)), '[]') from public.employees))
$$;

CREATE FUNCTION public.bump_version() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  update public.app_version set n = n + 1 where id = 1;
  begin
    perform realtime.send('{}'::jsonb, 'changed', 'shop', false);
  exception when others then
    raise warning 'instant signal failed: %', sqlerrm;  -- never block a sale
  end;
  return null;
end $$;

CREATE FUNCTION public.can(p_name text, p_perm text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select exists (select 1 from public.employees
    where name = p_name and (is_admin or p_perm = any(perms)))
$$;

CREATE FUNCTION public.cancel_sale(p_token uuid, p_id text, p_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $_$
declare
  v_me text := public.who(p_token);
  v_log public.activity_logs;
  v_type text; v_item text; v_qty int; v_name text;
begin
  if not public.can(v_me, 'cancel') then raise exception 'DENIED'; end if;
  select * into v_log from public.activity_logs where id::text = p_id for update;
  if not found or v_log.category not in ('boisson', 'service', 'credit', 'paid_credit') then raise exception 'NOT_FOUND'; end if;

  v_type := v_log.item_type; v_item := v_log.item_id;
  v_qty := coalesce(v_log.qty, substring(v_log.entry_text from '(\d+) ×')::int, 1);
  if v_item is null then
    -- Older sales: find the item by its name
    v_name := regexp_replace(v_log.entry_text, '^.*?\d+ × ', '');
    if v_log.entry_text ~ '^(KREDI|PEYE):' then v_name := regexp_replace(v_name, ' — .*$', '');
    else v_name := regexp_replace(v_name, ' \([^()]*\)$', ''); end if;
    select id::text into v_item from public.boissons where name = v_name;
    if v_item is not null then v_type := 'boisson';
    else select id::text into v_item from public.services where name = v_name; v_type := 'service'; end if;
  end if;

  if v_type = 'boisson' then
    update public.boissons set stock = stock + v_qty, updated_at = now() where id::text = v_item;
  elsif (v_log.created_at at time zone public.tz())::date = (now() at time zone public.tz())::date then
    update public.services set count_today = greatest(count_today - v_qty, 0), updated_at = now() where id::text = v_item;
  end if;

  -- Only take money back if this sale was actually counted in the treasury
  if v_log.category <> 'credit' and (exists (select 1 from public.treasury_moves p where p.purged and p.kind in ('sale', 'credit')
          and (p.created_at at time zone public.tz())::date >= (v_log.created_at at time zone public.tz())::date
          and (v_log.category = 'paid_credit' or (p.created_at at time zone public.tz())::date = (v_log.created_at at time zone public.tz())::date))
        or exists (select 1 from public.treasury_moves m
      where m.kind in ('sale', 'credit') and m.note = v_log.entry_text and m.amount = v_log.amount_htg
        and (v_log.category = 'paid_credit' or m.created_at between v_log.created_at - interval '1 minute' and v_log.created_at + interval '1 minute'))) then
    insert into public.treasury_moves (kind, amount, note, actor)
    values ('cancel', -v_log.amount_htg, concat_ws(' — ', v_log.entry_text, nullif(trim(p_reason), '')), v_me);
  end if;

  update public.activity_logs a set category = 'cancelled',
    entry_text = 'ANILE: ' || a.entry_text || ' [' || concat_ws(' — ', nullif(trim(p_reason), ''), v_me) || ']'
    where a.id::text = p_id returning * into v_log;
  return to_jsonb(v_log);
end;
$_$;

CREATE FUNCTION public.clean_text() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
begin
  new.entry_text := translate(new.entry_text, '<>"''&\', '‹›”’+/');
  return new;
end $$;

CREATE FUNCTION public.daily_recap(p_day date DEFAULT ((now() AT TIME ZONE public.tz()))::date) RETURNS text
    LANGUAGE sql STABLE
    AS $_$
with j as (
  select entry_text, amount_htg, category,
         created_at at time zone public.tz() as t,
         coalesce(substring(entry_text from '\(([^()]*)\)$'), '?') as moun,
         coalesce(substring(entry_text from '(\d+) ×')::int, 1) as qty
  from public.activity_logs
  where (created_at at time zone public.tz())::date = p_day
    and category in ('boisson', 'service', 'credit', 'paid_credit')
)
select concat_ws(E'\n',
  '*' || (select business_name from public.settings) || ' — Rezime ' || to_char(p_day, 'DD/MM/YYYY') || '*',
  '',
  '*Total kòb ki rantre jodia:* ' || (select coalesce(sum(amount_htg), 0) from j where category <> 'credit') || ' HTG',
  '• Bwason: ' || (select coalesce(sum(amount_htg), 0) || ' HTG (' || coalesce(sum(qty), 0) || ')' from j where category = 'boisson'),
  '• Sèvis: ' || (select coalesce(sum(amount_htg), 0) || ' HTG (' || coalesce(sum(qty), 0) || ')' from j where category = 'service'),
  '• Kredi ki peye: ' || (select coalesce(sum(amount_htg), 0) from j where category = 'paid_credit') || ' HTG',
  '• Nouvo kredi (ki poko peye): ' || (select coalesce(sum(amount_htg), 0) from j where category = 'credit') || ' HTG',
  '',
  '*Lajan chak anplwaye fè* (kredi poko peye pa ladan l)',
  coalesce((select string_agg('• ' || moun || ': ' || s || ' HTG', E'\n' order by s desc)
    from (select moun, sum(amount_htg) s from j where category <> 'credit' group by moun) x), '• Anyen'),
  '',
  '*Tout sa ki vann jodia*',
  coalesce((select string_agg('• ' || to_char(t, 'HH24:MI') || ' — ' ||
      regexp_replace(entry_text, '^(Sèvis|KREDI|PEYE):', '\1 :') || ' : ' || amount_htg || ' HTG', E'\n' order by t) from j), '• Anyen'),
  '',
  '*Tout kredi ki poko peye*',
  coalesce((select string_agg('• ' || to_char(created_at at time zone public.tz(), 'DD/MM') || ' — ' ||
      regexp_replace(entry_text, '^KREDI:\s*', '') || ' : ' || amount_htg || ' HTG', E'\n' order by created_at)
    from public.activity_logs where category = 'credit'), '• Okenn'),
  '',
  '*Stòk bwason ki rete*',
  coalesce((select string_agg('• ' || name || ': ' || stock ||
      case when stock <= 0 then ' (Fini)' when stock <= low_at then ' (prèske fini)' else '' end, E'\n' order by name)
    from public.boissons), '• Anyen')
);
$_$;

CREATE FUNCTION public.daily_recap_admin(p_admin text, p_pass text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'extensions'
    AS $$
begin
  if not (public.valid_secret(p_admin, p_pass) and public.can(p_admin, 'cash')) then
    raise exception 'ADMIN';
  end if;
  return concat_ws(E'\n', public.daily_recap(), public.treasury_text());
end;
$$;

CREATE FUNCTION public.data_version(p_token uuid) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  perform public.who(p_token);
  return (select n from public.app_version where id = 1);
end $$;

CREATE FUNCTION public.delete_employee(p_admin text, p_admin_pass text, p_name text) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'extensions'
    AS $$
begin
  if not (public.valid_secret(p_admin, p_admin_pass) and public.can(p_admin, 'staff')) then
    raise exception 'ADMIN';
  end if;
  if public.is_owner(p_name) then raise exception 'OWNER'; end if;
  if not public.is_owner(p_admin) and exists (select 1 from public.employees t, public.employees a
      where t.name = p_name and a.name = p_admin and not t.perms <@ a.perms) then
    raise exception 'HIGHER';
  end if;
  delete from public.employees where name = p_name;
  if not found then return false; end if;
  delete from public.sessions where name = p_name;
  return true;
end $$;

CREATE FUNCTION public.delete_history(p_token uuid) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare n int;
begin
  -- Owner only, with a password typed in the last 2 minutes
  if not public.is_owner(public.who(p_token))
     or not exists (select 1 from public.sessions where token = p_token and created_at > now() - interval '2 minutes') then
    raise exception 'DENIED';
  end if;
  -- Unpaid credits stay: that money is still owed
  with gone as (delete from public.activity_logs where category <> 'credit' returning *)
  insert into public.history_archive (data) select to_jsonb(gone) from gone;
  get diagnostics n = row_count;
  return n;
end;
$$;

CREATE FUNCTION public.delete_item(p_admin text, p_pass text, p_type text, p_id text) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'extensions'
    AS $_$
declare
  t text := case p_type when 'boisson' then 'boissons' when 'service' then 'services' end;
  n int;
begin
  if not (public.valid_secret(p_admin, p_pass) and public.can(p_admin, 'items')) then
    raise exception 'ADMIN';
  end if;
  if t is null then raise exception 'NAME'; end if;
  execute format('delete from public.%I where id::text = $1', t) using p_id;
  get diagnostics n = row_count;
  return n > 0;
end;
$_$;

CREATE FUNCTION public.delete_treasury_history(p_token uuid) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare n int;
begin
  -- Owner only, with a password typed in the last 2 minutes
  if not public.is_owner(public.who(p_token))
     or not exists (select 1 from public.sessions where token = p_token and created_at > now() - interval '2 minutes') then
    raise exception 'DENIED';
  end if;
  update public.treasury_moves set hidden = true where not hidden;
  get diagnostics n = row_count;
  return n;
end;
$$;

CREATE FUNCTION public.drop_sessions() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$ begin delete from public.sessions where name = new.name; return new; end $$;

CREATE FUNCTION public.employee_names() RETURNS SETOF text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$ select name from public.employees order by is_admin desc, name $$;

CREATE FUNCTION public.export_backup(p_token uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare v_me text := public.who(p_token);
begin
  if not public.can(v_me, 'backup') then raise exception 'DENIED'; end if;
  return public.backup_data();
end;
$$;

CREATE FUNCTION public.list_permissions(p_token uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if not public.is_owner(public.who(p_token)) then raise exception 'DENIED'; end if;
  return (select jsonb_object_agg(name, to_jsonb(perms)) from public.employees);
end $$;

CREATE FUNCTION public.list_purchases(p_name text, p_pass text) RETURNS TABLE(created_at timestamp with time zone, amount numeric, note text, actor text)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'extensions'
    AS $$
begin
  if not (public.valid_secret(p_name, p_pass) and (public.can(p_name, 'purchase') or public.can(p_name, 'cash'))) then
    raise exception 'LOGIN';
  end if;
  return query select m.created_at, -m.amount, m.note, m.actor
    from public.treasury_moves m where m.kind = 'purchase' and not m.hidden order by m.id desc limit 100;
end;
$$;

CREATE FUNCTION public.log_price() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if old.price is distinct from new.price then
    insert into public.price_log (kind, item_id, price) values (tg_argv[0], old.id::text, old.price);
  end if;
  return new;
end $$;

CREATE FUNCTION public.login(p_name text, p_pass text) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'extensions'
    AS $$
declare v_token uuid; v_fail public.login_fails;
begin
  if not exists (select 1 from public.employees where name = p_name) then return null; end if;
  insert into public.login_fails (name) values (p_name) on conflict (name) do nothing;
  select * into v_fail from public.login_fails where name = p_name for update;
  if v_fail.locked_until > now() then raise exception 'LOCKED'; end if;

  if not exists (select 1 from public.employees where name = p_name and pass_hash = crypt(p_pass, pass_hash)) then
    update public.login_fails set
      n = case when n >= 4 then 0 else n + 1 end,
      locked_until = case when n >= 4 then now() + interval '15 minutes' end
    where name = p_name;
    return null;
  end if;

  delete from public.login_fails where name = p_name;
  delete from public.sessions where created_at < now() - interval '8 days';
  insert into public.sessions (name) values (p_name) returning token into v_token;
  return v_token;
end;
$$;

CREATE FUNCTION public.my_permissions(p_token uuid) RETURNS text[]
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select perms from public.employees where name = public.who(p_token)
$$;

CREATE FUNCTION public.my_recap(p_token uuid) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  perform public.who(p_token);
  return public.daily_recap();
end $$;

CREATE FUNCTION public.nightly_backup() RETURNS void
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  insert into public.backups (day, data) values ((now() at time zone public.tz())::date, public.backup_data())
  on conflict (day) do update set data = excluded.data;
  delete from public.backups where day < current_date - 30;
$$;

CREATE FUNCTION public.pay_credit(p_token uuid, p_id text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare v_row jsonb;
begin
  if not public.can(public.who(p_token), 'credit') then raise exception 'DENIED'; end if;
  update public.activity_logs a set category = 'paid_credit', entry_text = regexp_replace(a.entry_text, '^KREDI:\s*', 'PEYE: ')
    where a.id::text = p_id and a.category = 'credit' returning to_jsonb(a) into v_row;
  if v_row is null then raise exception 'NOT_FOUND'; end if;
  return v_row;
end;
$$;

CREATE FUNCTION public.price_ok(p_type text, p_id text, p_price numeric) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with now_price as (
    select price from public.boissons where p_type = 'boisson' and id::text = p_id
    union all
    select price from public.services where p_type = 'service' and id::text = p_id)
  select not exists (select 1 from now_price)  -- deleted item: the normal error handles it
    or exists (select 1 from now_price where price = p_price)
    or exists (select 1 from public.price_log
         where kind = p_type and item_id = p_id and price = p_price
           and until > now() - interval '8 days')
$$;

CREATE FUNCTION public.record_purchase(p_name text, p_pass text, p_amount numeric, p_note text) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'extensions'
    AS $$
begin
  if not (public.valid_secret(p_name, p_pass) and public.can(p_name, 'purchase')) then
    raise exception 'LOGIN';
  end if;
  if p_amount is null or p_amount <= 0 or trim(coalesce(p_note, '')) = '' then raise exception 'AMOUNT'; end if;
  insert into public.treasury_moves (kind, amount, note, actor) values ('purchase', -p_amount, trim(p_note), p_name);
  -- Returns no balance: employees must not see the treasury
  return true;
end;
$$;

CREATE FUNCTION public.record_sale_offline(p_uid uuid, p_type text, p_id text, p_qty integer, p_credit boolean, p_client text, p_actor text, p_price numeric, p_at timestamp with time zone) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_b public.boissons;
  v_s public.services;
  v_log public.activity_logs;
  v_item jsonb;
  v_table text;
  v_name text;
  v_at timestamptz := least(coalesce(p_at, now()), now());
  v_today boolean;
begin
  if p_type is null or p_type not in ('boisson', 'service') or p_qty is null or p_qty < 1 or p_price is null or p_price < 0 then
    raise exception 'BAD_TYPE';
  end if;

  -- The same sale sent twice is recorded once
  insert into public.sale_ids (uid) values (p_uid) on conflict do nothing;
  if not found then return jsonb_build_object('duplicate', true); end if;

  v_today := (v_at at time zone public.tz())::date = (now() at time zone public.tz())::date;

  if p_type = 'boisson' then
    -- The sale already happened: stock may go below zero, which means "recount"
    update public.boissons set stock = stock - p_qty, updated_at = now() where id::text = p_id returning * into v_b;
    if not found then raise exception 'NOT_FOUND'; end if;
    v_table := 'boissons'; v_item := to_jsonb(v_b); v_name := v_b.name;
  else
    update public.services set count_today = count_today + case when v_today then p_qty else 0 end, updated_at = now()
      where id::text = p_id returning * into v_s;
    if not found then raise exception 'NOT_FOUND'; end if;
    v_table := 'services'; v_item := to_jsonb(v_s); v_name := v_s.name;
  end if;

  insert into public.activity_logs (entry_text, amount_htg, category, created_at)
  values (
    case
      when p_credit then format('KREDI: %s × %s — %s (%s)', p_qty, v_name, coalesce(nullif(p_client, ''), 'Kliyan'), p_actor)
      when p_type = 'boisson' then format('Vann %s × %s (%s)', p_qty, v_name, p_actor)
      else format('Sèvis: %s × %s (%s)', p_qty, v_name, p_actor)
    end,
    p_price * p_qty,
    case when p_credit then 'credit' else p_type end,
    v_at
  )
  returning * into v_log;

  return jsonb_build_object('table', v_table, 'item', v_item, 'log', to_jsonb(v_log));
end;
$$;

CREATE FUNCTION public.reset_day(p_token uuid) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare v_me text := public.who(p_token);
begin
  if not public.can(v_me, 'reset') then raise exception 'DENIED'; end if;
  delete from public.activity_logs
    where (created_at at time zone public.tz())::date = (now() at time zone public.tz())::date
      and category not in ('credit', 'cancelled');
  update public.services set count_today = 0, updated_at = now() where id is not null;
  return true;
end;
$$;

CREATE FUNCTION public.save_employee(p_admin text, p_admin_pass text, p_name text, p_pass text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'extensions'
    AS $$
declare
  v_name text := trim(p_name);
  v_owner boolean := public.is_owner(p_admin);
  v_mine text[];
  v_theirs text[];
  v_new boolean;
begin
  if not (public.valid_secret(p_admin, p_admin_pass) and public.can(p_admin, 'staff')) then
    raise exception 'ADMIN';
  end if;
  if v_name is null or v_name = '' or v_name ~ '[()<>"]' then raise exception 'NAME'; end if;
  if public.is_owner(v_name) and not v_owner then raise exception 'OWNER'; end if;
  if p_pass is null or length(p_pass) < 6 then raise exception 'PASS'; end if;
  select perms into v_mine from public.employees where name = p_admin;
  select perms into v_theirs from public.employees where name = v_name;
  v_new := not found;
  -- Nobody can take over an account that has more rights than their own
  if not v_owner and not v_new and not v_theirs <@ v_mine then raise exception 'HIGHER'; end if;
  insert into public.employees (name, pass_hash, perms)
  values (v_name, crypt(p_pass, gen_salt('bf')),
    array(select x from unnest('{sell,credit,purchase}'::text[]) x where v_owner or x = any(v_mine)))
  on conflict (name) do update set pass_hash = excluded.pass_hash;
  return case when v_new then 'new' else 'updated' end;
end $$;

CREATE FUNCTION public.save_item(p_admin text, p_pass text, p_type text, p_id text, p_name text, p_price integer, p_stock integer, p_low integer) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'extensions'
    AS $_$
declare
  t text := case p_type when 'boisson' then 'boissons' when 'service' then 'services' end;
  v_name text := trim(coalesce(p_name, ''));
  obj jsonb;
  cols text;
  id_type text;
  id_auto boolean;
  n int;
  taken boolean;
begin
  if not (public.valid_secret(p_admin, p_pass) and public.can(p_admin, 'items')) then
    raise exception 'ADMIN';
  end if;
  if t is null or v_name = '' or v_name ~ '[<>"]' then raise exception 'NAME'; end if;
  if p_price is null or p_price < 0 or coalesce(p_stock, 0) < 0 or coalesce(p_low, 0) < 0 then raise exception 'NUMBER'; end if;

  execute format('select exists (select 1 from public.%I where lower(trim(name)) = lower($1) and id::text is distinct from $2)', t)
    into taken using v_name, p_id;
  if taken then raise exception 'TAKEN'; end if;

  if p_id is not null then
    execute format('update public.%I set name = $1, price = $2, updated_at = now() where id::text = $3', t) using v_name, p_price, p_id;
    get diagnostics n = row_count;
    if n = 0 then raise exception 'NOT_FOUND'; end if;
    if t = 'boissons' then
      update public.boissons set low_at = coalesce(p_low, low_at) where id::text = p_id;
    end if;
    return 'updated';
  end if;

  obj := jsonb_build_object('name', v_name, 'price', p_price, 'updated_at', now());
  if t = 'boissons' then
    obj := obj || jsonb_build_object('stock', coalesce(p_stock, 0), 'low_at', coalesce(p_low, 5));
  else
    obj := obj || '{"count_today": 0}';
  end if;

  select data_type, (column_default is not null or is_identity = 'YES') into id_type, id_auto
    from information_schema.columns where table_schema = 'public' and table_name = t and column_name = 'id';
  if not id_auto then
    if id_type in ('integer', 'bigint', 'smallint') then
      execute format('select jsonb_build_object(''id'', coalesce(max(id), 0) + 1) || $1 from public.%I', t) into obj using obj;
    else
      obj := obj || jsonb_build_object('id', gen_random_uuid()::text);
    end if;
  end if;

  select string_agg(quote_ident(k), ',') into cols from jsonb_object_keys(obj) k;
  execute format('insert into public.%I (%s) select %s from jsonb_populate_record(null::public.%I, $1)', t, cols, cols, t) using obj;
  return 'new';
end;
$_$;

CREATE FUNCTION public.session_ok(p_name text, p_token text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$ select public.valid_secret(p_name, p_token) $$;

CREATE FUNCTION public.set_permission(p_token uuid, p_name text, p_perm text, p_on boolean) RETURNS text[]
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare v text[];
begin
  if not public.is_owner(public.who(p_token)) then raise exception 'DENIED'; end if;
  if p_perm is null or p_on is null or p_perm <> all
     ('{sell,credit,purchase,stock,price,items,cancel,reset,cash,staff,backup,others}'::text[]) then
    raise exception 'BAD_TYPE';
  end if;
  update public.employees set perms = case when p_on
      then array_append(array_remove(perms, p_perm), p_perm)
      else array_remove(perms, p_perm) end
    where name = p_name and not is_admin returning perms into v;
  if not found then raise exception 'NOT_FOUND'; end if;
  return v;
end $$;

CREATE FUNCTION public.set_price(p_token uuid, p_type text, p_id text, p_price integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare v_me text := public.who(p_token); v_row jsonb;
begin
  if not public.can(v_me, 'price') then raise exception 'DENIED'; end if;
  if p_price is null or p_price < 0 then raise exception 'NUMBER'; end if;
  if p_type = 'boisson' then
    update public.boissons b set price = p_price, updated_at = now() where b.id::text = p_id returning to_jsonb(b) into v_row;
  else
    update public.services s set price = p_price, updated_at = now() where s.id::text = p_id returning to_jsonb(s) into v_row;
  end if;
  if v_row is null then raise exception 'NOT_FOUND'; end if;
  return v_row;
end;
$$;

CREATE FUNCTION public.set_stock(p_token uuid, p_id text, p_stock integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare v_me text := public.who(p_token); v_row jsonb;
begin
  if not public.can(v_me, 'stock') then raise exception 'DENIED'; end if;
  if p_stock is null or p_stock < 0 then raise exception 'NUMBER'; end if;
  update public.boissons b set stock = p_stock, updated_at = now() where b.id::text = p_id returning to_jsonb(b) into v_row;
  if v_row is null then raise exception 'NOT_FOUND'; end if;
  return v_row;
end;
$$;

CREATE FUNCTION public.sync_sale(p_token uuid, p_uid uuid, p_type text, p_id text, p_qty integer, p_credit boolean, p_client text, p_actor text, p_price numeric, p_at timestamp with time zone) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_me text := public.who(p_token);
  v_res jsonb;
begin
  -- Only an admin may send a sale made by someone else
  if p_actor <> v_me and not public.can(v_me, 'others') then
    raise exception 'SESSION';
  end if;
  if p_actor = v_me and not public.can(v_me, 'sell') then raise exception 'NO_SELL'; end if;
  if p_qty > 1000 or (not public.can(v_me, 'price') and not public.price_ok(p_type, p_id, p_price)) then
    raise exception 'BAD_TYPE';
  end if;
  p_at := greatest(coalesce(p_at, now()), now() - interval '8 days');
  v_res := public.record_sale_offline(p_uid, p_type, p_id, p_qty, p_credit, p_client, p_actor, p_price, p_at);
  if v_res ? 'log' then
    update public.activity_logs set item_type = p_type, item_id = p_id, qty = p_qty where id::text = v_res->'log'->>'id';
  end if;
  return v_res;
end;
$$;

CREATE FUNCTION public.trash_do(p_token uuid, p_action text, p_kind text, p_id text DEFAULT NULL::text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare n int := 0;
begin
  if not public.is_owner(public.who(p_token)) then raise exception 'DENIED'; end if;
  if p_kind is null or p_kind not in ('cash', 'sale') or (p_action = 'add' and p_id is null) then raise exception 'BAD_TYPE'; end if;
  -- Deleting for good needs a password typed in the last 2 minutes
  if p_action = 'purge' and not exists (select 1 from public.sessions where token = p_token and created_at > now() - interval '2 minutes') then
    raise exception 'DENIED';
  end if;

  if p_kind = 'cash' then
    if p_action = 'add' then
      update public.treasury_moves set hidden = true where id::text = p_id and not hidden;
    elsif p_action = 'restore' then
      update public.treasury_moves set hidden = false where hidden and not purged and (p_id is null or id::text = p_id);
    elsif p_action = 'purge' then
      -- The details are destroyed. One blank total per day and type stays, so the trezo amount does not change
      with gone as (delete from public.treasury_moves where hidden and not purged and (p_id is null or id::text = p_id) returning *)
      insert into public.treasury_moves (created_at, kind, amount, hidden, purged)
      select min(created_at), kind, sum(amount), true, true from gone
      group by (created_at at time zone public.tz())::date, kind;
    else raise exception 'BAD_TYPE';
    end if;
  elsif p_action = 'add' then
    with gone as (delete from public.activity_logs where id::text = p_id and category <> 'credit' returning *)
    insert into public.history_archive (data) select to_jsonb(gone) from gone;
  elsif p_action = 'restore' then
    perform set_config('app.restoring', '1', true);
    with back as (delete from public.history_archive where p_id is null or id::text = p_id returning data)
    insert into public.activity_logs overriding system value
    select r.* from back, lateral jsonb_populate_record(null::public.activity_logs, back.data) r
    on conflict do nothing;
    perform set_config('app.restoring', '', true);
  elsif p_action = 'purge' then
    delete from public.history_archive where p_id is null or id::text = p_id;
  else raise exception 'BAD_TYPE';
  end if;
  get diagnostics n = row_count;
  return n;
end;
$$;

CREATE FUNCTION public.trash_list(p_token uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if not public.is_owner(public.who(p_token)) then raise exception 'DENIED'; end if;
  return jsonb_build_object(
    'cash_total', (select count(*) from public.treasury_moves where hidden and not purged),
    'cash', (select coalesce(jsonb_agg(to_jsonb(m) order by m.id desc), '[]') from
      (select * from public.treasury_moves where hidden and not purged order by id desc limit 100) m),
    'sale_total', (select count(*) from public.history_archive),
    'sale', (select coalesce(jsonb_agg(to_jsonb(a) order by a.id desc), '[]') from
      (select * from public.history_archive order by id desc limit 100) a));
end;
$$;

CREATE FUNCTION public.treasury_add(p_admin text, p_pass text, p_kind text, p_amount numeric, p_note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'extensions'
    AS $$
declare
  v_delta numeric;
  v_old numeric;
  v_note text := coalesce(p_note, '');
begin
  if not (public.valid_secret(p_admin, p_pass) and public.can(p_admin, 'cash')) then
    raise exception 'ADMIN';
  end if;
  lock table public.treasury_moves in share row exclusive mode;
  if p_kind in ('salary', 'purchase') and p_amount > 0 then
    v_delta := -p_amount;
  elsif p_kind = 'adjust' and p_amount >= 0 then
    select coalesce(sum(amount), 0) into v_old from public.treasury_moves;
    v_delta := p_amount - v_old;
    v_note := trim(v_old || ' → ' || p_amount || ' HTG ' || v_note);
  else
    raise exception 'AMOUNT';
  end if;
  insert into public.treasury_moves (kind, amount, note, actor) values (p_kind, v_delta, v_note, p_admin);
  return public.treasury_view(p_admin, p_pass);
end;
$$;

CREATE FUNCTION public.treasury_from_sales() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if current_setting('app.restoring', true) = '1' then return new; end if;
  if (tg_op = 'INSERT' and new.category in ('boisson', 'service')) then
    insert into public.treasury_moves (created_at, kind, amount, note) values (new.created_at, 'sale', new.amount_htg, new.entry_text);
  elsif (tg_op = 'UPDATE' and old.category = 'credit' and new.category = 'paid_credit') then
    insert into public.treasury_moves (kind, amount, note) values ('credit', new.amount_htg, new.entry_text);
  end if;
  return new;
end;
$$;

CREATE FUNCTION public.treasury_text(p_day date DEFAULT ((now() AT TIME ZONE public.tz()))::date) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
with m as (
  select *, (created_at at time zone public.tz()) as t from public.treasury_moves
)
select concat_ws(E'\n',
  '',
  '*Trezò*',
  '• Kòmansman jounen an: ' || (select coalesce(sum(amount), 0) from m where t::date < p_day) || ' HTG',
  '• Lajan ki antre nan vant: ' || (select coalesce(sum(amount), 0) from m where t::date = p_day and kind = 'sale') || ' HTG',
  '• Kredi ki peye: ' || (select coalesce(sum(amount), 0) from m where t::date = p_day and kind = 'credit') || ' HTG',
  (select string_agg('• ' || to_char(t, 'HH24:MI') || ' — ' ||
      case kind when 'salary' then 'Peman' when 'purchase' then 'Acha' else 'Koreksyon' end ||
      ' : ' || note || ' (' || actor || ') : ' || case when amount > 0 then '+' else '' end || amount || ' HTG', E'\n' order by id)
    from m where t::date = p_day and kind not in ('sale', 'credit') and not purged),
  '• *Nan kès la: ' || (select coalesce(sum(amount), 0) from m where t::date <= p_day) || ' HTG*'
);
$$;

CREATE FUNCTION public.treasury_view(p_admin text, p_pass text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'extensions'
    AS $$
begin
  if not (public.valid_secret(p_admin, p_pass) and public.can(p_admin, 'cash')) then
    raise exception 'ADMIN';
  end if;
  return jsonb_build_object(
    'balance', (select coalesce(sum(amount), 0) from public.treasury_moves),
    'moves', (select coalesce(jsonb_agg(to_jsonb(m) order by m.id desc), '[]')
              from (select * from public.treasury_moves where not hidden order by id desc limit 200) m));
end;
$$;

CREATE FUNCTION public.valid_secret(p_name text, p_secret text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$ select exists (select 1 from public.sessions where name = p_name and token::text = p_secret and created_at > now() - interval '8 days') $$;

CREATE FUNCTION public.who(p_token uuid) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare v_name text;
begin
  select name into v_name from public.sessions where token = p_token and created_at > now() - interval '8 days';
  if v_name is null then raise exception 'SESSION'; end if;
  return v_name;
end;
$$;

CREATE TRIGGER bump AFTER INSERT OR DELETE OR UPDATE ON public.activity_logs FOR EACH STATEMENT EXECUTE FUNCTION public.bump_version();

CREATE TRIGGER bump AFTER INSERT OR DELETE OR UPDATE ON public.boissons FOR EACH STATEMENT EXECUTE FUNCTION public.bump_version();

CREATE TRIGGER bump AFTER INSERT OR DELETE OR UPDATE ON public.services FOR EACH STATEMENT EXECUTE FUNCTION public.bump_version();

CREATE TRIGGER clean_text BEFORE INSERT OR UPDATE ON public.activity_logs FOR EACH ROW EXECUTE FUNCTION public.clean_text();

CREATE TRIGGER employees_password AFTER UPDATE OF pass_hash ON public.employees FOR EACH ROW EXECUTE FUNCTION public.drop_sessions();

CREATE TRIGGER log_price BEFORE UPDATE ON public.boissons FOR EACH ROW EXECUTE FUNCTION public.log_price('boisson');

CREATE TRIGGER log_price BEFORE UPDATE ON public.services FOR EACH ROW EXECUTE FUNCTION public.log_price('service');

CREATE TRIGGER treasury_sales AFTER INSERT OR UPDATE ON public.activity_logs FOR EACH ROW EXECUTE FUNCTION public.treasury_from_sales();

create function public.is_owner(p_name text) returns boolean language sql stable security definer set search_path to 'public'
as $$ select exists (select 1 from public.employees where name = p_name and is_admin) $$;

create function public.needs_setup() returns boolean language sql stable security definer set search_path to 'public'
as $$ select not exists (select 1 from public.employees where is_admin) $$;

create function public.create_owner(p_code text, p_business text, p_name text, p_pass text) returns uuid
language plpgsql security definer set search_path to 'public', 'extensions'
as $$
declare v_name text := trim(coalesce(p_name, '')); v_token uuid;
begin
  -- The row lock stops two people from creating an owner at the same time
  perform 1 from public.settings where setup_code = p_code for update;
  if not found or not public.needs_setup() then raise exception 'CODE'; end if;
  if v_name = '' or v_name ~ '[()<>"]' then raise exception 'NAME'; end if;
  if p_pass is null or length(p_pass) < 6 then raise exception 'PASS'; end if;
  insert into public.employees (name, pass_hash, is_admin, perms)
  values (v_name, crypt(p_pass, gen_salt('bf')), true,
    '{sell,credit,purchase,stock,price,items,cancel,reset,cash,staff,backup,others}');
  update public.settings set setup_code = null,
    business_name = coalesce(nullif(trim(p_business), ''), business_name)
    where id = 1;
  insert into public.sessions (name) values (v_name) returning token into v_token;
  return v_token;
end $$;

insert into public.app_version (id, n) values (1, 0);

alter table public.activity_logs enable row level security;
alter table public.app_version enable row level security;
alter table public.backups enable row level security;
alter table public.boissons enable row level security;
alter table public.employees enable row level security;
alter table public.history_archive enable row level security;
alter table public.login_fails enable row level security;
alter table public.price_log enable row level security;
alter table public.sale_ids enable row level security;
alter table public.services enable row level security;
alter table public.sessions enable row level security;
alter table public.treasury_moves enable row level security;
alter table public.settings enable row level security;

-- Close everything, then open only what the app calls
revoke all on all tables in schema public from anon, authenticated;
revoke all on all sequences in schema public from anon, authenticated;
revoke all on all functions in schema public from public, anon, authenticated;
grant execute on function public.app_data(uuid) to anon, authenticated;
grant execute on function public.cancel_sale(uuid, text, text) to anon, authenticated;
grant execute on function public.daily_recap_admin(text, text) to anon, authenticated;
grant execute on function public.data_version(uuid) to anon, authenticated;
grant execute on function public.delete_employee(text, text, text) to anon, authenticated;
grant execute on function public.delete_history(uuid) to anon, authenticated;
grant execute on function public.delete_item(text, text, text, text) to anon, authenticated;
grant execute on function public.delete_treasury_history(uuid) to anon, authenticated;
grant execute on function public.employee_names() to anon, authenticated;
grant execute on function public.export_backup(uuid) to anon, authenticated;
grant execute on function public.list_permissions(uuid) to anon, authenticated;
grant execute on function public.list_purchases(text, text) to anon, authenticated;
grant execute on function public.login(text, text) to anon, authenticated;
grant execute on function public.my_permissions(uuid) to anon, authenticated;
grant execute on function public.my_recap(uuid) to anon, authenticated;
grant execute on function public.pay_credit(uuid, text) to anon, authenticated;
grant execute on function public.record_purchase(text, text, numeric, text) to anon, authenticated;
grant execute on function public.reset_day(uuid) to anon, authenticated;
grant execute on function public.save_employee(text, text, text, text) to anon, authenticated;
grant execute on function public.save_item(text, text, text, text, text, integer, integer, integer) to anon, authenticated;
grant execute on function public.session_ok(text, text) to anon, authenticated;
grant execute on function public.set_permission(uuid, text, text, boolean) to anon, authenticated;
grant execute on function public.set_price(uuid, text, text, integer) to anon, authenticated;
grant execute on function public.set_stock(uuid, text, integer) to anon, authenticated;
grant execute on function public.sync_sale(uuid, uuid, text, text, integer, boolean, text, text, numeric, timestamp with time zone) to anon, authenticated;
grant execute on function public.trash_do(uuid, text, text, text) to anon, authenticated;
grant execute on function public.trash_list(uuid) to anon, authenticated;
grant execute on function public.treasury_add(text, text, text, numeric, text) to anon, authenticated;
grant execute on function public.treasury_view(text, text) to anon, authenticated;
grant execute on function public.needs_setup() to anon, authenticated;
grant execute on function public.create_owner(text, text, text, text) to anon, authenticated;

select cron.schedule('nightly-backup', '0 5 * * *', 'select public.nightly_backup()');
commit;

-- Categories (Bwason, Sèvis, ...). Safe to run more than once.
begin;
do $$ begin
  if to_regclass('public.kinds') is null then
    create table public.kinds (name text primary key, has_stock boolean not null);
    insert into public.kinds values ('Bwason', true), ('Sèvis', false);
    alter table public.boissons add column if not exists cat text;
    alter table public.services add column if not exists cat text;
    update public.boissons set cat = 'Bwason' where cat is null;
    update public.services set cat = 'Sèvis' where cat is null;
  end if;
end $$;
alter table public.kinds enable row level security;
revoke all on public.kinds from anon, authenticated;

create or replace function public.list_kinds(p_token uuid) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
begin
  perform public.who(p_token);
  return (select coalesce(jsonb_agg(to_jsonb(k) order by k.has_stock desc, k.name), '[]') from public.kinds k);
end $$;

create or replace function public.kind_save(p_token uuid, p_name text, p_stock boolean) returns void
language plpgsql security definer set search_path to 'public' as $$
declare v text := trim(coalesce(p_name, ''));
begin
  if not public.can(public.who(p_token), 'items') then raise exception 'DENIED'; end if;
  if v = '' or length(v) > 30 or v ~ '[<>"''&\\]' or p_stock is null then raise exception 'NAME'; end if;
  if exists (select 1 from public.kinds where lower(name) = lower(v)) then raise exception 'TAKEN'; end if;
  insert into public.kinds values (v, p_stock);
end $$;

create or replace function public.kind_delete(p_token uuid, p_name text) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not public.can(public.who(p_token), 'items') then raise exception 'DENIED'; end if;
  if exists (select 1 from public.boissons where cat = p_name)
     or exists (select 1 from public.services where cat = p_name) then raise exception 'NOT_EMPTY'; end if;
  delete from public.kinds where name = p_name;
end $$;

create or replace function public.item_set_cat(p_token uuid, p_type text, p_name text, p_cat text) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not public.can(public.who(p_token), 'items') then raise exception 'DENIED'; end if;
  if not exists (select 1 from public.kinds where name = p_cat and has_stock = (p_type = 'boisson')) then raise exception 'NOT_FOUND'; end if;
  if p_type = 'boisson' then
    update public.boissons set cat = p_cat, updated_at = now() where lower(trim(name)) = lower(trim(p_name));
  else
    update public.services set cat = p_cat, updated_at = now() where lower(trim(name)) = lower(trim(p_name));
  end if;
end $$;

-- Backups also keep the category list
create or replace function public.backup_data() returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select jsonb_build_object(
    'made_at', now(),
    'kinds', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.kinds x),
    'boissons', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.boissons x),
    'services', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.services x),
    'activity_logs', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.activity_logs x),
    'treasury_moves', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.treasury_moves x),
    'employees', (select coalesce(jsonb_agg(jsonb_build_object('name', name, 'is_admin', is_admin)), '[]') from public.employees))
$$;

drop trigger if exists bump on public.kinds;
create trigger bump after insert or update or delete on public.kinds for each statement execute function public.bump_version();

revoke all on function public.list_kinds(uuid), public.kind_save(uuid, text, boolean),
  public.kind_delete(uuid, text), public.item_set_cat(uuid, text, text, text) from public;
grant execute on function public.list_kinds(uuid), public.kind_save(uuid, text, boolean),
  public.kind_delete(uuid, text), public.item_set_cat(uuid, text, text, text) to anon, authenticated;
commit;

-- Istorik: every past day, including entries removed with "delete history"
begin;
do $$ begin
  if to_regprocedure('public.tz()') is null then raise exception 'WRONG PROJECT: this is not a Dachbod database'; end if;
end $$;

create or replace function public.history_rows()
returns table(day date, created_at timestamptz, entry_text text, amount_htg integer, category text, qty integer, deleted boolean)
language sql stable security definer set search_path to 'public' as $$
  select (l.created_at at time zone public.tz())::date, l.created_at, l.entry_text, l.amount_htg, l.category,
         coalesce(l.qty, substring(l.entry_text from '(\d+) ×')::int, 1), x.deleted
  from (select to_jsonb(a) as data, false as deleted from public.activity_logs a
        union all
        select h.data, true from public.history_archive h) x,
       lateral jsonb_populate_record(null::public.activity_logs, x.data) l
  where l.category <> 'reset'
$$;

create or replace function public.history_days(p_token uuid) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
begin
  if not public.can(public.who(p_token), 'cash') then raise exception 'DENIED'; end if;
  return (select coalesce(jsonb_agg(to_jsonb(d) order by d.day desc), '[]') from (
    select r.day,
      coalesce(sum(r.qty) filter (where r.category = 'boisson' and not r.deleted), 0) as drinks,
      coalesce(sum(r.qty) filter (where r.category = 'service' and not r.deleted), 0) as services,
      coalesce(sum(r.amount_htg) filter (where r.category in ('boisson', 'service', 'paid_credit') and not r.deleted), 0) as total,
      coalesce(sum(r.amount_htg) filter (where r.category in ('boisson', 'service', 'paid_credit') and r.deleted), 0) as removed
    from public.history_rows() r group by r.day) d);
end $$;

create or replace function public.history_day(p_token uuid, p_day date) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
begin
  if not public.can(public.who(p_token), 'cash') then raise exception 'DENIED'; end if;
  return (select coalesce(jsonb_agg(to_jsonb(r) order by r.created_at), '[]')
          from public.history_rows() r where r.day = p_day);
end $$;

revoke all on function public.history_rows(), public.history_days(uuid), public.history_day(uuid, date)
  from public, anon, authenticated;
grant execute on function public.history_days(uuid), public.history_day(uuid, date) to anon, authenticated;
notify pgrst, 'reload schema';
commit;

-- Rezime WhatsApp: fraz ki pi klè
begin;
do $$ begin
  if to_regprocedure('public.tz()') is null then raise exception 'WRONG PROJECT: this is not a Dachbod database'; end if;
end $$;

create or replace function public.recap_line(p public.activity_logs) returns text
language plpgsql stable security definer set search_path to 'public' as $$
declare
  v_moun text := substring(p.entry_text from '\(([^()]*)\)$');
  v_body text := regexp_replace(regexp_replace(p.entry_text, '\s*\([^()]*\)$', ''), '^(Vann |Sèvis:\s*|KREDI:\s*|PEYE:\s*)', '');
  v_parts text[];
  v_name text;
  v_client text;
  v_qty int;
  v_svc boolean;
  v_text text;
begin
  v_parts := regexp_match(v_body, '^(\d+) × (.+)$');
  if v_parts is null or v_moun is null then return p.entry_text; end if;
  v_qty := v_parts[1]::int;
  v_name := v_parts[2];
  if p.category in ('credit', 'paid_credit') then
    v_parts := regexp_match(v_name, '^(.*) (—|-) (.*)$');
    if v_parts is not null then v_name := v_parts[1]; v_client := v_parts[3]; end if;
  end if;
  v_svc := coalesce(p.item_type = 'service', p.entry_text ~ '^Sèvis:' or exists (select 1 from public.services where name = v_name));
  v_text := v_moun || case when v_svc then ' fè ' else ' vann ' end || v_qty || ' ' || v_name
    || case when not v_svc and v_qty > 1 and v_name !~* '([sxz0-9)]|[0-9] ?(ml|cl|l))$' then 's' else '' end;
  if p.category in ('credit', 'paid_credit') then
    v_text := v_text || ' KREDI' || coalesce(' bay ' || v_client, '')
      || case when p.category = 'paid_credit' then ' (deja peye)' else '' end;
  end if;
  return v_text;
end $$;

create or replace function public.recap_sales(p_day date) returns text
language sql stable security definer set search_path to 'public' as $$
  select coalesce(string_agg(to_char(a.created_at at time zone public.tz(), 'HH24:MI') || ' - ' ||
      public.recap_line(a) || ' : ' || a.amount_htg || 'HTG', E'\n' order by a.created_at), '• Anyen')
  from public.activity_logs a
  where (a.created_at at time zone public.tz())::date = p_day
    and a.category in ('boisson', 'service', 'credit', 'paid_credit')
$$;

create or replace function public.recap_credits() returns text
language sql stable security definer set search_path to 'public' as $$
  select coalesce(string_agg(to_char(a.created_at at time zone public.tz(), 'DD/MM') || ' - ' ||
      public.recap_line(a) || ' : ' || a.amount_htg || 'HTG', E'\n' order by a.created_at), '• Okenn')
  from public.activity_logs a where a.category = 'credit'
$$;

create or replace function public.recap_moves(p_day date) returns text
language sql stable security definer set search_path to 'public' as $$
  select string_agg(to_char(m.created_at at time zone public.tz(), 'HH24:MI') || ' - ' ||
      coalesce(nullif(m.actor, ''), 'Yon moun') ||
      case m.kind when 'salary' then ' fè yon peman' when 'purchase' then ' fè yon acha' else ' korije kès la' end ||
      coalesce(' (' || nullif(trim(m.note), '') || ')', '') ||
      ' : ' || case when m.amount > 0 then '+' else '' end || m.amount || 'HTG', E'\n' order by m.id)
  from public.treasury_moves m
  where (m.created_at at time zone public.tz())::date = p_day and m.kind not in ('sale', 'credit') and not m.purged
$$;

revoke all on function public.recap_line(public.activity_logs), public.recap_sales(date),
  public.recap_credits(), public.recap_moves(date) from public, anon, authenticated;

-- Mete nouvo liy yo nan rezime a. Si yon pati pa jwenn, anyen pa chanje.
do $mig$
declare
  d text;
  n text;
begin
  d := pg_get_functiondef('public.daily_recap'::regproc);
  if position('recap_sales' in d) = 0 then
    n := regexp_replace(d, '(''\*Tout sa ki vann jodia\*'',\s*).*(\s*'''',\s*''\*Tout kredi)', '\1public.recap_sales(p_day),\2');
    if n = d then raise exception 'daily_recap: pati vant yo pa jwenn'; end if;
    d := n;
    n := regexp_replace(d, '(''\*Tout kredi ki poko peye\*'',\s*).*(\s*'''',\s*''\*Stòk)', '\1public.recap_credits(),\2');
    if n = d then raise exception 'daily_recap: pati kredi a pa jwenn'; end if;
    execute n;
  end if;
  d := pg_get_functiondef('public.treasury_text'::regproc);
  if position('recap_moves' in d) = 0 then
    n := regexp_replace(d, '\(select string_agg\(.*not purged\)', 'public.recap_moves(p_day)');
    if n = d then raise exception 'treasury_text: pati mouvman yo pa jwenn'; end if;
    execute n;
  end if;
end $mig$;
commit;

begin;
create table if not exists public.stock_log (
  id bigint generated always as identity primary key,
  name text not null, old_stock integer not null, new_stock integer not null,
  actor text not null, created_at timestamptz not null default now());
alter table public.stock_log enable row level security;
revoke all on public.stock_log from anon, authenticated;

create or replace function public.set_stock(p_token uuid, p_id text, p_stock integer) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare v_me text := public.who(p_token); v_old integer; v_row jsonb;
begin
  if not public.can(v_me, 'stock') then raise exception 'DENIED'; end if;
  if p_stock is null or p_stock < 0 then raise exception 'NUMBER'; end if;
  select stock into v_old from public.boissons where id::text = p_id for update;
  update public.boissons b set stock = p_stock, updated_at = now() where b.id::text = p_id returning to_jsonb(b) into v_row;
  if v_row is null then raise exception 'NOT_FOUND'; end if;
  if v_old is distinct from p_stock then
    insert into public.stock_log (name, old_stock, new_stock, actor) values (v_row->>'name', v_old, p_stock, v_me);
  end if;
  return v_row;
end $$;

create or replace function public.stock_history(p_token uuid) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
begin
  if not public.can(public.who(p_token), 'stock') then raise exception 'DENIED'; end if;
  return (select coalesce(jsonb_agg(to_jsonb(l) order by l.id desc), '[]') from
    (select * from public.stock_log order by id desc limit 50) l);
end $$;
revoke all on function public.stock_history(uuid) from public;
grant execute on function public.stock_history(uuid) to anon, authenticated;
commit;

begin;
create table if not exists public.snapshots (
  id bigint generated always as identity primary key,
  made_at timestamptz not null default now(), label text not null, data jsonb not null);
alter table public.snapshots enable row level security;
revoke all on public.snapshots from anon, authenticated;

create or replace function public.take_snapshot(p_label text) returns void
language plpgsql security definer set search_path to 'public' as $$
declare v jsonb := public.backup_data();
begin
  if p_label = 'oto' and (v - 'made_at') is not distinct from
     (select data - 'made_at' from public.snapshots order by id desc limit 1) then return; end if;
  insert into public.snapshots (label, data) values (p_label, v);
  delete from public.snapshots where made_at < now() - interval '7 days';
end $$;

create or replace function public.snapshot_guard(p_token uuid) returns text
language plpgsql security definer set search_path to 'public' as $$
declare v_me text := public.who(p_token);
begin
  if not coalesce(public.is_owner(v_me), false) then raise exception 'DENIED'; end if;
  return v_me;
end $$;

create or replace function public.snapshot_list(p_token uuid) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
begin
  perform public.snapshot_guard(p_token);
  return (select coalesce(jsonb_agg(x order by x.made_at desc), '[]') from (
    select 's:' || id as ref, made_at, label,
      jsonb_array_length(data->'activity_logs') as sales, jsonb_array_length(data->'boissons') as items
    from public.snapshots
    union all
    select 'd:' || day, (data->>'made_at')::timestamptz, 'chak jou',
      jsonb_array_length(data->'activity_logs'), jsonb_array_length(data->'boissons')
    from public.backups) x);
end $$;

create or replace function public.snapshot_get(p_token uuid, p_ref text) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare v jsonb;
begin
  perform public.snapshot_guard(p_token);
  if p_ref like 's:%' then select data into v from public.snapshots where id = substr(p_ref, 3)::bigint;
  else select data into v from public.backups where day = substr(p_ref, 3)::date; end if;
  if v is null then raise exception 'NOT_FOUND'; end if;
  return v;
end $$;

create or replace function public.snapshot_now(p_token uuid) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  perform public.snapshot_guard(p_token);
  perform public.take_snapshot('alamen');
end $$;

-- p_data is used only when restoring from a file
create or replace function public.snapshot_restore(p_token uuid, p_pass text, p_ref text, p_data jsonb default null) returns void
language plpgsql security definer set search_path to 'public', 'extensions' as $$
declare v_me text := public.snapshot_guard(p_token); d jsonb; t text; s text; m bigint;
begin
  if not exists (select 1 from public.employees e where e.name = v_me and e.pass_hash = extensions.crypt(p_pass, e.pass_hash)) then
    raise exception 'PASS'; end if;
  d := coalesce(p_data, public.snapshot_get(p_token, p_ref));
  foreach t in array array['boissons','services','activity_logs','treasury_moves'] loop
    if jsonb_typeof(d->t) is distinct from 'array' then raise exception 'BAD_FILE'; end if;
  end loop;
  lock table public.boissons, public.services, public.activity_logs, public.treasury_moves in exclusive mode;
  perform public.take_snapshot('anvan remèt');
  perform set_config('app.restoring', '1', true);
  foreach t in array array['boissons','services','activity_logs','treasury_moves'] loop
    execute format('delete from public.%I where true', t);
    execute format('insert into public.%I overriding system value select * from jsonb_populate_recordset(null::public.%I, $1)', t, t) using d->t;
  end loop;
  delete from public.history_archive a where exists (select 1 from public.activity_logs l where l.id = a.id);
  foreach t in array array['activity_logs','treasury_moves'] loop
    s := coalesce(pg_get_serial_sequence('public.' || t, 'id'), to_regclass('public.' || t || '_id_seq')::text);
    if s is not null then
      execute format('select coalesce(max(id), 0) from public.%I', t) into m;
      perform setval(s, greatest(nextval(s), m + 1), false);
    end if;
  end loop;
end $$;

revoke all on function public.take_snapshot(text), public.snapshot_guard(uuid), public.snapshot_list(uuid),
  public.snapshot_get(uuid, text), public.snapshot_now(uuid), public.snapshot_restore(uuid, text, text, jsonb) from public, anon, authenticated;
grant execute on function public.snapshot_list(uuid), public.snapshot_get(uuid, text), public.snapshot_now(uuid),
  public.snapshot_restore(uuid, text, text, jsonb) to anon, authenticated;
select cron.schedule('hourly-snapshot', '0 * * * *', $$select public.take_snapshot('oto')$$);
select public.take_snapshot('premye');
commit;

-- Copy this code: the app asks for it to create the owner account
select setup_code as "KOD ENSTALASYON" from public.settings;
