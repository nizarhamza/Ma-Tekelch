# Ma Tekelch

A Tunisian card game for 4 players: pick up as few points as possible over 20 rounds.
Play against 3 bots without internet, or online with a room code. Bots take the
seats nobody joined, and cover for a player who loses the connection.

Each bot is easy, medium or hell. Choose it on the page that opens with Play, or
as the host in the lobby. No level sees hidden cards: hell works out who holds what from the
cards played, and prefers to give points to people. A bot that covers for a
player is always medium.

## Set up online play

The app uses Supabase Realtime to pass messages between phones. Playing needs no
tables and stores nothing on the server. Only friends and the optional Google
account do, see below.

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

## Set up friends

Players can add friends, chat with one of them or in groups of up to 20, and
invite up to three to a game. The Friends page says that it is not set up on the
server until these two steps are done.

1. In Supabase, open SQL Editor, paste `supabase/friends.sql` and run it. Running
   it again does no harm, and is needed when a new version changes the file.
2. In Authentication > Sign In / Providers, switch on "Allow anonymous sign-ins".
   That is how a phone gets a place on the server without an email address or a
   password. Google is not needed for friends, but a player who changes phones
   only keeps them after signing in with it.

## Set up Google sign-in (optional)

Players who sign in keep their name, statistics and friends when they change
phones. The button says that it is not set up yet until these steps are done.

1. In Supabase, open SQL Editor, paste `supabase/setup.sql` and run it. It
   creates one table in which everybody can only reach their own row.
2. In the [Google Cloud console](https://console.cloud.google.com/auth/clients),
   create an OAuth client of type "Web application". As authorised redirect URI,
   enter `https://<your project>.supabase.co/auth/v1/callback`.
3. In Supabase, open Authentication > Sign In / Providers > Google, switch it on,
   and paste the client ID and client secret. The secret stays there: never put
   it in the app or in this repository.
4. In Authentication > URL Configuration, add `matekelch://login` to the redirect
   URLs.
5. In the Google Cloud console, publish the app under Audience. Before that, only
   the test users listed there can sign in.

## Invitation page

An invitation link opens `docs/index.html`, which shows the code of a room or of a
friend and opens the app, or offers to download it. To publish it: Settings > Pages of the GitHub
repository, "Deploy from a branch", `main`, `/docs`.

## Voice

The sound goes straight from phone to phone. That works on the same Wi-Fi. Between
two different networks, and above all on mobile data, it is often blocked. Only a
relay (a TURN server) helps then, so set one up if your friends are not in the
same place:

1. Create a free account with a TURN provider, for example
   https://www.expressturn.com. Its dashboard shows a server address, a username
   and a password.
2. Add them to `supabase.json`. Several addresses are separated by commas:

       "TURN_URL": "turn:SERVER:3478,turn:SERVER:3478?transport=tcp",
       "TURN_USER": "...",
       "TURN_PASSWORD": "..."

3. Build again.

The relay is only used when the direct way fails, and it cannot listen: the sound
is encrypted. Anyone can read these three values in the app, so choose a provider
that stops at a limit instead of sending a bill.

## Build the app

You need [Flutter](https://docs.flutter.dev/get-started/install) and the Android
SDK. Without your own `supabase.json`, use `supabase.example.json` in this
command: the app then only offers the game against bots.

    flutter build apk --release --dart-define-from-file=supabase.json

The file is `build/app/outputs/flutter-apk/app-release.apk`. It is signed with a
test key: fine for sharing with friends, but Google Play needs your own key.

**Keep a copy of that key.** It is the file `.android/debug.keystore` in your user
folder. Without it no installed app can be updated any more: everybody would have
to remove the app, with its statistics, and install it again.

## Publish a new version

The app looks at the latest GitHub release when it opens. On Wi-Fi it downloads a
new version by itself, on mobile data it asks first. One tap installs it. For that
to work:

- raise both numbers of `version` in `pubspec.yaml`, for example `0.6.0+6`
- sign with the same key as before, or Android refuses the update
- name the tag like the version (`v0.6.0`) and attach two files whose names end in
  `-phone.apk` and `-universal.apk`:

      flutter build apk --release --dart-define-from-file=supabase.json
      flutter build apk --release --target-platform android-arm64 --split-per-abi --dart-define-from-file=supabase.json

### Test it before the players get it

Google Play Protect may ask to scan every new file that does not come from the Play
Store. Publish a version as a test release first, so that Google has a chance to
see the file before the players do. The app and the download page only look at the
latest full release, so nobody is offered a test release.

1. Publish it as a pre-release, with both files:

       gh release create v0.12.0 <the two files> --prerelease --title "Ma Tekelch 0.12.0" --notes "..."

2. On your own phone, download the `-phone.apk` from that release and install it. When
   Play Protect offers a scan, accept it. Then play a round.
3. Offer the same files to everybody. Do not build them again: a new build is a new
   file, which Google has not seen.

       gh release edit v0.12.0 --prerelease=false --latest

This can make the question rarer, but Google does not promise it. It only covers the
file you installed: the `-universal.apk` is another one. Fewer releases help as well.
The [download page](docs/index.html) explains the scan to the players.

## Sounds

`tool/make_sounds.py` cuts everything in `assets/sounds` out of three recordings.
They are all in the public domain (CC0), so nobody has to be named, but thanks to:
[Kenney](https://kenney.nl/assets/casino-audio) for the cards,
[barisbozkurt](https://freesound.org/people/barisbozkurt/sounds/211133/) for the
kanun and [moxobna](https://freesound.org/people/moxobna/sounds/32260/) for the
applause.

They have a switch in the settings and at the table, and are silent while the phone is on silent or
vibrate. The app is ready for music as well, but has no track yet.

## Tests

    flutter test

This one plays a short game through your real Supabase project:

    flutter test test_live --dart-define-from-file=supabase.json

This one runs `supabase/friends.sql` in a small database on your computer, and
checks who can see and change what. It needs [Node](https://nodejs.org):

    cd supabase/test
    npm install
    npm test

## How online play works

- The phone that creates the room runs the game. The others send their moves to
  it. If that phone closes the app, the game waits until it resumes. After 45
  seconds, or at once when the host leaves on purpose, any friend can tap
  "Continue the game": their phone runs it from then on. The scores stay, and a
  round that was not over is dealt again, since no phone knows every hand. A host
  that comes back later joins as a guest, in its own seat. If every phone closes
  the app and the host does not come back, the game is lost.
- A friend with a new phone, or who installed the app again, is a stranger to the
  room. The host then sees "... wants to come in" and gives them their old seat,
  with its points, or refuses.
- A host without internet can try again, or go on with bots in place of the
  friends. The friends cannot come back to that game.
- Nothing is measured with the clock of the phone, so changing it does no harm
  (`lib/steady.dart`).
- When friends play together nobody waits forever. After 45 seconds a bot plays
  that turn, and after 10 seconds for somebody who missed the one before. The
  next round starts by itself after 30 seconds. There is no limit when playing
  alone.
- Before the start, the host drags the players into the order of play. After the
  last round, "Play again" brings everybody back to the same room.
- Moves are checked by that phone, so nobody can play an illegal card. It also
  plays for a player who has only one card to choose from.
- On a slow connection a guest's move shows at once and is sent again until the
  host confirms it. If the host loses its own connection, guests keep their seats
  for a minute before bots play for them.
- Every phone has its own keys for each room (`lib/session/secure.dart`). They
  come from a secret that is not part of the Android backup, so a new phone never
  sits in the seat of the old one.
  Messages are signed, so nobody can speak for somebody else, and a hand is
  encrypted for the player who holds it. The host can remove a player, in the
  lobby or by tapping them at the table.
- Not protected: who knows the code of a room can enter it while a seat is free,
  and read the table and the messages. The phone that runs the game knows every
  hand. Good enough between friends, not for games with money or public rankings.
- Signing began with protocol version 2. Phones with an older version are told to
  update.

## How friends work

- A player gives their friend code, link or QR code to somebody, who sends a
  request. They are friends once it is accepted.
- The messages are stored in your Supabase project, until the friendship ends, the
  group is empty or the sender deletes their friend profile. Only the members of a
  chat can read them through the app. They are not encrypted from end to end:
  whoever has access to the Supabase project can read them.
- Nobody can touch the tables directly. The app calls the functions in
  `supabase/friends.sql`, and each of them checks who is asking.
- Notifications come without Firebase or any other service. While the app is open
  they are instant. For ten minutes after leaving it, the phone looks about once a
  minute, and after that about every 15 minutes. Android decides the exact moment,
  and some phones wait much longer to save the battery. An invitation to a game
  that is older than 30 minutes is not shown any more.
- For that look the phone uses a secret of its own, which can only read what is
  new. The switch in the settings removes it from the server.
- A new phone starts without friends, unless the player signed in with Google
  before on the old one.

## Where things are

- `lib/game`: rules, scoring and bots
- `lib/sound.dart`: what is heard, and when it must be silent
- `lib/session`: offline and online games, bots filling in, reconnection
- `lib/session/secure.dart`: signatures, and what only one player may read
- `lib/session/voice.dart`: who talks and who listens. `voice_webrtc.dart` carries
  the sound.
- `lib/stats.dart`: finished games and the figures computed from them. They stay
  on the phone, unless the player signs in (`lib/account.dart`).
- `lib/social.dart`: friends, chats and unread messages. `social_supabase.dart`
  talks to the server, `supabase/friends.sql` is its other half.
- `lib/notices.dart`: notifications, with `Notices.kt` and `NewsJob.kt`, which
  looks for news while the app is closed
- `lib/updater.dart`: finds, checks and installs new versions, with
  `MainActivity.kt`
- `lib/invite.dart`, `docs`: invitation links and the page they open
- `lib/ui`: screens, card drawings, texts in 3 languages (`strings.dart`).
  Colours, sizes and fonts are in `theme.dart`, the home picture in
  `hero_art.dart`
- `assets/fonts`: Source Serif 4 and Figtree, with their open licences
