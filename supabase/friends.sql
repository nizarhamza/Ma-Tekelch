-- Friends, chats and invitations. Run in Supabase: SQL Editor > New query >
-- paste > Run. Running it again changes nothing, and brings the functions up to
-- date. See README.md for the switch that has to be on as well.
--
-- Nobody can touch these tables directly. The app calls the functions below, and
-- each of them checks who is asking.

-- One row of numbers for messages and friendships, so that a phone only has to
-- remember the last number it has seen.
create sequence if not exists public.social_seq;

create table if not exists public.social_people (
  id uuid primary key references auth.users (id) on delete cascade,
  name text not null check (char_length(name) between 1 and 14),
  -- Whoever has it can ask to be a friend.
  code text not null unique,
  -- Hash of a secret that lets another account take this one over.
  claim text unique,
  created_at timestamptz not null default now()
);

create table if not exists public.social_links (
  a uuid not null references public.social_people (id) on delete cascade,
  b uuid not null references public.social_people (id) on delete cascade,
  asker uuid not null,
  accepted boolean not null default false,
  seq bigint not null default nextval('public.social_seq'),
  primary key (a, b),
  check (a < b)
);
create index if not exists social_links_b on public.social_links (b);

create table if not exists public.social_chats (
  id uuid primary key default gen_random_uuid(),
  -- Both ids of a chat between two friends. Null for a group.
  pair text unique,
  name text not null default '' check (char_length(name) <= 30),
  owner uuid references public.social_people (id) on delete set null
);

create table if not exists public.social_members (
  chat uuid not null references public.social_chats (id) on delete cascade,
  person uuid not null references public.social_people (id) on delete cascade,
  -- The last message this person has read, and the last one before they came.
  read bigint not null default 0,
  since bigint not null default 0,
  primary key (chat, person)
);
create index if not exists social_members_person on public.social_members (person);

create table if not exists public.social_messages (
  id bigint primary key default nextval('public.social_seq'),
  chat uuid not null references public.social_chats (id) on delete cascade,
  sender uuid references public.social_people (id) on delete set null,
  -- A text, an invitation to a game, or new members of a group.
  kind text not null check (kind in ('text', 'game', 'added')),
  body text not null check (char_length(body) between 1 and 500),
  -- Who is invited, or was added.
  guests uuid[] not null default '{}',
  -- Chosen by the phone, so that sending twice does not write twice.
  nonce uuid not null,
  at timestamptz not null default now(),
  unique (sender, nonce)
);
create index if not exists social_messages_chat on public.social_messages (chat, id);

-- Lets the app look for news while it is closed, without signing in.
create table if not exists public.social_watches (
  key text primary key,
  person uuid not null references public.social_people (id) on delete cascade,
  at timestamptz not null default now()
);
create index if not exists social_watches_person on public.social_watches (person);

do $$
declare t text;
begin
  foreach t in array array['people', 'links', 'chats', 'members', 'messages', 'watches'] loop
    execute format('alter table public.social_%s enable row level security', t);
    execute format('revoke all on public.social_%s from public, anon, authenticated', t);
  end loop;
end $$;
revoke all on sequence public.social_seq from public, anon, authenticated;

-- ---------------------------------------------------------------- For inside

create or replace function public.social_hash(p text) returns text
language sql immutable set search_path = '' as
$$ select encode(sha256(convert_to(p, 'utf8')), 'hex') $$;

-- Without letters and digits that look alike.
create or replace function public.social_code() returns text
language sql volatile set search_path = '' as $$
  select string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', 1 + get_byte(b, i) % 32, 1), '')
  from (select decode(replace(gen_random_uuid()::text, '-', ''), 'hex') b) r,
    -- Bytes 6 and 8 of a uuid are not random.
    unnest(array[0, 1, 2, 3, 4, 5, 9, 10]) i
$$;

create or replace function public.social_name(p text) returns text
language sql immutable set search_path = '' as
$$ select trim(left(trim(regexp_replace(coalesce(p, ''), '\s+', ' ', 'g')), 14)) $$;

-- Who is asking. Fails for somebody who has not started with friends.
create or replace function public.social_me() returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := auth.uid();
begin
  if not exists (select from public.social_people where id = me) then
    raise exception 'social:nobody';
  end if;
  return me;
end $$;

-- Tells the phones of these people to look for news. It says nothing else.
create or replace function public.social_nudge(p_people uuid[]) returns void
language plpgsql security definer set search_path = '' as $$
declare p uuid;
begin
  foreach p in array coalesce(p_people, '{}') loop
    begin
      perform realtime.send('{}'::jsonb, 'news', 'social:' || p, true);
    exception when others then
      null; -- The phone looks again by itself later.
    end;
  end loop;
end $$;

create or replace function public.social_nudge_chat(p_chat uuid) returns void
language sql security definer set search_path = '' as $$
  select public.social_nudge(array_agg(person)) from public.social_members where chat = p_chat
$$;

create or replace function public.social_are_friends(p uuid, q uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select from public.social_links
    where a = least(p, q) and b = greatest(p, q) and accepted
  )
$$;

create or replace function public.social_direct(p uuid, q uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare c uuid;
begin
  insert into public.social_chats (pair) values (least(p, q) || ':' || greatest(p, q))
    on conflict (pair) do nothing returning id into c;
  if c is not null then
    insert into public.social_members (chat, person) values (c, p), (c, q);
  end if;
end $$;

-- What [p] may see of a message. The code of a room is only for its guests.
create or replace function public.social_show(m public.social_messages, p uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', m.id, 'chat', m.chat, 'sender', m.sender, 'kind', m.kind,
    'name', coalesce((select name from public.social_people where id = m.sender), ''),
    'body', case when m.kind = 'game' and p <> all (m.guests) and p is distinct from m.sender
      then '' else m.body end,
    'guests', coalesce((
      select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name))
      from public.social_people g where g.id = any (m.guests)
    ), '[]'),
    'nonce', m.nonce,
    'age', floor(extract(epoch from now() - m.at))
  )
$$;

create or replace function public.social_may_write(p_chat uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare me uuid := public.social_me();
begin
  if not exists (
    select from public.social_members where chat = p_chat and person = me
  ) then
    raise exception 'social:gone';
  end if;
  if (select count(*) from public.social_messages
      where sender = me and at > now() - interval '1 minute') >= 30 then
    raise exception 'social:slow';
  end if;
  return me;
end $$;

create or replace function public.social_write(
  p_chat uuid, p_sender uuid, p_kind text, p_body text, p_guests uuid[], p_nonce uuid
) returns void
language plpgsql security definer set search_path = '' as $$
declare fresh bigint;
begin
  insert into public.social_messages (chat, sender, kind, body, guests, nonce)
    values (p_chat, p_sender, p_kind, p_body, p_guests, p_nonce)
    on conflict (sender, nonce) do nothing returning id into fresh;
  if fresh is null then return; end if;
  update public.social_members set read = greatest(read, fresh)
    where chat = p_chat and person = p_sender;
  perform public.social_nudge_chat(p_chat);
end $$;

create or replace function public.social_must_own(p_chat uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare me uuid := public.social_me();
begin
  -- Locked, so that two calls at once cannot fill a group beyond its limit.
  perform from public.social_chats where id = p_chat and pair is null and owner = me for update;
  if not found then raise exception 'social:gone'; end if;
  return me;
end $$;

create or replace function public.social_add(p_chat uuid, p_people uuid[]) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); fresh uuid[]; start bigint;
begin
  select array_agg(distinct p) into fresh from unnest(p_people) p
    where not exists (select from public.social_members where chat = p_chat and person = p);
  if fresh is null then return; end if;
  if exists (select from unnest(fresh) p where not public.social_are_friends(me, p)) then
    raise exception 'social:stranger';
  end if;
  if (select count(*) from public.social_members where chat = p_chat) + cardinality(fresh) > 20 then
    raise exception 'social:full';
  end if;
  start := nextval('public.social_seq');
  insert into public.social_members (chat, person, read, since)
    select p_chat, p, start, start from unnest(fresh) p;
  perform public.social_write(p_chat, me, 'added',
    (select name from public.social_chats where id = p_chat), fresh, gen_random_uuid());
end $$;

-- --------------------------------------------------------------- For the app

-- Starts with friends, or changes the name that they see.
create or replace function public.social_start(p_name text) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); clean text := public.social_name(p_name);
begin
  if me is null or clean = '' then raise exception 'social:nobody'; end if;
  insert into public.social_people (id, name, code) values (me, clean, public.social_code())
    on conflict (id) do update set name = excluded.name;
end $$;

-- Everything this person has, with the messages after [p_after]. With 0, the
-- latest of each chat. Null for somebody who has not started.
create or replace function public.social_sync(p_after bigint default 0) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := auth.uid(); person public.social_people; texts jsonb;
begin
  select * into person from public.social_people where id = me;
  if not found then return null; end if;
  if p_after <= 0 then
    select jsonb_agg(public.social_show(m, me) order by m.id) into texts
      from public.social_members s
      cross join lateral (
        select x.* from public.social_messages x
        where x.chat = s.chat and x.id > s.since order by x.id desc limit 30
      ) y
      join public.social_messages m on m.id = y.id
      where s.person = me;
  else
    -- A message can become visible after one with a higher number, so the last
    -- ones are sent again.
    select jsonb_agg(public.social_show(m, me) order by m.id) into texts
      from (
        select x.id from public.social_members s
        join public.social_messages x on x.chat = s.chat and x.id > s.since
        where s.person = me and x.id > p_after - 100 order by x.id limit 301
      ) y join public.social_messages m on m.id = y.id;
  end if;
  return jsonb_build_object(
    'me', jsonb_build_object('id', me, 'name', person.name, 'code', person.code),
    'friends', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', p.id, 'name', p.name, 'seq', l.seq,
        'state', case when l.accepted then 'friend' when l.asker = me then 'asked' else 'asks' end
      ) order by l.seq)
      from public.social_links l
      join public.social_people p on p.id = case when l.a = me then l.b else l.a end
      where me in (l.a, l.b)
    ), '[]'),
    'chats', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', c.id, 'name', c.name, 'group', c.pair is null, 'mine', c.owner is not distinct from me,
        'owner', c.owner, 'read', s.read,
        'unread', (select count(*) from public.social_messages x where x.chat = c.id
          and x.id > greatest(s.read, s.since) and x.sender is distinct from me),
        'members', (select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name) order by p.name)
          from public.social_members o join public.social_people p on p.id = o.person
          where o.chat = c.id)
      ))
      from public.social_members s join public.social_chats c on c.id = s.chat
      where s.person = me
    ), '[]'),
    'messages', coalesce(texts, '[]'),
    -- Too many at once: the phone starts again from 0.
    'more', p_after > 0 and coalesce(jsonb_array_length(texts), 0) > 300
  );
end $$;

create or replace function public.social_history(p_chat uuid, p_before bigint) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(public.social_show(m, auth.uid()) order by m.id), '[]')
  from (
    select x.id from public.social_members s
    join public.social_messages x on x.chat = s.chat and x.id > s.since
    where s.chat = p_chat and s.person = auth.uid() and x.id < p_before
    order by x.id desc limit 50
  ) y join public.social_messages m on m.id = y.id
$$;

-- Asks the owner of a code to be friends. Accepts when they have asked already.
create or replace function public.social_ask(p_code text) returns text
language plpgsql security definer set search_path = '' as $$
declare me uuid := public.social_me(); other uuid; yes boolean; who uuid;
begin
  select id into other from public.social_people where code = upper(trim(p_code));
  if other is null then return 'unknown'; end if;
  if other = me then return 'self'; end if;
  if (select count(*) from public.social_links where me in (a, b)) >= 200
    or (select count(*) from public.social_links where other in (a, b)) >= 200 then
    return 'full';
  end if;
  select accepted into yes from public.social_links
    where a = least(me, other) and b = greatest(me, other);
  if yes then return 'friends'; end if;
  insert into public.social_links (a, b, asker) values (least(me, other), greatest(me, other), me)
    on conflict (a, b) do update set
      accepted = social_links.accepted or social_links.asker <> excluded.asker,
      seq = excluded.seq
    returning accepted, asker into yes, who;
  if yes then perform public.social_direct(me, other); end if;
  perform public.social_nudge(array[me, other]);
  return case when yes then 'friends' else 'asked' end;
end $$;

create or replace function public.social_answer(p_person uuid, p_yes boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := public.social_me();
begin
  if p_yes then
    update public.social_links set accepted = true, seq = nextval('public.social_seq')
      where a = least(me, p_person) and b = greatest(me, p_person)
        and asker = p_person and not accepted;
    if found then perform public.social_direct(me, p_person); end if;
  else
    delete from public.social_links
      where a = least(me, p_person) and b = greatest(me, p_person)
        and asker = p_person and not accepted;
  end if;
  perform public.social_nudge(array[me, p_person]);
end $$;

-- Ends a friendship with its chat, or takes back a question.
create or replace function public.social_unfriend(p_person uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := public.social_me();
begin
  delete from public.social_links where a = least(me, p_person) and b = greatest(me, p_person);
  if not found then return; end if;
  delete from public.social_chats where pair = least(me, p_person) || ':' || greatest(me, p_person);
  perform public.social_nudge(array[me, p_person]);
end $$;

-- The old code stops working, for somebody who gave it to the wrong people.
create or replace function public.social_new_code() returns void
language sql security definer set search_path = '' as $$
  update public.social_people set code = public.social_code() where id = auth.uid()
$$;

create or replace function public.social_send(p_chat uuid, p_text text, p_nonce uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := public.social_may_write(p_chat);
begin
  perform public.social_write(p_chat, me, 'text', trim(p_text), '{}', p_nonce);
end $$;

-- Invites up to three members of a chat to the room [p_code].
create or replace function public.social_invite(
  p_chat uuid, p_code text, p_guests uuid[], p_nonce uuid
) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := public.social_may_write(p_chat);
begin
  if p_code !~ '^[A-HJ-NP-Z2-9]{5}$' or coalesce(cardinality(p_guests), 0) not between 1 and 3
    or exists (select from unnest(p_guests) g where g = me or not exists (
      select from public.social_members where chat = p_chat and person = g)) then
    raise exception 'social:gone';
  end if;
  perform public.social_write(p_chat, me, 'game', p_code, p_guests, p_nonce);
end $$;

create or replace function public.social_read(p_chat uuid, p_id bigint) returns void
language plpgsql security definer set search_path = '' as $$
begin
  -- Never beyond the last message, or later ones would count as read.
  update public.social_members set read = greatest(read, least(p_id,
      (select coalesce(max(id), 0) from public.social_messages where chat = p_chat)))
    where chat = p_chat and person = auth.uid() and read < p_id;
  -- For the other phones of the same person.
  if found then perform public.social_nudge(array[auth.uid()]); end if;
end $$;

create or replace function public.social_group(p_name text, p_people uuid[]) returns uuid
language plpgsql security definer set search_path = '' as $$
declare me uuid := public.social_me(); c uuid; clean text := left(trim(p_name), 30);
begin
  if clean = '' or coalesce(cardinality(p_people), 0) = 0 then raise exception 'social:gone'; end if;
  if (select count(*) from public.social_chats where owner = me) >= 30 then
    raise exception 'social:full';
  end if;
  insert into public.social_chats (name, owner) values (clean, me) returning id into c;
  insert into public.social_members (chat, person) values (c, me);
  perform public.social_add(c, p_people);
  return c;
end $$;

create or replace function public.social_group_add(p_chat uuid, p_people uuid[]) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.social_must_own(p_chat);
  perform public.social_add(p_chat, p_people);
end $$;

create or replace function public.social_group_rename(p_chat uuid, p_name text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.social_must_own(p_chat);
  if trim(p_name) = '' then return; end if;
  update public.social_chats set name = left(trim(p_name), 30) where id = p_chat;
  perform public.social_nudge_chat(p_chat);
end $$;

-- The owner sends somebody away, or anybody leaves.
create or replace function public.social_group_remove(p_chat uuid, p_person uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := public.social_me();
begin
  if p_person <> me then perform public.social_must_own(p_chat); end if;
  delete from public.social_members m using public.social_chats c
    where m.chat = p_chat and m.person = p_person and c.id = p_chat and c.pair is null;
  if not found then return; end if;
  -- The group goes on with another owner, or ends with its last member.
  update public.social_chats set owner = (
      select person from public.social_members where chat = p_chat order by since, person limit 1)
    where id = p_chat and owner = p_person;
  delete from public.social_chats c where c.id = p_chat
    and not exists (select from public.social_members where chat = c.id);
  perform public.social_nudge_chat(p_chat);
  perform public.social_nudge(array[p_person]);
end $$;

-- Erases this person with their friends, chats and messages.
create or replace function public.social_quit() returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := public.social_me(); near uuid[]; c uuid;
begin
  select array_agg(distinct o.person) into near from public.social_members s
    join public.social_members o on o.chat = s.chat where s.person = me and o.person <> me;
  for c in select s.chat from public.social_members s
    join public.social_chats g on g.id = s.chat where s.person = me and g.pair is null
  loop
    perform public.social_group_remove(c, me);
  end loop;
  delete from public.social_chats g using public.social_members s
    where s.chat = g.id and s.person = me;
  delete from public.social_messages where sender = me;
  delete from public.social_people where id = me;
  perform public.social_nudge(near);
end $$;

-- A secret with which the Google account of the same person takes over the
-- friends that were made before signing in.
create or replace function public.social_claim() returns text
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); secret text := gen_random_uuid()::text || gen_random_uuid()::text;
begin
  update public.social_people set claim = public.social_hash(secret) where id = me;
  return case when found then secret end;
end $$;

create or replace function public.social_take(p_secret text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid(); old public.social_people; l record; c record; other uuid; twin uuid;
begin
  if me is null then return false; end if;
  select * into old from public.social_people
    where claim = public.social_hash(p_secret) for update;
  if not found or old.id = me then return false; end if;

  update public.social_people set code = public.social_code() where id = old.id;
  insert into public.social_people (id, name, code) values (me, old.name, old.code)
    on conflict (id) do nothing;

  for l in select * from public.social_links where old.id in (a, b) loop
    other := case when l.a = old.id then l.b else l.a end;
    continue when other = me;
    insert into public.social_links (a, b, asker, accepted) values (
      least(me, other), greatest(me, other),
      case when l.asker = old.id then me else other end, l.accepted)
    on conflict (a, b) do update set accepted = social_links.accepted or excluded.accepted
      or social_links.asker <> excluded.asker;
  end loop;

  for c in select g.id, g.pair, s.read, s.since from public.social_members s
    join public.social_chats g on g.id = s.chat where s.person = old.id
  loop
    if c.pair is null then
      insert into public.social_members (chat, person, read, since)
        values (c.id, me, c.read, c.since)
        on conflict (chat, person) do update set
          read = greatest(social_members.read, excluded.read),
          since = least(social_members.since, excluded.since);
      continue;
    end if;
    select person into other from public.social_members where chat = c.id and person <> old.id;
    if other is null or other = me then
      delete from public.social_chats where id = c.id;
      continue;
    end if;
    select id into twin from public.social_chats
      where pair = least(me, other) || ':' || greatest(me, other);
    if twin is null then
      update public.social_chats set pair = least(me, other) || ':' || greatest(me, other)
        where id = c.id;
      insert into public.social_members (chat, person, read, since)
        values (c.id, me, c.read, c.since);
    else
      update public.social_messages set chat = twin where chat = c.id;
      update public.social_members set read = greatest(read, c.read)
        where chat = twin and person = me;
      delete from public.social_chats where id = c.id;
    end if;
  end loop;

  update public.social_messages set sender = me where sender = old.id;
  update public.social_messages set guests = array_replace(guests, old.id, me)
    where old.id = any (guests);
  update public.social_chats set owner = me where owner = old.id;
  delete from public.social_people where id = old.id;

  for l in select * from public.social_links where me in (a, b) and accepted loop
    perform public.social_direct(l.a, l.b);
    perform public.social_nudge(array[case when l.a = me then l.b else l.a end]);
  end loop;
  perform public.social_nudge(array[me]);
  return true;
end $$;

-- ------------------------------------------------ While the app is closed

-- [p_key] is a secret of one phone. It can only read news, nothing else.
create or replace function public.social_watch(p_key text) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := public.social_me();
begin
  if char_length(p_key) < 32 then raise exception 'social:nobody'; end if;
  insert into public.social_watches (key, person) values (public.social_hash(p_key), me)
    on conflict (key) do update set person = excluded.person, at = now();
  delete from public.social_watches where key in (
    select key from public.social_watches where person = me order by at desc offset 5);
end $$;

create or replace function public.social_unwatch(p_key text) returns void
language sql security definer set search_path = '' as
$$ delete from public.social_watches where key = public.social_hash(p_key) $$;

-- What has not been read and is newer than [p_after]. Null for an unknown key.
create or replace function public.social_news(p_key text, p_after bigint) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare me uuid; news jsonb;
begin
  select person into me from public.social_watches where key = public.social_hash(p_key);
  if me is null then return null; end if;
  select coalesce(jsonb_agg(n.item order by n.seq), '[]') into news from (
    select * from (
      select m.id as seq, jsonb_build_object(
        'seq', m.id, 'kind', m.kind, 'chat', m.chat, 'body', m.body,
        'name', coalesce(p.name, ''),
        'group', case when c.pair is null then c.name else '' end) as item
      from public.social_members s
      join public.social_chats c on c.id = s.chat
      join public.social_messages m on m.chat = s.chat
        and m.id > greatest(s.read, s.since, p_after)
      left join public.social_people p on p.id = m.sender
      where s.person = me and m.sender is distinct from me
        and (m.kind = 'text' or me = any (m.guests))
        -- An old invitation leads to an empty room.
        and (m.kind <> 'game' or m.at > now() - interval '30 minutes')
      union all
      select l.seq, jsonb_build_object(
        'seq', l.seq, 'kind', case when l.accepted then 'accepted' else 'asks' end,
        'chat', '', 'body', '', 'name', p.name, 'group', '')
      from public.social_links l
      join public.social_people p on p.id = case when l.a = me then l.b else l.a end
      where me in (l.a, l.b) and l.seq > p_after and (l.asker = me) = l.accepted
    ) every_one order by seq desc limit 20
  ) n;
  return news;
end $$;

-- ------------------------------------------------------------ Who may call

do $$
declare f record;
begin
  for f in
    select p.oid::regprocedure as called, p.proname as name
    from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'social\_%'
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f.called);
    if f.name in ('social_start', 'social_sync', 'social_history', 'social_ask', 'social_answer',
      'social_unfriend', 'social_new_code', 'social_send', 'social_invite', 'social_read',
      'social_group', 'social_group_add', 'social_group_rename', 'social_group_remove',
      'social_quit', 'social_claim', 'social_take', 'social_watch') then
      execute format('grant execute on function %s to authenticated', f.called);
    elsif f.name in ('social_unwatch', 'social_news') then
      execute format('grant execute on function %s to anon, authenticated', f.called);
    end if;
  end loop;
end $$;

-- Everybody hears only their own channel, and nobody can speak on it.
drop policy if exists "social news" on realtime.messages;
create policy "social news" on realtime.messages for select to authenticated
  using (realtime.topic() = 'social:' || (select auth.uid())::text);

-- Lets the app find the functions at once.
notify pgrst, 'reload schema';
