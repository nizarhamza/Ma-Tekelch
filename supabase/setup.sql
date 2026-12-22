-- Run once in Supabase: SQL Editor > New query > paste > Run.
-- Keeps the name and statistics of players who sign in with Google.
-- Everybody can only see and change their own row.

create table if not exists public.players (
  id uuid primary key references auth.users (id) on delete cascade,
  name text not null default '' check (char_length(name) <= 40),
  games jsonb not null default '[]'
    check (jsonb_typeof(games) = 'array' and pg_column_size(games) < 400000),
  -- Milliseconds. Games older than this were erased by the player.
  erased_at bigint not null default 0,
  updated_at timestamptz not null default now()
);

alter table public.players enable row level security;

revoke all on public.players from anon;
grant select, insert, update, delete on public.players to authenticated;

drop policy if exists "players see their own row" on public.players;
create policy "players see their own row" on public.players
  for select to authenticated using ((select auth.uid()) = id);

drop policy if exists "players add their own row" on public.players;
create policy "players add their own row" on public.players
  for insert to authenticated with check ((select auth.uid()) = id);

drop policy if exists "players change their own row" on public.players;
create policy "players change their own row" on public.players
  for update to authenticated
  using ((select auth.uid()) = id) with check ((select auth.uid()) = id);

drop policy if exists "players delete their own row" on public.players;
create policy "players delete their own row" on public.players
  for delete to authenticated using ((select auth.uid()) = id);
