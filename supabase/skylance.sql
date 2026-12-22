-- Skylance community leaderboard. Run once in the same Supabase project as Tether
-- (SQL Editor > New query > Run). Safe to run again.

create table if not exists public.skylance_scores (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  nickname text not null check (char_length(nickname) between 2 and 16),
  score integer not null check (score >= 0),
  wave integer not null check (wave >= 1),
  duration_s real not null check (duration_s > 0),
  platform text not null check (platform in ('web', 'android')),
  version text
);
create index if not exists skylance_board on public.skylance_scores (score desc);
create index if not exists skylance_nick on public.skylance_scores (nickname, created_at);

grant usage on schema public to anon, authenticated;
grant select on public.skylance_scores to anon, authenticated;
alter table public.skylance_scores enable row level security;
drop policy if exists "anyone can read skylance scores" on public.skylance_scores;
create policy "anyone can read skylance scores" on public.skylance_scores
  for select to anon, authenticated using (true);

create or replace function public.submit_skylance(
  p_nickname text, p_score int, p_wave int, p_duration_s real, p_platform text, p_version text
) returns bigint
language plpgsql security definer set search_path = public as $$
declare
  new_id bigint;
  nick text := btrim(p_nickname);
begin
  if nick !~ '^[A-Za-z0-9 _.-]{2,16}$' then raise exception 'bad nickname'; end if;
  if p_duration_s > 7200 then raise exception 'game too long'; end if;
  -- sanity checks: points and waves can only come so fast
  if p_score > p_duration_s * 1500 + 5000 then raise exception 'implausible score'; end if;
  if p_wave > p_duration_s / 8 + 2 then raise exception 'implausible wave'; end if;
  if exists (select 1 from skylance_scores where nickname = nick and created_at > now() - interval '15 seconds') then
    raise exception 'too many submissions';
  end if;
  insert into skylance_scores (nickname, score, wave, duration_s, platform, version)
  values (nick, p_score, p_wave, p_duration_s, p_platform, p_version)
  returning id into new_id;
  return new_id;
end $$;

revoke all on function public.submit_skylance(text, int, int, real, text, text) from public;
grant execute on function public.submit_skylance(text, int, int, real, text, text) to anon, authenticated;

create or replace function public.get_skylance_board(p_since timestamptz default '-infinity', p_limit int default 50)
returns table (id bigint, created_at timestamptz, nickname text, score int, wave int, platform text)
language sql stable set search_path = public as $$
  select * from (
    select distinct on (s.nickname) s.id, s.created_at, s.nickname, s.score, s.wave, s.platform
    from skylance_scores s
    where s.created_at >= p_since
    order by s.nickname, s.score desc
  ) best
  order by best.score desc
  limit least(greatest(p_limit, 1), 100);
$$;
grant execute on function public.get_skylance_board(timestamptz, int) to anon, authenticated;
