-- Applied by Dorea in the SQL Editor (nest-check form), not via the migrations API.
-- Nest checks always land in the right breeding attempt, and nestlings always get their birth attempt.
--   1. breeding_attempt: id sequence caught up, brood 1 or 2, one attempt per nest, year and brood
--   2. nest_observation: must have an attempt, and the attempt's year must equal the year of the check
--   3. individual: a nestling ringed at a nest gets breeding_attempt_id_birth filled automatically
--   4. log_nest_check(jsonb): saves a nest check, creating the year's attempt when needed
--   5. add_nest(jsonb): saves a new nest
--   6. nest_round(text, int): nests of one river in downstream order, with last check and this year's attempts

-- 1. breeding_attempt ---------------------------------------------------------------------------
-- An explicit id (124) was inserted on 2026-12-07; move the identity sequence past it.
select setval(pg_get_serial_sequence('public.breeding_attempt', 'id'), (select max(id) from public.breeding_attempt));

alter table public.breeding_attempt alter column brood set not null;
alter table public.breeding_attempt add constraint breeding_attempt_brood_check check (brood in (1, 2));
alter table public.breeding_attempt
  add constraint breeding_attempt_nest_year_brood_key unique (nest_id, year, brood);
comment on column public.breeding_attempt.brood is
  'Clutch number of the pair in that year (1 or 2); the 2nd clutch can be at another nest';

-- 2. nest_observation ---------------------------------------------------------------------------
alter table public.nest_observation alter column breeding_attempt_id set not null;

create or replace function public.nest_observation_check_year()
returns trigger
language plpgsql
set search_path to 'public'
as $$
declare
  v_year int;
begin
  select b.year into v_year from public.breeding_attempt b where b.id = new.breeding_attempt_id;
  if v_year <> extract(year from new.date) then
    raise exception 'Nest check of % belongs to breeding attempt % of year %; use an attempt of %',
      new.date, new.breeding_attempt_id, v_year, extract(year from new.date);
  end if;
  return new;
end $$;

create trigger trg_nest_observation_check_year
  before insert or update of date, breeding_attempt_id on public.nest_observation
  for each row execute function public.nest_observation_check_year();

-- The year of an attempt may not move away from the dates of its checks.
create or replace function public.breeding_attempt_check_year()
returns trigger
language plpgsql
set search_path to 'public'
as $$
begin
  if exists (select 1 from public.nest_observation o
              where o.breeding_attempt_id = new.id and extract(year from o.date) <> new.year) then
    raise exception 'Breeding attempt % has nest checks outside year %', new.id, new.year;
  end if;
  return new;
end $$;

create trigger trg_breeding_attempt_check_year
  before update of year on public.breeding_attempt
  for each row execute function public.breeding_attempt_check_year();

-- 3. individual: birth attempt of nestlings -----------------------------------------------------
-- A nestling ringed at a nest belongs to that nest's attempt in the ringing year. With two broods
-- at the same nest, the attempt of the last nest check on or before the ringing date wins.
-- No attempt -> error: log a nest check first. A given birth attempt must be at the ringing nest.
create or replace function public.individual_check_birth_attempt()
returns trigger
language plpgsql
set search_path to 'public'
as $$
declare
  v_year int := extract(year from new.ringed_date);
  v_nest bigint;
begin
  if new.ringed_as = 'nestling' and new.breeding_attempt_id_birth is null then
    if new.nest_ringing is null then
      raise exception 'Nestling %: ringing nest (nest_ringing) is missing', coalesce(new.ring_number, new.id::text);
    end if;
    select o.breeding_attempt_id into new.breeding_attempt_id_birth
      from public.nest_observation o join public.breeding_attempt b on b.id = o.breeding_attempt_id
     where b.nest_id = new.nest_ringing and b.year = v_year and o.date <= new.ringed_date
     order by o.date desc, b.brood desc
     limit 1;
    if new.breeding_attempt_id_birth is null then
      select b.id into new.breeding_attempt_id_birth
        from public.breeding_attempt b
       where b.nest_id = new.nest_ringing and b.year = v_year
       order by b.brood desc
       limit 1;
    end if;
    if new.breeding_attempt_id_birth is null then
      raise exception 'Nestling %: nest % has no breeding attempt in %; save a nest check first',
        coalesce(new.ring_number, new.id::text), new.nest_ringing, v_year;
    end if;
  end if;

  if new.breeding_attempt_id_birth is not null and new.nest_ringing is not null
     and new.ringed_as = 'nestling' then
    select b.nest_id into v_nest from public.breeding_attempt b
     where b.id = new.breeding_attempt_id_birth and b.year = v_year;
    if v_nest is distinct from new.nest_ringing then
      raise exception 'Nestling %: birth attempt % is not at nest % in %',
        coalesce(new.ring_number, new.id::text), new.breeding_attempt_id_birth, new.nest_ringing, v_year;
    end if;
  end if;
  return new;
end $$;

create trigger trg_individual_birth_attempt
  before insert or update of ringed_as, nest_ringing, ringed_date, breeding_attempt_id_birth
  on public.individual
  for each row execute function public.individual_check_birth_attempt();

-- 4. log_nest_check ------------------------------------------------------------------------------
-- p: nest_id, date (required); brood (1/2, empty = latest brood of that nest and year, else 1);
-- allow_same_day (true to save a 2nd check of the same nest on the same day);
-- observer, observers_additional, architecture, activity, detail, nr_observed_eggs, eggs_incubated,
-- eggs_collected, clutch, hatched, hatched_nr, fledged, fledged_nr, wet_inside_bool, remark.
-- A new attempt copies male and female from the other brood of the same nest and year (same pair).
create or replace function public.log_nest_check(p jsonb)
returns jsonb
language plpgsql
set search_path to 'public'
as $$
declare
  v_nest    public.site%rowtype;
  v_date    date := (p->>'date')::date;
  v_year    int  := extract(year from (p->>'date')::date);
  v_brood   smallint := nullif(p->>'brood', '')::smallint;
  v_ba      public.breeding_attempt%rowtype;
  v_created boolean := false;
  v_same    bigint;
  v_obs     bigint;
begin
  select * into v_nest from public.site where id = (p->>'nest_id')::bigint and type = 1;
  if v_nest.id is null then raise exception 'Nest % not found', p->>'nest_id'; end if;
  if v_date is null then raise exception 'Date is missing'; end if;
  if v_date > current_date then raise exception 'Date % is in the future', v_date; end if;

  select o.id into v_same
    from public.nest_observation o join public.breeding_attempt b on b.id = o.breeding_attempt_id
   where b.nest_id = v_nest.id and o.date = v_date limit 1;
  if v_same is not null and not coalesce((p->>'allow_same_day')::boolean, false) then
    raise exception 'Nest % already has a check on % (#%)', v_nest.site_code, v_date, v_same;
  end if;

  if v_brood is null then
    select coalesce(max(brood), 1) into v_brood from public.breeding_attempt
     where nest_id = v_nest.id and year = v_year;
  end if;

  select * into v_ba from public.breeding_attempt
   where nest_id = v_nest.id and year = v_year and brood = v_brood;
  if v_ba.id is null then
    insert into public.breeding_attempt (year, nest_id, brood, display_name, male_id, female_id)
    select v_year, v_nest.id, v_brood,
           concat_ws(' - ', v_year, coalesce(v_nest.name, v_nest.site_code), v_brood),
           o.male_id, o.female_id
      from (select 1) x
      left join lateral (select b.male_id, b.female_id from public.breeding_attempt b
                          where b.nest_id = v_nest.id and b.year = v_year limit 1) o on true
    returning * into v_ba;
    v_created := true;
  end if;

  insert into public.nest_observation
    (date, breeding_attempt_id, observer, observers_additional, architecture, activity, detail,
     nr_observed_eggs, eggs_incubated, eggs_collected, clutch, hatched, hatched_nr, fledged, fledged_nr,
     wet_inside_bool, remark)
  values
    (v_date, v_ba.id, (p->>'observer')::bigint, nullif(trim(p->>'observers_additional'), ''),
     (p->>'architecture')::bigint, (p->>'activity')::bigint, (p->>'detail')::bigint,
     (p->>'nr_observed_eggs')::int, (p->>'eggs_incubated')::boolean, (p->>'eggs_collected')::smallint,
     (p->>'clutch')::bigint, (p->>'hatched')::bigint, (p->>'hatched_nr')::int,
     (p->>'fledged')::bigint, (p->>'fledged_nr')::int,
     (p->>'wet_inside_bool')::boolean, nullif(trim(p->>'remark'), ''))
  returning id into v_obs;

  return jsonb_build_object('observation_id', v_obs, 'breeding_attempt_id', v_ba.id,
                            'attempt', v_ba.display_name, 'attempt_created', v_created);
end $$;

-- 5. add_nest ------------------------------------------------------------------------------------
-- p: river (code, e.g. SP), site_code, name, latitude, longitude, distance_from_spring_m (required);
-- date_first, remark. The transect is the nearest one within 300 m and must lie on that river.
-- distance_from_pdg_m follows the river's existing nests (pdg = a + b * spring distance, b in -1/0/1).
-- position = the two digits after the year in the site code (SP2648 -> 48), as in the existing codes.
create or replace function public.add_nest(p jsonb)
returns jsonb
language plpgsql
set search_path to 'public', 'ref'
as $$
declare
  v_code   text := upper(trim(p->>'site_code'));
  v_name   text := nullif(trim(p->>'name'), '');
  v_lat    double precision := (p->>'latitude')::double precision;
  v_lon    double precision := (p->>'longitude')::double precision;
  v_spr    int := (p->>'distance_from_spring_m')::int;
  v_river  ref.rivers%rowtype;
  v_tr     bigint;
  v_slope  int;
  v_icpt   int;
  v_id     bigint;
begin
  select * into v_river from ref.rivers where code = upper(trim(p->>'river'));
  if v_river.id is null then raise exception 'River % not found', p->>'river'; end if;
  if v_code !~ ('^' || v_river.code || '[0-9]{4}[A-Za-z]*$') then
    raise exception 'Site code % must look like %YYPP (year found, position), e.g. %2648',
      v_code, v_river.code, v_river.code;
  end if;
  if exists (select 1 from public.site where upper(site_code) = v_code) then
    raise exception 'Site code % already exists', v_code;
  end if;
  if v_lat is null or v_lon is null then raise exception 'Coordinates are missing'; end if;
  if v_spr is null or v_spr < 0 then raise exception 'Distance from spring is missing'; end if;

  v_tr := ref.nearest_transect(v_lat, v_lon, 300);
  if v_tr is null then
    raise exception 'Coordinates %, % are not within 300 m of any transect', v_lat, v_lon;
  end if;
  if (select river_id from ref.transects where id = v_tr) <> v_river.id then
    raise exception 'Coordinates %, % lie at transect %, not on %', v_lat, v_lon,
      (select transect_code from ref.transects where id = v_tr), v_river.name;
  end if;

  select round(regr_slope(distance_from_pdg_m, distance_from_spring_m))::int into v_slope
    from public.site s join ref.transects t on t.id = s.transect_id
   where s.type = 1 and t.river_id = v_river.id and s.distance_from_spring_m is not null;
  if v_slope is null or v_slope not in (-1, 0, 1) then
    raise exception 'Cannot derive distance from Punt dal Gall for % (slope %)', v_river.name, v_slope;
  end if;
  select round(avg(distance_from_pdg_m - v_slope * distance_from_spring_m))::int into v_icpt
    from public.site s join ref.transects t on t.id = s.transect_id
   where s.type = 1 and t.river_id = v_river.id and s.distance_from_spring_m is not null;

  insert into public.site
    (type, site_code, name, display_name, transect_id, latitude, longitude,
     distance_from_spring_m, distance_from_pdg_m, position, date_first, remark)
  values
    (1, v_code, coalesce(v_name, v_code), concat_ws(' - ', v_code, v_name), v_tr, v_lat, v_lon,
     v_spr, v_icpt + v_slope * v_spr, substring(v_code from 5 for 2)::smallint,
     (p->>'date_first')::date, nullif(trim(p->>'remark'), ''))
  returning id into v_id;

  return jsonb_build_object('nest_id', v_id, 'transect_id', v_tr);
end $$;

-- 6. nest_round ---------------------------------------------------------------------------------
-- Nests of one river (by code) in downstream order, each with its last check and the attempts of p_year.
create or replace function public.nest_round(p_river text, p_year int)
returns jsonb
language sql
stable
set search_path to 'public', 'ref'
as $$
  select coalesce(jsonb_agg(n order by n.distance_from_spring_m, n.site_code), '[]'::jsonb)
  from (
    select s.id, s.site_code, s.name, s.distance_from_spring_m, s.latitude, s.longitude, tr.transect_code,
           (select jsonb_build_object('date', o.date, 'architecture', a.code, 'activity', ac.code,
                                      'eggs', o.nr_observed_eggs, 'young', o.hatched_nr,
                                      'attempt', b.display_name)
              from public.nest_observation o
              join public.breeding_attempt b on b.id = o.breeding_attempt_id
              left join ref.nest_architectures a on a.id = o.architecture
              left join ref.nest_activities ac on ac.id = o.activity
             where b.nest_id = s.id
             order by o.date desc, o.id desc limit 1) as last_check,
           (select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'brood', b.brood,
                                                         'display_name', b.display_name,
                                                         'checks', (select count(*) from public.nest_observation o
                                                                     where o.breeding_attempt_id = b.id))
                                      order by b.brood), '[]'::jsonb)
              from public.breeding_attempt b where b.nest_id = s.id and b.year = p_year) as attempts
      from public.site s
      join ref.transects tr on tr.id = s.transect_id
      join ref.rivers r on r.id = tr.river_id
     where s.type = 1 and r.code = p_river
  ) n
$$;

-- Server only (service_role), like ring_bird.
revoke all on function public.log_nest_check(jsonb) from public, anon, authenticated;
revoke all on function public.add_nest(jsonb) from public, anon, authenticated;
revoke all on function public.nest_round(text, int) from public, anon, authenticated;
grant execute on function public.log_nest_check(jsonb) to service_role;
grant execute on function public.add_nest(jsonb) to service_role;
grant execute on function public.nest_round(text, int) to service_role;
grant select on ref.nest_activities, ref.nest_architectures, ref.nest_details, ref.outcomes to service_role;
