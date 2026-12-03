-- Music recommendations: aggregate counters only.
--
-- Nothing here stores a person's history for long: event rows are short-lived
-- (30 days by default, see purge_old_recommendation_events), while the tallies a
-- recommendation is blended from are counters that hold no player identity.

create table if not exists public.recommendation_events (
  id bigint generated always as identity primary key,
  installation_id uuid not null,
  region_code text,
  arrangement_id text not null,
  event text not null check (event in (
    'recommendation_requested',
    'arrangement_selected',
    'playback_started',
    'arrangement_skipped',
    'playback_milestone'
  )),
  app_version text,
  created_at timestamptz not null default now()
);

create index if not exists recommendation_events_received_idx
  on public.recommendation_events (created_at);

-- One row per distinct opted-in installation in a region. Only the count is ever
-- read, never to name a person: a raw play count cannot stand in for this.
create table if not exists public.region_installations (
  region_code text not null,
  installation_id uuid not null,
  first_seen timestamptz not null default now(),
  primary key (region_code, installation_id)
);

-- Aggregate counters per region and arrangement. Exposure is counted, but it is
-- never treated as approval: only explicit positive or negative feedback moves
-- the mean a recommendation is drawn from.
create table if not exists public.recommendation_tallies (
  region_code text not null,
  arrangement_id text not null,
  positive bigint not null default 0,
  negative bigint not null default 0,
  exposures bigint not null default 0,
  updated_at timestamptz not null default now(),
  primary key (region_code, arrangement_id)
);

create or replace function public.record_recommendation_event(
  p_installation uuid,
  p_region text,
  p_arrangement text,
  p_event text,
  p_positive bigint,
  p_negative bigint
) returns void
language plpgsql security definer as $$
begin
  if p_region is null or length(p_region) > 8 or p_arrangement = '' then
    return;
  end if;
  if p_event not in (
    'recommendation_requested', 'arrangement_selected', 'playback_started',
    'arrangement_skipped', 'playback_milestone'
  ) then
    return;
  end if;

  insert into public.recommendation_events
    (installation_id, region_code, arrangement_id, event)
  values
    (p_installation, p_region, p_arrangement, p_event);

  insert into public.region_installations (region_code, installation_id)
  values (p_region, p_installation)
  on conflict do nothing;

  insert into public.recommendation_tallies
    (region_code, arrangement_id, positive, negative, exposures)
  values
    (p_region, p_arrangement, greatest(p_positive, 0), greatest(p_negative, 0),
     case when p_positive = 0 and p_negative = 0 then 1 else 0 end)
  on conflict (region_code, arrangement_id) do update set
    positive = public.recommendation_tallies.positive + excluded.positive,
    negative = public.recommendation_tallies.negative + excluded.negative,
    exposures = public.recommendation_tallies.exposures + excluded.exposures,
    updated_at = now();
end;
$$;

revoke all on function
  public.record_recommendation_event(uuid, text, text, text, bigint, bigint)
  from public, anon, authenticated;

-- Short-lived event rows. The initial default is 30 days, as in the privacy plan.
create or replace function public.purge_old_recommendation_events(p_days int default 30)
returns bigint language sql security definer as $$
  with removed as (
    delete from public.recommendation_events
    where created_at < now() - make_interval(days => p_days)
    returning 1
  )
  select count(*) from removed;
$$;

revoke all on function public.purge_old_recommendation_events(int) from public;
