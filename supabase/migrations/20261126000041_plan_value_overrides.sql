-- Plan value overrides typed in the plan Google Sheet.
--  * Every plan gets a permanent sheet row (row_no = its Plan ID). New plans go to
--    the bottom and nothing ever moves, so a value typed beside a row always stays
--    with that plan. A plan that disappears from Jobber keeps its row, marked removed.
--  * plan_value_overrides holds the per-visit value typed in the sheet. Where one
--    exists it replaces the Jobber-derived plan visit value (and so yearly value,
--    monthly plan revenue and plan value sold). Plan revenue actually earned is
--    never changed. Clearing the cell removes the override.

create table if not exists public.plan_sheet_rows (
  plan_key   text primary key,             -- home_key || '|' || service_line
  row_no     int not null unique,          -- the sheet's Plan ID
  client_id  text,
  customer   text,
  street     text,
  plan_name  text,
  first_seen timestamptz not null default now()
);
create table if not exists public.plan_value_overrides (
  plan_key    text primary key references public.plan_sheet_rows(plan_key) on delete cascade,
  visit_value numeric(10,2) not null check (visit_value >= 0 and visit_value < 100000),
  updated_at  timestamptz not null default now()
);
alter table public.plan_sheet_rows enable row level security;
alter table public.plan_value_overrides enable row level security;
revoke all on public.plan_sheet_rows, public.plan_value_overrides from anon, authenticated;
grant select on public.plan_sheet_rows, public.plan_value_overrides to authenticated;
create policy owners_read on public.plan_sheet_rows for select to authenticated using (app.is_owner());
create policy owners_read on public.plan_value_overrides for select to authenticated using (app.is_owner());

-- Plan visit value: the sheet override when there is one.
create or replace view app.plan_homes_live as
WITH agg AS (
         SELECT plan_jobs_live.home_key,
            plan_jobs_live.service_line,
            max(plan_jobs_live.completed_at) AS last_visit_at,
            min(plan_jobs_live.start_at) FILTER (WHERE plan_jobs_live.is_open AND plan_jobs_live.start_at IS NOT NULL) AS next_visit_at,
            bool_or(plan_jobs_live.is_open AND plan_jobs_live.start_at IS NULL) AS has_unscheduled,
            count(*) FILTER (WHERE plan_jobs_live.completed_at IS NOT NULL)::integer AS visits_done,
            COALESCE(sum(plan_jobs_live.revenue) FILTER (WHERE plan_jobs_live.completed_at IS NOT NULL), 0::numeric) AS revenue_to_date,
            min(plan_jobs_live.created_at) AS signed_up_at
           FROM app.plan_jobs_live
          GROUP BY plan_jobs_live.home_key, plan_jobs_live.service_line
        ), latest AS (
         SELECT DISTINCT ON (plan_jobs_live.home_key, plan_jobs_live.service_line) plan_jobs_live.home_key,
            plan_jobs_live.service_line,
            plan_jobs_live.plan_name,
            plan_jobs_live.services_per_year,
            plan_jobs_live.grace_days,
            plan_jobs_live.client_id,
            plan_jobs_live.property_id,
            COALESCE(( SELECT o.visit_value FROM public.plan_value_overrides o WHERE o.plan_key = (plan_jobs_live.home_key || '|'::text) || plan_jobs_live.service_line), plan_jobs_live.total)::numeric(12,2) AS visit_value
           FROM app.plan_jobs_live
          ORDER BY plan_jobs_live.home_key, plan_jobs_live.service_line, (COALESCE(plan_jobs_live.start_at, plan_jobs_live.completed_at, plan_jobs_live.created_at)) DESC NULLS LAST
        ), nxt AS (
         SELECT DISTINCT ON (plan_jobs_live.home_key, plan_jobs_live.service_line) plan_jobs_live.home_key,
            plan_jobs_live.service_line,
            plan_jobs_live.job_id AS next_job_id,
            plan_jobs_live.job_number AS next_job_number
           FROM app.plan_jobs_live
          WHERE plan_jobs_live.is_open
          ORDER BY plan_jobs_live.home_key, plan_jobs_live.service_line, plan_jobs_live.start_at
        ), dated AS (
         SELECT a.home_key,
            a.service_line,
            a.last_visit_at,
            a.next_visit_at,
            a.has_unscheduled,
            a.visits_done,
            a.revenue_to_date,
            a.signed_up_at,
            l.plan_name,
            l.services_per_year,
            l.grace_days,
            l.client_id,
            l.property_id,
            l.visit_value,
            n.next_job_id,
            n.next_job_number,
            (a.last_visit_at AT TIME ZONE 'America/Los_Angeles'::text)::date AS last_visit,
            (a.next_visit_at AT TIME ZONE 'America/Los_Angeles'::text)::date AS next_visit,
            (a.last_visit_at AT TIME ZONE 'America/Los_Angeles'::text)::date + 365 / l.services_per_year AS due_date,
            (now() AT TIME ZONE 'America/Los_Angeles'::text)::date AS today
           FROM agg a
             JOIN latest l USING (home_key, service_line)
             LEFT JOIN nxt n USING (home_key, service_line)
        )
 SELECT home_key,
    service_line,
    last_visit_at,
    next_visit_at,
    has_unscheduled,
    visits_done,
    revenue_to_date,
    signed_up_at,
    plan_name,
    services_per_year,
    grace_days,
    client_id,
    property_id,
    visit_value,
    next_job_id,
    next_job_number,
    last_visit,
    next_visit,
    due_date,
    today,
        CASE
            WHEN next_visit IS NOT NULL AND (due_date IS NULL OR next_visit <= (due_date + grace_days)) THEN 'on_schedule'::text
            WHEN next_visit IS NOT NULL THEN 'booked_late'::text
            WHEN has_unscheduled THEN 'needs_date'::text
            WHEN due_date IS NULL OR today <= (due_date + grace_days) THEN 'not_booked'::text
            WHEN today <= (due_date + 180) THEN 'overdue'::text
            ELSE 'lapsed'::text
        END AS status
   FROM dated d;

-- Plan value sold: the same override.
create or replace view app.plan_sales_live as
WITH first_job AS (
         SELECT DISTINCT ON (pj.home_key, pj.service_line) pj.job_id,
            pj.plan_name,
            pj.service_line,
            pj.services_per_year,
            pj.grace_days,
            pj.discount,
            pj.job_number,
            pj.client_id,
            pj.property_id,
            pj.status,
            pj.start_at,
            pj.completed_at,
            pj.created_at,
            pj.total,
            pj.revenue,
            pj.home_key,
            pj.is_open,
            j.quote_id
           FROM app.plan_jobs_live pj
             JOIN jobs j ON j.id = pj.job_id
          ORDER BY pj.home_key, pj.service_line, (COALESCE(pj.start_at, pj.completed_at, pj.created_at)), pj.created_at
        ), facts AS (
         SELECT f.job_id,
            f.plan_name,
            f.service_line,
            f.services_per_year,
            f.grace_days,
            f.discount,
            f.job_number,
            f.client_id,
            f.property_id,
            f.status,
            f.start_at,
            f.completed_at,
            f.created_at,
            f.total,
            f.revenue,
            f.home_key,
            f.is_open,
            f.quote_id,
            ( SELECT min(li.created_at) AS min
                   FROM job_line_items li
                     JOIN plan_products pp ON pp.product_name = li.product_name
                  WHERE li.job_id = f.job_id) AS line_added_at,
            (EXISTS ( SELECT 1
                   FROM quote_line_items qli
                     JOIN plan_products pp ON pp.product_name = qli.product_name
                  WHERE qli.quote_id = f.quote_id)) AS on_quote,
            q.approved_at AS quote_approved_at,
            q.salesperson_id,
            prior.id AS prior_job_id,
            prior.completed_at AS prior_completed_at
           FROM first_job f
             LEFT JOIN quotes q ON q.id = f.quote_id
             LEFT JOIN LATERAL ( SELECT j2.id,
                    j2.completed_at
                   FROM jobs j2
                     LEFT JOIN properties p2 ON p2.id = j2.property_id
                  WHERE j2.id <> f.job_id AND j2.completed_at IS NOT NULL AND NOT j2.is_callback AND app.home_key(p2.street, j2.client_id) = f.home_key AND j2.completed_at >= (f.created_at - '2 days'::interval) AND j2.completed_at <= (f.created_at + '01:00:00'::interval)
                  ORDER BY j2.completed_at DESC
                 LIMIT 1) prior ON true
        ), classified AS (
         SELECT f.job_id,
            f.plan_name,
            f.service_line,
            f.services_per_year,
            f.grace_days,
            f.discount,
            f.job_number,
            f.client_id,
            f.property_id,
            f.status,
            f.start_at,
            f.completed_at,
            f.created_at,
            f.total,
            f.revenue,
            f.home_key,
            f.is_open,
            f.quote_id,
            f.line_added_at,
            f.on_quote,
            f.quote_approved_at,
            f.salesperson_id,
            f.prior_job_id,
            f.prior_completed_at,
                CASE
                    WHEN f.on_quote THEN 'quote'::text
                    WHEN f.line_added_at IS NOT NULL AND f.start_at IS NOT NULL AND f.line_added_at >= app.day_start((f.start_at AT TIME ZONE 'America/Los_Angeles'::text)::date) THEN 'added_on_site'::text
                    WHEN f.prior_job_id IS NOT NULL THEN 'booked_after_visit'::text
                    ELSE 'on_job_before_visit'::text
                END AS how
           FROM facts f
        )
 SELECT home_key,
    service_line,
    plan_name,
    services_per_year,
    client_id,
    round(COALESCE(( SELECT o.visit_value FROM public.plan_value_overrides o WHERE o.plan_key = (c.home_key || '|'::text) || c.service_line), total, 0::numeric) * services_per_year::numeric, 2) AS annual_value,
    how,
        CASE
            WHEN how = ANY (ARRAY['added_on_site'::text, 'booked_after_visit'::text]) THEN 'on_site'::text
            ELSE 'pre_job'::text
        END AS channel,
        CASE
            WHEN how = 'booked_after_visit'::text THEN prior_job_id
            ELSE job_id
        END AS sale_job_id,
        CASE how
            WHEN 'quote'::text THEN COALESCE(quote_approved_at, created_at)
            WHEN 'added_on_site'::text THEN line_added_at
            WHEN 'booked_after_visit'::text THEN prior_completed_at
            ELSE created_at
        END AS sold_at,
        CASE
            WHEN how = ANY (ARRAY['quote'::text, 'on_job_before_visit'::text]) THEN salesperson_id
            ELSE NULL::uuid
        END AS salesperson_id,
        CASE
            WHEN how = ANY (ARRAY['added_on_site'::text, 'booked_after_visit'::text]) THEN (EXISTS ( SELECT 1
               FROM visits v
                 JOIN visit_assignments va ON va.visit_id = v.id
              WHERE v.job_id =
                    CASE
                        WHEN c.how = 'booked_after_visit'::text THEN c.prior_job_id
                        ELSE c.job_id
                    END))
            ELSE salesperson_id IS NOT NULL
        END AS attributed
   FROM classified c;

-- Give any new plan the next row, and keep each row's customer details current
-- (so a plan removed from Jobber still shows who it was).
create or replace function app.register_plan_sheet_rows() returns void
language sql security definer set search_path = '' as $$
  insert into public.plan_sheet_rows (plan_key, row_no, client_id, customer, street, plan_name)
  select h.home_key || '|' || h.service_line,
         coalesce((select max(row_no) from public.plan_sheet_rows), 0)
           + row_number() over (order by h.signed_up_at nulls last, h.home_key, h.service_line),
         h.client_id, c.name, p.street, h.plan_name
  from app.plan_homes h
  left join public.clients c on c.id = h.client_id
  left join public.properties p on p.id = h.property_id
  where not exists (select 1 from public.plan_sheet_rows r where r.plan_key = h.home_key || '|' || h.service_line)
  order by h.signed_up_at nulls last, h.home_key, h.service_line;
  update public.plan_sheet_rows r set client_id = h.client_id, customer = coalesce(c.name, r.customer),
         street = coalesce(p.street, r.street), plan_name = h.plan_name
  from app.plan_homes h
  left join public.clients c on c.id = h.client_id
  left join public.properties p on p.id = h.property_id
  where r.plan_key = h.home_key || '|' || h.service_line;
$$;
revoke all on function app.register_plan_sheet_rows() from public, anon, authenticated;

-- The sheet's rows, in permanent order.
drop function if exists app.plan_log();
create function app.plan_log()
returns table (plan_id int, signed_up date, client_id text, customer text, phone text, email text, street text, city text,
               plan_name text, services_per_year int, visit_value numeric, annual_value numeric,
               sold_by text, sale_channel text, visits_done int, last_visit date, next_visit date,
               due_date date, status text, days_overdue int, next_job_id text, value_from text)
language sql stable security definer set search_path = '' as $$
  select r.row_no,
         (h.signed_up_at at time zone 'America/Los_Angeles')::date,
         coalesce(h.client_id, r.client_id), coalesce(c.name, r.customer), c.phone, c.email,
         coalesce(p.street, r.street), p.city, coalesce(h.plan_name, r.plan_name), h.services_per_year,
         round(h.visit_value, 2),
         case when h.home_key is null or h.status in ('overdue', 'lapsed') then 0::numeric
              else round(h.visit_value * h.services_per_year, 2) end,
         (select string_agg(e.full_name, ' & ' order by e.full_name)
            from app.plan_sale_credit pc join public.employees e on e.id = pc.employee_id
           where pc.home_key = h.home_key and pc.service_line = h.service_line),
         s.channel, h.visits_done, h.last_visit, h.next_visit, h.due_date,
         coalesce(h.status, 'removed'),
         greatest(h.today - h.due_date, 0)::int, h.next_job_id,
         case when h.home_key is null then null when o.plan_key is not null then 'Sheet override' else 'Jobber' end
  from public.plan_sheet_rows r
  left join app.plan_homes h on h.home_key || '|' || h.service_line = r.plan_key
  left join app.plan_sales s on s.home_key = h.home_key and s.service_line = h.service_line
  left join public.plan_value_overrides o on o.plan_key = r.plan_key
  left join public.clients c on c.id = coalesce(h.client_id, r.client_id)
  left join public.properties p on p.id = h.property_id
  order by r.row_no
$$;
revoke all on function app.plan_log() from public, anon, authenticated;

-- Apply what the sheet says: [{"plan_id": 12, "value": 300}, {"plan_id": 13, "value": null}, ...]
-- A number sets the override, null (blank cell) removes it. Plan IDs not listed are left alone.
-- Refreshes the stored plan numbers when anything changed. Returns how many changed.
create or replace function app.apply_plan_overrides(p_rows jsonb) returns int
language plpgsql security definer set search_path = '' as $$
declare changed int := 0; n int;
begin
  with input as (
    select (x->>'plan_id')::int as row_no, nullif(x->>'value', '')::numeric as value
    from jsonb_array_elements(p_rows) x),
  keyed as (select r.plan_key, i.value from input i join public.plan_sheet_rows r on r.row_no = i.row_no),
  up as (
    insert into public.plan_value_overrides (plan_key, visit_value)
    select plan_key, round(value, 2) from keyed where value is not null
    on conflict (plan_key) do update set visit_value = excluded.visit_value, updated_at = now()
      where public.plan_value_overrides.visit_value is distinct from excluded.visit_value
    returning 1)
  select count(*) into n from up;
  changed := changed + n;
  with input as (
    select (x->>'plan_id')::int as row_no, nullif(x->>'value', '')::numeric as value
    from jsonb_array_elements(p_rows) x),
  del as (
    delete from public.plan_value_overrides o using input i, public.plan_sheet_rows r
    where r.row_no = i.row_no and i.value is null and o.plan_key = r.plan_key
    returning 1)
  select count(*) into n from del;
  changed := changed + n;
  if changed > 0 then
    refresh materialized view concurrently app.plan_homes;
    refresh materialized view concurrently app.plan_sales;
    refresh materialized view concurrently app.plan_sale_credit;
  end if;
  return changed;
end $$;
revoke all on function app.apply_plan_overrides(jsonb) from public, anon, authenticated;

-- Read the plan sheet's override column every hour.
create or replace function app.call_plan_overrides_sync() returns void
language plpgsql security definer set search_path = '' as $$
declare k text;
begin
  select decrypted_secret into k from vault.decrypted_secrets where name = 'sync_key';
  if k is null then return; end if;
  perform net.http_post(
    url := 'https://fmpbjesfoeupybflfrbd.supabase.co/functions/v1/plan-overrides-sync',
    headers := jsonb_build_object('x-sync-key', k, 'Content-Type', 'application/json'),
    body := '{}'::jsonb, timeout_milliseconds := 120000);
end $$;
revoke all on function app.call_plan_overrides_sync() from public, anon, authenticated;
do $$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('plan-overrides-sync-hourly', '29 * * * *', $c$ select app.call_plan_overrides_sync() $c$);
  end if;
end $$;

-- Today's plans get rows 1..N in the order the sheet already shows them.
select app.register_plan_sheet_rows();

do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname in ('public', 'app') and p.prokind = 'f'
             and not coalesce('jit=off' = any(p.proconfig), false)
  loop
    execute format('alter function %s set jit = off', f.sig);
  end loop;
end $$;
