-- Bus times V1.3 setup. Run once in Supabase: SQL Editor > New query > paste > Run.

create table public.buses (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 1 and 40),
  route text not null check (char_length(route) between 1 and 60),
  dir text not null check (dir in ('Kannur road', 'Manathavady road')),
  status text not null default 'pending' check (status in ('pending', 'approved')),
  created_at timestamptz not null default now()
);
create unique index buses_unique on public.buses (lower(name), lower(route), dir);

create table public.times (
  id uuid primary key default gen_random_uuid(),
  bus_id uuid not null references public.buses (id) on delete cascade,
  time text not null check (time ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'),
  status text not null default 'pending' check (status in ('pending', 'approved')),
  created_at timestamptz not null default now(),
  unique (bus_id, time)
);

create table public.submissions (ip text not null, at timestamptz not null default now());
create table public.admins (user_id uuid primary key references auth.users (id) on delete cascade);

create table public.reports (
  id uuid primary key default gen_random_uuid(),
  bus_id uuid not null references public.buses (id) on delete cascade,
  time_id uuid not null references public.times (id) on delete cascade,
  old_time text not null check (old_time ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'),
  kind text not null check (kind in ('changed', 'stopped')),
  new_time text check (new_time is null or new_time ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'),
  note text check (note is null or char_length(note) <= 120),
  created_at timestamptz not null default now(),
  check ((kind = 'stopped' and new_time is null) or (kind = 'changed' and new_time is not null and new_time <> old_time))
);
create index reports_bus_id_idx on public.reports (bus_id);
create index reports_time_id_idx on public.reports (time_id);

alter table public.buses enable row level security;
alter table public.times enable row level security;
alter table public.submissions enable row level security;
alter table public.admins enable row level security;
alter table public.reports enable row level security;

create function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.admins where user_id = auth.uid())
$$;

-- The public can only read approved rows. Admins can do everything.
create policy "read approved buses" on public.buses for select to anon, authenticated using (status = 'approved');
create policy "read approved times" on public.times for select to anon, authenticated using (status = 'approved');
create policy "admin buses" on public.buses for all to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "admin times" on public.times for all to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "admin reports" on public.reports for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));

revoke all on public.buses, public.times, public.submissions, public.admins, public.reports from anon, authenticated;
grant select on public.buses, public.times to anon, authenticated;
grant insert, update, delete on public.buses, public.times, public.reports to authenticated;
grant select on public.reports to authenticated;

-- Spam control: 20 submissions per hour per IP, and the pending queue is capped at 300.
create function public.client_ip() returns text language sql stable as $$
  select coalesce(nullif(split_part(coalesce(current_setting('request.headers', true)::json ->> 'x-forwarded-for', ''), ',', 1), ''), 'unknown')
$$;

create or replace function public.rate_limit(p_ip text) returns void
language plpgsql security definer set search_path = public as $$
begin
  delete from submissions where at < now() - interval '1 day';
  if (select count(*) from submissions where ip = p_ip and at > now() - interval '1 hour') >= 20 then
    raise exception 'Too many submissions from your network. Try again later.';
  end if;
  if (select count(*) from times where status = 'pending')
   + (select count(*) from buses where status = 'pending')
   + (select count(*) from reports) > 300 then
    raise exception 'The approval queue is full. Try again later.';
  end if;
  insert into submissions (ip) values (p_ip);
end $$;

-- Public submissions always arrive as pending.
create function public.submit_times(p_bus uuid, p_times text[]) returns int
language plpgsql security definer set search_path = public as $$
declare t text; n int := 0; c int;
begin
  if coalesce(array_length(p_times, 1), 0) not between 1 and 10 then raise exception 'Send 1 to 10 times.'; end if;
  if not exists (select 1 from buses where id = p_bus and status = 'approved') then raise exception 'Unknown bus.'; end if;
  perform rate_limit(client_ip());
  foreach t in array p_times loop
    if t !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Invalid time.'; end if;
    insert into times (bus_id, time) values (p_bus, t) on conflict do nothing;
    get diagnostics c = row_count; n := n + c;
  end loop;
  return n;
end $$;

create or replace function public.submit_bus(p_name text, p_route text, p_dir text, p_times text[]) returns void
language plpgsql security definer set search_path = public as $$
declare v_id uuid; t text; n int := 0; c int;
begin
  p_name := btrim(p_name); p_route := btrim(p_route);
  if char_length(p_name) not between 1 and 40 or char_length(p_route) not between 1 and 60 then raise exception 'Name or route is missing or too long.'; end if;
  if p_dir not in ('Kannur road', 'Manathavady road') then raise exception 'Pick a road.'; end if;
  if coalesce(array_length(p_times, 1), 0) not between 1 and 10 then raise exception 'Send 1 to 10 times.'; end if;
  foreach t in array p_times loop
    if t !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Invalid time.'; end if;
  end loop;
  select id into v_id from buses where lower(name) = lower(p_name) and lower(route) = lower(p_route) and dir = p_dir limit 1;
  if v_id is not null and not exists (
    select 1 from unnest(p_times) u where not exists (select 1 from times where bus_id = v_id and time = u)
  ) then
    raise exception 'Those times are already listed or waiting for approval.';
  end if;
  perform rate_limit(client_ip());
  if v_id is null then
    insert into buses (name, route, dir) values (p_name, p_route, p_dir)
      on conflict (lower(name), lower(route), dir) do nothing
      returning id into v_id;
    if v_id is null then
      select id into v_id from buses where lower(name) = lower(p_name) and lower(route) = lower(p_route) and dir = p_dir limit 1;
    end if;
  end if;
  foreach t in array p_times loop
    insert into times (bus_id, time) values (v_id, t) on conflict do nothing;
    get diagnostics c = row_count; n := n + c;
  end loop;
  if n = 0 then raise exception 'Those times are already listed or waiting for approval.'; end if;
end $$;

create or replace function public.submit_report(p_time_id uuid, p_kind text, p_new_time text default null, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare v_bus_id uuid; v_old_time text;
begin
  if p_kind not in ('changed', 'stopped') then raise exception 'Pick a report type.'; end if;
  p_note := nullif(btrim(coalesce(p_note, '')), '');
  if p_note is not null and char_length(p_note) > 120 then raise exception 'Note is too long.'; end if;
  select t.bus_id, t.time into v_bus_id, v_old_time
  from public.times t
  join public.buses b on b.id = t.bus_id
  where t.id = p_time_id and t.status = 'approved' and b.status = 'approved';
  if v_bus_id is null then raise exception 'Unknown bus time.'; end if;
  if p_kind = 'stopped' then
    p_new_time := null;
  else
    if p_new_time is null or p_new_time !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Invalid time.'; end if;
    if p_new_time = v_old_time then raise exception 'New time must differ from the current time.'; end if;
  end if;
  if exists (
    select 1 from public.reports
    where time_id = p_time_id and kind = p_kind and coalesce(new_time, '') = coalesce(p_new_time, '')
  ) then
    raise exception 'That correction is already waiting for review.';
  end if;
  perform public.rate_limit(public.client_ip());
  insert into public.reports (bus_id, time_id, old_time, kind, new_time, note)
  values (v_bus_id, p_time_id, v_old_time, p_kind, p_new_time, p_note);
end $$;

revoke execute on function public.rate_limit(text), public.client_ip() from public, anon, authenticated;
grant execute on function public.submit_times(uuid, text[]), public.submit_bus(text, text, text, text[]), public.submit_report(uuid, text, text, text), public.is_admin() to anon, authenticated;

-- AFTER creating your admin user (Authentication > Users > Add user), run this with your email:
-- insert into public.admins (user_id) select id from auth.users where email = 'you@example.com';
