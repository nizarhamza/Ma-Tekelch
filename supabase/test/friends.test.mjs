// Runs friends.sql in a Postgres inside Node: npm install, then npm test.
import { PGlite } from '@electric-sql/pglite';
import { readFileSync } from 'node:fs';
import { randomUUID } from 'node:crypto';
import test from 'node:test';
import assert from 'node:assert/strict';

const sql = readFileSync(new URL('../friends.sql', import.meta.url), 'utf8');

/** What Supabase brings along. */
const supabase = `
  create role anon; create role authenticated;
  grant usage on schema public to anon, authenticated;
  alter default privileges in schema public grant all on tables to anon, authenticated;
  alter default privileges in schema public grant all on functions to anon, authenticated;
  alter default privileges in schema public grant all on sequences to anon, authenticated;
  create schema auth; create schema realtime;
  grant usage on schema auth, realtime to anon, authenticated;
  create table auth.users (id uuid primary key);
  create function auth.uid() returns uuid language sql stable as
    $$ select nullif(current_setting('app.uid', true), '')::uuid $$;
  create table realtime.messages (topic text, extension text);
  alter table realtime.messages enable row level security;
  create function realtime.topic() returns text language sql stable as
    $$ select current_setting('app.topic', true) $$;
  create table public.nudges (topic text);
  create function realtime.send(payload jsonb, event text, topic text, private boolean)
    returns void language sql as $$ insert into public.nudges values (topic) $$;
`;

const ready = (async () => {
  const db = new PGlite();
  await db.exec(supabase);
  await db.exec(sql);
  await db.exec(sql); // Running it twice must be harmless.
  return db;
})();

async function world() {
  const db = await ready;
  // Tests run one after the other, each with nothing left of the one before.
  await db.exec(`reset role; truncate auth.users, public.social_chats, public.nudges,
    realtime.messages cascade; revoke all on realtime.messages from authenticated`);
  const as = async (role, id, query, args) => {
    await db.exec(`reset role; select set_config('app.uid', '${id ?? ''}', false); set role ${role};`);
    try {
      return (await db.query(query, args)).rows;
    } finally {
      await db.exec('reset role');
    }
  };
  const call = async (role, id, name, args) => {
    const keys = Object.keys(args);
    const list = keys.map((k, i) => `${k} => $${i + 1}`).join(', ');
    const rows = await as(role, id, `select public.${name}(${list}) as r`, Object.values(args));
    return typeof rows[0].r === 'bigint' ? Number(rows[0].r) : rows[0].r;
  };
  const stranger = (name, args = {}) => call('anon', null, name, args);
  const person = async (name) => {
    const id = randomUUID();
    await db.query('insert into auth.users values ($1)', [id]);
    const p = {
      id,
      do: (fn, args = {}) => call('authenticated', id, fn, args),
      sql: (q) => as('authenticated', id, q),
      sync: (after = 0) => call('authenticated', id, 'social_sync', { p_after: after }),
      send: (chat, text, nonce = randomUUID()) =>
        call('authenticated', id, 'social_send', { p_chat: chat, p_text: text, p_nonce: nonce }),
    };
    if (name) await p.do('social_start', { p_name: name });
    return p;
  };
  const befriend = async (a, b) => {
    const code = (await b.sync()).me.code;
    await a.do('social_ask', { p_code: code });
    await b.do('social_answer', { p_person: a.id, p_yes: true });
    return (await a.sync()).chats.find((c) => !c.group && c.members.some((m) => m.id === b.id)).id;
  };
  return { db, person, befriend, stranger };
}

const refuses = (promise, why) => assert.rejects(promise, why);

test('asking, accepting, writing and reading', async () => {
  const { person, db } = await world();
  const [ali, lina] = [await person('  Ali  '), await person('Lina with a long name')];
  const me = (await lina.sync()).me;
  assert.match(me.code, /^[A-HJ-NP-Z2-9]{8}$/);
  assert.equal(me.name, 'Lina with a lo');
  assert.equal((await ali.sync()).me.name, 'Ali');

  assert.equal(await ali.do('social_ask', { p_code: 'NOTACODE' }), 'unknown');
  assert.equal(await lina.do('social_ask', { p_code: me.code }), 'self');
  assert.equal(await ali.do('social_ask', { p_code: me.code.toLowerCase() }), 'asked');
  assert.equal((await ali.sync()).friends[0].state, 'asked');
  assert.equal((await lina.sync()).friends[0].state, 'asks');
  assert.deepEqual((await lina.sync()).chats, []);

  // Asking does not let anybody answer for the other.
  await ali.do('social_answer', { p_person: lina.id, p_yes: true });
  assert.equal((await ali.sync()).friends[0].state, 'asked');

  await db.exec('delete from nudges');
  await lina.do('social_answer', { p_person: ali.id, p_yes: true });
  const topics = (await db.query('select topic from nudges order by 1')).rows.map((r) => r.topic);
  assert.deepEqual(topics, [`social:${ali.id}`, `social:${lina.id}`].sort());

  const chat = (await ali.sync()).chats[0];
  assert.equal(chat.group, false);
  const nonce = randomUUID();
  await ali.send(chat.id, ' Ija nal3bou ', nonce);
  await ali.send(chat.id, 'Ija nal3bou', nonce); // Sent again on a bad network.
  const got = await lina.sync();
  assert.equal(got.messages.length, 1);
  assert.equal(got.messages[0].body, 'Ija nal3bou');
  assert.equal(got.messages[0].name, 'Ali');
  assert.equal(got.chats[0].unread, 1);
  assert.equal((await ali.sync()).chats[0].unread, 0);
  // Reading ahead does not hide what comes later.
  await lina.do('social_read', { p_chat: chat.id, p_id: 999999 });
  assert.equal((await lina.sync()).chats[0].unread, 0);
  await ali.send(chat.id, 'Win enti?');
  const after = await lina.sync(got.messages[0].id + 100);
  assert.equal(after.chats[0].unread, 1);
  assert.deepEqual(after.messages.map((m) => m.body).at(-1), 'Win enti?');
  await refuses(ali.send(chat.id, '   '));
  await refuses(ali.send(chat.id, 'x'.repeat(501)));
});

test('two people who ask each other are friends', async () => {
  const { person } = await world();
  const [a, b] = [await person('A'), await person('B')];
  await a.do('social_ask', { p_code: (await b.sync()).me.code });
  assert.equal(await b.do('social_ask', { p_code: (await a.sync()).me.code }), 'friends');
  assert.equal((await a.sync()).chats.length, 1);
  assert.equal(await a.do('social_ask', { p_code: (await b.sync()).me.code }), 'friends');
  // An old code stops working.
  const old = (await b.sync()).me.code;
  await b.do('social_new_code');
  assert.equal(await (await person('C')).do('social_ask', { p_code: old }), 'unknown');
});

test('strangers see and do nothing', async () => {
  const { person, befriend, stranger, db } = await world();
  const [a, b, eve] = [await person('A'), await person('B'), await person('Eve')];
  const chat = await befriend(a, b);
  await a.send(chat, 'secret');
  assert.deepEqual((await eve.sync()).messages, []);
  assert.deepEqual(await eve.do('social_history', { p_chat: chat, p_before: 9999 }), []);
  await refuses(eve.send(chat, 'hello'), /social:gone/);
  await refuses(eve.do('social_invite', { p_chat: chat, p_code: 'AB2CD', p_guests: [a.id], p_nonce: randomUUID() }), /social:gone/);
  await eve.do('social_answer', { p_person: a.id, p_yes: true });
  assert.deepEqual((await eve.sync()).friends, []);
  await eve.do('social_group_remove', { p_chat: chat, p_person: eve.id });
  await refuses(eve.do('social_group_remove', { p_chat: chat, p_person: a.id }), /social:gone/);
  await refuses(eve.do('social_group', { p_name: 'X', p_people: [a.id] }), /social:stranger/);

  for (const t of ['people', 'links', 'chats', 'members', 'messages', 'watches']) {
    await refuses(eve.sql(`select * from public.social_${t}`), /permission denied/);
  }
  // The functions for inside are not for the app, and an app without a session
  // only has the two for the time it is closed.
  await refuses(eve.do('social_direct', { p: eve.id, q: a.id }), /permission denied/);
  await refuses(eve.do('social_nudge', { p_people: [a.id] }), /permission denied/);
  await refuses(stranger('social_sync', { p_after: 0 }), /permission denied/);
  const open = (await db.query(`select proname from pg_proc where proname like 'social\\_%'
    and has_function_privilege('anon', oid, 'execute') order by 1`)).rows;
  assert.deepEqual(open.map((r) => r.proname), ['social_news', 'social_unwatch']);

  // Somebody who never started has nothing and can do nothing.
  const nobody = await person();
  assert.equal(await nobody.sync(), null);
  await refuses(nobody.do('social_ask', { p_code: 'ABCDEFGH' }), /social:nobody/);

  // Only one's own channel can be heard, and nobody can speak on it.
  await db.exec(`grant select, insert on realtime.messages to authenticated;
    insert into realtime.messages values ('x', 'broadcast');
    select set_config('app.topic', 'social:${a.id}', false)`);
  assert.equal((await a.sql('select * from realtime.messages')).length, 1);
  assert.equal((await eve.sql('select * from realtime.messages')).length, 0);
  await refuses(a.sql(`insert into realtime.messages values ('x', 'broadcast')`), /row-level security/);
});

test('ending a friendship ends its chat', async () => {
  const { person, befriend } = await world();
  const [a, b] = [await person('A'), await person('B')];
  const chat = await befriend(a, b);
  await a.send(chat, 'hello');
  await b.do('social_unfriend', { p_person: a.id });
  for (const p of [a, b]) {
    const all = await p.sync();
    assert.deepEqual([all.friends, all.chats, all.messages], [[], [], []]);
  }
  await refuses(a.send(chat, 'hello?'), /social:gone/);
});

test('groups: members, owner, limits', async () => {
  const { person, befriend } = await world();
  const [a, b, c, d] = [await person('A'), await person('B'), await person('C'), await person('D')];
  await befriend(a, b);
  await befriend(a, c);
  await befriend(b, d);
  const group = await a.do('social_group', { p_name: ' Friday ', p_people: [b.id, b.id] });
  await a.send(group, 'first');
  assert.equal((await b.sync()).chats.find((x) => x.id === group).name, 'Friday');
  await refuses(b.do('social_group_add', { p_chat: group, p_people: [d.id] }), /social:gone/);
  await refuses(b.do('social_group_rename', { p_chat: group, p_name: 'Mine' }), /social:gone/);
  await refuses(a.do('social_group_add', { p_chat: group, p_people: [d.id] }), /social:stranger/);

  await a.do('social_group_add', { p_chat: group, p_people: [c.id] });
  const seen = (await c.sync()).messages.filter((m) => m.chat === group);
  assert.deepEqual(seen.map((m) => m.kind), ['added'], 'not what was said before');
  assert.equal(seen[0].guests[0].name, 'C');
  assert.deepEqual(await c.do('social_history', { p_chat: group, p_before: seen[0].id }), []);

  await a.do('social_group_remove', { p_chat: group, p_person: c.id });
  await refuses(c.send(group, 'hey'), /social:gone/);
  await a.do('social_group_remove', { p_chat: group, p_person: a.id });
  const left = (await b.sync()).chats.find((x) => x.id === group);
  assert.equal(left.mine, true, 'somebody else owns it now');
  assert.equal((await b.sync()).messages.find((m) => m.body === 'first').name, 'A');
  await b.do('social_group_remove', { p_chat: group, p_person: b.id });
  assert.equal((await b.sync()).chats.some((x) => x.id === group), false);

  const many = [];
  for (let i = 0; i < 20; i++) {
    const p = await person(`P${i}`);
    await befriend(a, p);
    many.push(p.id);
  }
  await refuses(a.do('social_group', { p_name: 'Big', p_people: many }), /social:full/);
  await a.do('social_group', { p_name: 'Big', p_people: many.slice(1) });
});

test('only the guests get the code of the room', async () => {
  const { person, befriend, stranger, db } = await world();
  const [a, b, c] = [await person('A'), await person('B'), await person('C')];
  await befriend(a, b);
  await befriend(a, c);
  const group = await a.do('social_group', { p_name: 'G', p_people: [b.id, c.id] });
  const invite = (code, guests) =>
    a.do('social_invite', { p_chat: group, p_code: code, p_guests: guests, p_nonce: randomUUID() });
  const eve = await person('Eve');
  for (const [code, guests] of [['ab2cd', [b.id]], ['AB2CD', []], ['AB2CD', [a.id]], ['AB2CD', [eve.id]]]) {
    await refuses(invite(code, guests), /social:gone/);
  }
  const keys = { b: 'b'.repeat(40), c: 'c'.repeat(40) };
  await b.do('social_watch', { p_key: keys.b });
  await c.do('social_watch', { p_key: keys.c });
  const news = (key, after = 0) => stranger('social_news', { p_key: key, p_after: after });
  const start = Math.max(...(await news(keys.b)).map((n) => n.seq));
  await invite('AB2CD', [b.id]);
  const game = (all) => all.messages.find((m) => m.kind === 'game');
  assert.equal(game(await a.sync()).body, 'AB2CD');
  assert.equal(game(await b.sync()).body, 'AB2CD');
  assert.equal(game(await c.sync()).body, '');
  assert.deepEqual((await news(keys.b, start)).map((n) => [n.kind, n.body, n.name, n.group]), [['game', 'AB2CD', 'A', 'G']]);
  assert.deepEqual(await news(keys.c, start), []);
  await db.exec(`update public.social_messages set at = now() - interval '1 hour'`);
  assert.deepEqual(await news(keys.b, start), [], 'too old to come');
  assert.ok(game(await b.sync()).age >= 3600);
});

test('news while the app is closed', async () => {
  const { person, befriend, stranger } = await world();
  const [a, b] = [await person('A'), await person('B')];
  const key = 'k'.repeat(40);
  await b.do('social_watch', { p_key: key });
  const news = async (after = 0) => await stranger('social_news', { p_key: key, p_after: after });
  await a.do('social_ask', { p_code: (await b.sync()).me.code });
  assert.deepEqual((await news()).map((n) => [n.kind, n.name]), [['asks', 'A']]);
  await b.do('social_answer', { p_person: a.id, p_yes: true });
  assert.deepEqual(await news(), [], 'who accepted knows it');
  const aKey = 'a'.repeat(40);
  await a.do('social_watch', { p_key: aKey });
  assert.equal((await stranger('social_news', { p_key: aKey, p_after: 0 }))[0].kind, 'accepted');
  const chat = (await a.sync()).chats[0].id;
  await a.send(chat, 'one');
  await a.send(chat, 'two');
  const two = await news();
  assert.deepEqual(two.map((n) => n.body), ['one', 'two']);
  assert.deepEqual(await news(two[1].seq), []);
  await b.do('social_read', { p_chat: chat, p_id: two[0].seq });
  assert.deepEqual((await news()).map((n) => n.body), ['two']);
  assert.equal(await stranger('social_news', { p_key: 'wrong'.repeat(9), p_after: 0 }), null);
  await stranger('social_unwatch', { p_key: key });
  assert.equal(await news(), null);
});

test('writing too fast is stopped', async () => {
  const { person, befriend } = await world();
  const [a, b] = [await person('A'), await person('B')];
  const chat = await befriend(a, b);
  for (let i = 0; i < 30; i++) await a.send(chat, `${i}`);
  await refuses(a.send(chat, 'more'), /social:slow/);
  const all = await b.sync();
  assert.equal(all.messages.length, 30);
  const older = await b.do('social_history', { p_chat: chat, p_before: all.messages[5].id });
  assert.deepEqual(older.map((m) => m.body), ['0', '1', '2', '3', '4']);
});

test('a Google account takes over the friends of the phone', async () => {
  const { person, befriend, db } = await world();
  const [old, b, c, d] = [await person('Old'), await person('B'), await person('C'), await person('D')];
  const chatB = await befriend(old, b);
  const chatC = await befriend(old, c);
  await old.send(chatB, 'from the phone');
  await c.send(chatC, 'to the phone');
  await d.do('social_ask', { p_code: (await old.sync()).me.code });
  const group = await old.do('social_group', { p_name: 'G', p_people: [b.id, c.id] });
  const code = (await old.sync()).me.code;
  const secret = await old.do('social_claim');

  // An account without friends becomes the same person.
  const google = await person();
  assert.equal(await google.do('social_take', { p_secret: 'wrong' }), false);
  assert.equal(await google.do('social_take', { p_secret: secret }), true);
  assert.equal(await google.do('social_take', { p_secret: secret }), false, 'only once');
  let all = await google.sync();
  assert.equal(all.me.code, code);
  assert.equal(all.me.name, 'Old');
  assert.deepEqual(all.friends.map((f) => [f.name, f.state]).sort(), [['B', 'friend'], ['C', 'friend'], ['D', 'asks']]);
  assert.equal(all.chats.find((x) => x.id === group).mine, true);
  assert.equal(all.messages.find((m) => m.body === 'from the phone').sender, google.id);
  assert.equal(await old.sync(), null);
  await b.send(chatB, 'still here');

  // A second phone with friends of its own joins the same account.
  const second = await person('Second');
  const twin = await befriend(second, b);
  await befriend(second, google);
  await second.send(twin, 'from the second phone');
  await second.do('social_ask', { p_code: (await d.sync()).me.code });
  const again = await second.do('social_claim');
  assert.equal(await google.do('social_take', { p_secret: again }), true);
  all = await google.sync();
  assert.equal(all.me.name, 'Old');
  assert.deepEqual(all.friends.map((f) => [f.name, f.state]).sort(), [['B', 'friend'], ['C', 'friend'], ['D', 'friend']]);
  assert.equal(all.chats.filter((x) => !x.group).length, 3);
  assert.deepEqual(all.messages.filter((m) => m.chat === chatB).map((m) => m.body),
    ['from the phone', 'still here', 'from the second phone']);
  assert.equal((await b.sync()).chats.filter((x) => !x.group).length, 1);
  const odd = await db.query('select * from public.social_links where a = b');
  assert.equal(odd.rows.length, 0);
});

test('quitting leaves nothing behind', async () => {
  const { person, befriend, db } = await world();
  const [a, b, c] = [await person('A'), await person('B'), await person('C')];
  const chat = await befriend(a, b);
  await befriend(a, c);
  await a.send(chat, 'hello');
  const group = await a.do('social_group', { p_name: 'G', p_people: [b.id, c.id] });
  await a.send(group, 'hello all');
  await b.send(group, 'hi');
  await a.do('social_quit');
  assert.equal(await a.sync(), null);
  const left = await b.sync();
  assert.deepEqual([left.friends, left.chats.map((x) => x.name)], [[], ['G']]);
  assert.deepEqual(left.messages.map((m) => m.body), ['hi']);
  const rows = await db.query('select count(*)::int n from public.social_messages where sender is null');
  assert.equal(rows.rows[0].n, 0);
});

test.after(async () => (await ready).close());
