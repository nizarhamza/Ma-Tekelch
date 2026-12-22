# Ma Tekelch

A Tunisian card game for 4 players: eat as little as possible over 20 rounds.
Play against 3 bots without internet, or online with a room code. Bots take the
seats nobody joined, and cover for a player who loses the connection.

## Set up online play

The app uses Supabase Realtime to pass messages between phones. It needs no
tables and stores nothing on the server.

1. Create an account and a project on https://supabase.com.
2. Copy `supabase.example.json` to a new file named `supabase.json`. Git ignores
   that file, so your key is not published.
3. Click Connect at the top of the project. Copy the project URL and the
   **publishable** key (it starts with `sb_publishable_`) into `supabase.json`.
   The key is also under Settings > API Keys. Never use the "secret" key:
   anyone can read what is in an app.
4. In Realtime > Settings, check that "Allow public access" is on. It is on by
   default.
5. Build again with the command below.

## Build the app

You need [Flutter](https://docs.flutter.dev/get-started/install) and the Android
SDK. Without your own `supabase.json`, use `supabase.example.json` in this
command: the app then only offers the game against bots.

    flutter build apk --release --dart-define-from-file=supabase.json

The file is `build/app/outputs/flutter-apk/app-release.apk`. It is signed with a
test key: fine for sharing with friends, but Google Play needs your own key.

## Tests

    flutter test

This one plays a short game through your real Supabase project:

    flutter test test_live --dart-define-from-file=supabase.json

## How online play works

- The phone that creates the room runs the game. The others send their moves to
  it. If that phone closes the app, the game waits until it resumes.
- Moves are checked by that phone, so nobody can play an illegal card.
- On a slow connection a guest's move shows at once and is sent again until the
  host confirms it. If the host loses its own connection, guests keep their seats
  for a minute before bots play for them.
- The app only shows a player their own hand. Hands do travel over the shared
  room channel, though, so somebody who modifies the app could read them. Good
  enough between friends, not for games with money or public rankings.

## Where things are

- `lib/game`: rules, scoring and bots
- `lib/session`: offline and online games, bots filling in, reconnection
- `lib/stats.dart`: finished games and the figures computed from them. They stay
  on the phone.
- `lib/ui`: screens, card drawings, texts in 3 languages (`strings.dart`).
  Colours, sizes and fonts are in `theme.dart`, the home picture in
  `hero_art.dart`
- `assets/fonts`: Source Serif 4 and Figtree, with their open licences
