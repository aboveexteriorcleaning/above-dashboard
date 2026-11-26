-- Plan sign-up log for a Google Sheet. The same rows and statuses as the Plans
-- tab's customer sheet, oldest sign-up first so rows keep their place as new
-- plans are added. Read only by the plan-sheet function (never by signed-in users).
create or replace function app.plan_log()
returns table (signed_up date, client_id text, customer text, phone text, email text, street text, city text,
               plan_name text, services_per_year int, visit_value numeric, annual_value numeric,
               sold_by text, sale_channel text, visits_done int, last_visit date, next_visit date,
               due_date date, status text, days_overdue int, next_job_id text)
language sql stable security definer set search_path = '' as $$
  select (h.signed_up_at at time zone 'America/Los_Angeles')::date,
         h.client_id, c.name, c.phone, c.email, p.street, p.city,
         h.plan_name, h.services_per_year,
         round(h.visit_value, 2),
         case when h.status in ('overdue', 'lapsed') then 0::numeric else round(h.visit_value * h.services_per_year, 2) end,
         (select string_agg(e.full_name, ' & ' order by e.full_name)
            from app.plan_sale_credit pc join public.employees e on e.id = pc.employee_id
           where pc.home_key = h.home_key and pc.service_line = h.service_line),
         s.channel, h.visits_done, h.last_visit, h.next_visit, h.due_date, h.status,
         greatest(h.today - h.due_date, 0)::int, h.next_job_id
  from app.plan_homes h
  left join app.plan_sales s on s.home_key = h.home_key and s.service_line = h.service_line
  left join public.clients c on c.id = h.client_id
  left join public.properties p on p.id = h.property_id
  order by h.signed_up_at nulls last, h.home_key, h.service_line
$$;
revoke all on function app.plan_log() from public, anon, authenticated;
alter function app.plan_log() set jit = off;
