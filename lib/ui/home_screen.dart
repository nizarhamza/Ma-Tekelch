import 'dart:async';
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../account.dart';
import '../game/cards.dart';
import '../game/engine.dart';
import '../invite.dart';
import '../notices.dart';
import '../session/secure.dart';
import '../session/session.dart';
import '../session/transport.dart';
import '../session/voice.dart';
import '../session/voice_webrtc.dart';
import '../settings.dart';
import '../social.dart';
import '../stats.dart';
import '../updater.dart';
import 'account_view.dart';
import 'bot_levels.dart';
import 'card_widgets.dart';
import 'friend_chat.dart';
import 'friends_view.dart';
import 'game_screen.dart';
import 'hero_art.dart';
import 'mode_icon.dart';
import 'panels.dart';
import 'rules_view.dart';
import 'scan_screen.dart';
import 'score_chart.dart';
import 'settings_view.dart';
import 'stats_view.dart';
import 'strings.dart';
import 'theme.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen(
    this.settings, {
    super.key,
    this.account,
    this.social,
    this.updater,
    this.links,
  });
  final Settings settings;
  final Account? account;
  final Social? social;
  final Updater? updater;
  final Stream<Uri>? links;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  Settings get settings => widget.settings;
  int _tab = 0;
  GameSession? _playing;
  StreamSubscription<Uri>? _links;
  StreamSubscription<News>? _news;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _links = widget.links?.listen(_openLink, onError: (_) {});
    _news = widget.social?.news.listen(_tell);
    widget.updater?.check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _links?.cancel();
    _news?.cancel();
    widget.social?.removeListener(_friendsReady);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || _playing != null) return;
    widget.updater?.check();
  }

  void _openLink(Uri link) {
    if (!mounted) return;
    if (widget.social case final social?) {
      final chat = chatFromLink(link), friend = friendFromLink(link);
      if (chat != null || friend != null) {
        unawaited(_openFriends(social, chat: chat, friend: friend));
        return;
      }
    }
    final code = codeFromLink(link);
    if (code == null || !OnlineConfig.isReady) return;
    final playing = _playing;
    if (playing == null) {
      // Close a dialog that may be open.
      Navigator.of(context).popUntil((route) => route.isFirst);
      _join(code);
    } else if (playing.code != code) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(Strings(settings.language).leaveFirst)),
      );
    }
  }

  /// The friends tab, with a chat or the code of a new friend. Not over a
  /// game, where the badge has to do.
  Future<void> _openFriends(
    Social social, {
    String? chat,
    String? friend,
  }) async {
    if (_playing != null || (chat != null && social.isOpen(chat))) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() => _tab = _friendsTab);
    if (chat == '') return;
    if (social.state != SocialState.on) {
      // Goes on once the friends are here, or this player has a name.
      _wanted = (chat, friend);
      social
        ..removeListener(_friendsReady)
        ..addListener(_friendsReady);
      return;
    }
    if (chat != null && social.chat(chat) == null) await social.sync();
    if (!mounted || _playing != null) return;
    if (friend != null) {
      await _addFriend(social, friend);
    } else if (social.chat(chat!) != null) {
      await openChat(context, social, chat, _playWith);
    }
  }

  (String?, String?)? _wanted;

  void _friendsReady() {
    final social = widget.social!;
    if (social.state != SocialState.on) return;
    social.removeListener(_friendsReady);
    if (_wanted case (final chat, final friend) when mounted) {
      _wanted = null;
      unawaited(_openFriends(social, chat: chat, friend: friend));
    }
  }

  Future<void> _addFriend(Social social, String code) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AddFriendScreen(social, initial: code),
        ),
      );

  /// Shows what a friend did, unless a game is open or it is on the screen.
  void _tell(News news) {
    final social = widget.social!;
    if (!mounted || _playing != null || social.isOpen(news.chat)) return;
    // The list of friends shows a request or an answer by itself.
    if (news.chat.isEmpty &&
        _tab == _friendsTab &&
        (ModalRoute.of(context)?.isCurrent ?? true)) {
      return;
    }
    final s = Strings(settings.language);
    HapticFeedback.lightImpact();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: Duration(seconds: news.kind == NewsKind.game ? 12 : 5),
          persist: false,
          content: Text(
            switch (news.kind) {
              NewsKind.text => [
                news.name,
                if (news.group.isNotEmpty) ' (${news.group})',
                ': ${news.body}',
              ].join(),
              NewsKind.game => s.newsGame(news.name),
              NewsKind.added => s.newsAdded(news.name),
              NewsKind.asks => s.newsAsks(news.name),
              NewsKind.accepted => s.newsAccepted(news.name),
            },
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          action: news.kind == NewsKind.game
              ? SnackBarAction(
                  label: s.join,
                  onPressed: () => _playWith(code: news.body),
                )
              : SnackBarAction(
                  label: s.open,
                  onPressed: () => _openFriends(social, chat: news.chat),
                ),
        ),
      );
  }

  /// Starts a game from a chat, or joins the one of a friend.
  Future<void> _playWith({
    String? code,
    String? chat,
    List<String> guests = const [],
  }) async {
    if (code != null) return _join(code);
    await _createRoom(
      Strings(settings.language),
      // The friends can only come if they hear of it.
      before: (code) => tryWithFriends(
        context,
        () => widget.social!.invite(chat!, code, guests),
      ),
    );
  }

  static const _friendsTab = 1, _settingsTab = 4;

  String _playerName(Strings s, {bool online = false}) {
    final typed = settings.name.trim();
    if (typed.isNotEmpty) return cleanName(typed);
    // Friends would read "You" as themselves.
    return online ? s.guestName(10 + Random().nextInt(90)) : s.you;
  }

  Future<void> _open(GameSession session) async {
    // Finished games go to the statistics, whoever hosts them. A room can
    // play several.
    var recorded = false;
    void record() {
      final view = session.view;
      final over = view != null && view.phase == Phase.gameDone;
      if (!over || recorded) {
        recorded = over;
        return;
      }
      recorded = true;
      settings.addGame(
        GameRecord.of(view, online: session.code != null, date: clock.now()),
      );
    }

    session.addListener(record);
    final voice = session.transport == null
        ? null
        : VoiceRoom(session, WebRtcEngine());
    _playing = session;
    widget.social?.cover(covered: true);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GameScreen(session, voice: voice),
      ),
    );
    _playing = null;
    widget.social?.cover(covered: false);
    voice?.dispose();
    session.dispose();
    if (!mounted) return;
    setState(() {}); // The saved game may have changed.
    unawaited(widget.updater?.check());
  }

  /// A new game overwrites the unfinished one, so ask first.
  Future<bool> _mayReplaceSaved(Strings s) async {
    if (settings.savedGame == null) return true;
    final answer = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.replaceTitle),
        content: Text(s.replaceBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(s.newGame),
          ),
        ],
      ),
    );
    return answer ?? false;
  }

  Future<void> _playBots(Strings s) async {
    if (!await _mayReplaceSaved(s)) return;
    await _open(
      HostSession.offline(
        name: _playerName(s),
        levels: settings.botLevels,
        onSave: settings.saveGame,
      ),
    );
  }

  bool _entering = false;

  /// Opens the online room [code] once this phone has its keys for it.
  Future<void> _enter(
    String code,
    FutureOr<void> Function(RoomTransport transport, String id) open,
  ) async {
    if (_entering || _playing != null) return;
    _entering = true;
    try {
      final key = await RoomKey.of(settings.deviceKey, code);
      if (!mounted) return;
      await open(SecureTransport(SupabaseTransport(), key), key.id);
    } finally {
      _entering = false;
    }
  }

  Future<void> _resume() async {
    final saved = settings.savedGame!;
    final code = saved['code'] as String?;
    if (code == null) {
      return _open(HostSession.resume(saved, onSave: settings.saveGame));
    }
    await _enter(code, (transport, id) {
      final session = HostSession.resume(
        saved,
        id: id,
        transport: transport,
        onSave: settings.saveGame,
      )..connect();
      return _open(Room(session));
    });
  }

  /// [before] can still stop it, once the code is known.
  Future<void> _createRoom(
    Strings s, {
    Future<bool> Function(String code)? before,
  }) async {
    if (_playing != null || _entering) return;
    if (!await _mayReplaceSaved(s)) return;
    final code = randomCode();
    if (before != null && (!mounted || !await before(code))) return;
    await _enter(code, (transport, id) {
      final session = HostSession.online(
        name: _playerName(s, online: true),
        levels: settings.botLevels,
        code: code,
        id: id,
        transport: transport,
        onSave: settings.saveGame,
      )..connect();
      return _open(Room(session));
    });
  }

  Future<void> _joinRoom(Strings s) async {
    final code = await showDialog<String>(
      context: context,
      builder: (_) => CodeDialog(settings.lastCode),
    );
    if (code != null && mounted) await _join(code);
  }

  Future<void> _join(String code) async {
    final s = Strings(settings.language);
    settings.setLastCode(code);
    await _enter(code, (transport, id) {
      final session = GuestSession(
        code: code,
        name: _playerName(s, online: true),
        id: id,
        transport: transport,
        // When this phone has to go on with the game, it also stores it, but
        // not in the place of an unfinished one of its own.
        onSave: settings.savedGame == null ? settings.saveGame : null,
      )..connect();
      return _open(Room(session));
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return PopScope(
      // Back returns to the first tab before it closes the app.
      canPop: _tab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _tab = 0);
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: ListenableBuilder(
            listenable: settings,
            builder: (context, _) => IndexedStack(
              index: _tab,
              children: [
                // The picture stands still while another tab is shown.
                TickerMode(
                  enabled: _tab == 0,
                  child: _HomeTab(
                    settings,
                    updater: widget.updater,
                    onPlay: () => _playBots(s),
                    onResume: _resume,
                    onCreate: () => _createRoom(s),
                    onJoin: () => _joinRoom(s),
                    onProfile: () => setState(() => _tab = _settingsTab),
                  ),
                ),
                FriendsView(
                  settings,
                  social: widget.social,
                  onPlay: _playWith,
                  onAccount: () => setState(() => _tab = _settingsTab),
                ),
                StatsView(settings),
                const RulesView(),
                SettingsView(
                  settings,
                  account: widget.account,
                  social: widget.social,
                  updater: widget.updater,
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: ListenableBuilder(
          listenable: widget.social ?? const AlwaysStoppedAnimation(0),
          builder: (context, _) => _BottomBar(
            selected: _tab,
            waiting: widget.social?.waiting ?? 0,
            onSelect: (tab) {
              FocusScope.of(context).unfocus();
              setState(() => _tab = tab);
            },
          ),
        ),
      ),
    );
  }
}

class _HomeTab extends StatelessWidget {
  const _HomeTab(
    this.settings, {
    required this.updater,
    required this.onPlay,
    required this.onResume,
    required this.onCreate,
    required this.onJoin,
    required this.onProfile,
  });

  final Settings settings;
  final Updater? updater;
  final VoidCallback onPlay, onResume, onCreate, onJoin, onProfile;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final saved = settings.savedGame;
    final canResume =
        saved != null && (saved['code'] == null || OnlineConfig.isReady);
    final friends = [
      _FriendTile(
        icon: Icons.add_rounded,
        title: s.createRoom,
        hint: s.createHint,
        onTap: OnlineConfig.isReady ? onCreate : null,
      ),
      _FriendTile(
        icon: Icons.login_rounded,
        title: s.joinRoom,
        hint: s.joinHint,
        onTap: OnlineConfig.isReady ? onJoin : null,
      ),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.base,
        AppTokens.sm,
        AppTokens.base,
        AppTokens.lg,
      ),
      children: [
        if (updater case final updater?) UpdateBanner(updater),
        _Hero(
          settings,
          onPlay: onPlay,
          onResume: canResume ? onResume : null,
          onProfile: onProfile,
        ),
        SectionLabel(s.opponents),
        Opponents(settings.botLevels, onChanged: settings.setBotLevel),
        if (canResume) ...[
          SectionLabel(s.inProgress),
          _SavedGame(saved, onTap: onResume),
        ],
        SectionLabel(s.withFriends),
        if (AppTokens.stacked(context)) ...[
          friends[0],
          const SizedBox(height: AppTokens.md),
          friends[1],
        ] else
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: friends[0]),
                const SizedBox(width: AppTokens.md),
                Expanded(child: friends[1]),
              ],
            ),
          ),
        if (!OnlineConfig.isReady) ...[
          const SizedBox(height: AppTokens.sm),
          Text(
            s.onlineMissing,
            style: context.text.bodyMedium!.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
        ],
        SectionLabel(s.yourProgress),
        if (settings.stats.isEmpty)
          const NoStats()
        else
          _Progress(settings.stats),
        SectionLabel(s.theModes),
        const _ModeCarousel(),
      ],
    );
  }
}

/// Name of the game, headline, the cards of the modes and the way to play.
class _Hero extends StatelessWidget {
  const _Hero(
    this.settings, {
    required this.onPlay,
    required this.onResume,
    required this.onProfile,
  });

  final Settings settings;
  final VoidCallback onPlay, onProfile;

  /// Null without an unfinished game.
  final VoidCallback? onResume;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final colors = context.colors;
    final name = settings.name.trim();
    final hour = clock.now().hour;
    final greeting = hour >= 18 || hour < 5 ? s.goodEvening : s.goodDay;
    final (first, second) = s.headline;
    final large = AppTokens.largeText(context);
    return LayoutBuilder(
      builder: (context, box) {
        final art = min(box.maxWidth * 0.59, 300.0);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              top: AppTokens.xl,
              right: -AppTokens.base,
              // Large text needs the room, so the picture steps back.
              child: Opacity(
                opacity: large ? 0.3 : 1,
                child: HeroArt(width: art),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Ma Tekelch',
                        style: context.text.titleLarge!.copyWith(
                          color: colors.primary,
                        ),
                      ),
                    ),
                    _Avatar(name, onTap: onProfile),
                  ],
                ),
                const SizedBox(height: AppTokens.lg),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        name.isEmpty ? greeting : '$greeting, $name',
                        style: context.text.bodyMedium!.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppTokens.sm),
                    const ExcludeSemantics(child: CrownIcon(size: 16)),
                  ],
                ),
                const SizedBox(height: AppTokens.sm),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: large ? box.maxWidth : box.maxWidth * 0.56,
                  ),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: '$first\n'),
                        TextSpan(
                          text: second,
                          style: TextStyle(color: colors.primary),
                        ),
                      ],
                    ),
                    style: context.text.displaySmall,
                  ),
                ),
                const SizedBox(height: AppTokens.md),
                Text(
                  s.heroHint,
                  style: context.text.bodyMedium!.copyWith(
                    color: colors.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: AppTokens.xl),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: FilledButton(
                        onPressed: onResume ?? onPlay,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                onResume == null ? s.playBots : s.resume,
                              ),
                            ),
                            const SizedBox(width: AppTokens.md),
                            const Icon(Icons.arrow_forward_rounded, size: 20),
                          ],
                        ),
                      ),
                    ),
                    if (onResume != null) ...[
                      const SizedBox(width: AppTokens.md),
                      IconButton.outlined(
                        tooltip: s.newGame,
                        onPressed: onPlay,
                        style: IconButton.styleFrom(
                          minimumSize: const Size.square(52),
                          foregroundColor: colors.primary,
                          backgroundColor: colors.surface,
                          side: BorderSide(color: colors.outline),
                        ),
                        icon: const Icon(Icons.replay_rounded),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// First letter of the name. Opens the settings, where the name is changed.
class _Avatar extends StatelessWidget {
  const _Avatar(this.name, {required this.onTap});
  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: Strings.of(context).yourName,
    onPressed: onTap,
    style: IconButton.styleFrom(
      minimumSize: const Size.square(48),
      foregroundColor: context.colors.primary,
      backgroundColor: context.tokens.panelTop,
      side: BorderSide(color: context.colors.outline),
    ),
    icon: name.isEmpty
        ? const Icon(Icons.person_outline_rounded)
        : Text(
            name.characters.first.toUpperCase(),
            textScaler: TextScaler.noScaling,
            style: context.text.titleLarge!.copyWith(
              color: context.colors.primary,
            ),
          ),
  );
}

/// Where the unfinished game stands.
class _SavedGame extends StatelessWidget {
  const _SavedGame(this.saved, {required this.onTap});
  final Map<String, dynamic> saved;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final view = HostSession.savedView(saved);
    final totals = view.liveScores;
    final mine = totals[view.seat];
    final place = 1 + totals.where((t) => t < mine).length;
    return Panel(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  s.resumeRound(view.roundNumber),
                  style: context.text.titleLarge,
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: context.colors.primary),
            ],
          ),
          const SizedBox(height: AppTokens.sm),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: view.history.length / GameEngine.totalRounds,
              minHeight: 6,
              backgroundColor: context.colors.outlineVariant,
            ),
          ),
          const SizedBox(height: AppTokens.md),
          Row(
            children: [
              Expanded(child: Figure(s.yourScore, '$mine')),
              Expanded(child: Figure(s.yourPlace, s.place(place))),
            ],
          ),
        ],
      ),
    );
  }
}

class _FriendTile extends StatelessWidget {
  const _FriendTile({
    required this.icon,
    required this.title,
    required this.hint,
    required this.onTap,
  });
  final IconData icon;
  final String title, hint;

  /// Null while online play is not set up.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    child: Opacity(
      opacity: onTap == null ? 0.5 : 1,
      child: Panel(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: context.colors.primary, size: 26),
            const SizedBox(height: AppTokens.md),
            Text(title, style: context.text.titleMedium),
            const SizedBox(height: 2),
            Text(
              hint,
              style: context.text.bodySmall!.copyWith(
                color: context.colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Average with its curve, share of wins, and the two counts.
class _Progress extends StatelessWidget {
  const _Progress(this.stats);
  final Stats stats;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final average = Panel(
      padding: const EdgeInsets.all(AppTokens.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Figure(s.averageScore, '${stats.average}'),
          const SizedBox(height: AppTokens.sm),
          SizedBox(height: 52, child: ScoreSparkline(stats.latest(12))),
        ],
      ),
    );
    final ring = Panel(
      padding: const EdgeInsets.all(AppTokens.sm),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 140),
          child: WinRing(stats.winRate, label: s.winRate.replaceAll('% ', '')),
        ),
      ),
    );
    Widget count(String label, int value) => Panel(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.md,
        vertical: AppTokens.sm,
      ),
      child: SizedBox(width: double.infinity, child: Figure(label, '$value')),
    );
    if (AppTokens.stacked(context)) {
      const gap = SizedBox(height: AppTokens.md);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          average,
          gap,
          ring,
          gap,
          count(s.games, stats.played),
          gap,
          count(s.best, stats.best),
        ],
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 11, child: average),
          const SizedBox(width: AppTokens.sm),
          Expanded(flex: 10, child: ring),
          const SizedBox(width: AppTokens.sm),
          Expanded(
            flex: 9,
            child: Column(
              children: [
                Expanded(child: count(s.games, stats.played)),
                const SizedBox(height: AppTokens.sm),
                Expanded(child: count(s.best, stats.best)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// What each mode punishes, one at a time.
class _ModeCarousel extends StatefulWidget {
  const _ModeCarousel();

  @override
  State<_ModeCarousel> createState() => _ModeCarouselState();
}

class _ModeCarouselState extends State<_ModeCarousel> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final colors = context.colors;
    return Panel(
      padding: const EdgeInsets.only(bottom: AppTokens.md),
      child: Column(
        children: [
          SizedBox(
            height: 40 + MediaQuery.textScalerOf(context).scale(88),
            child: PageView(
              onPageChanged: (page) => setState(() => _page = page),
              children: [
                for (final m in GameMode.values)
                  Padding(
                    padding: const EdgeInsets.all(AppTokens.base),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.mode(m),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.text.headlineSmall,
                              ),
                              const SizedBox(height: AppTokens.xs),
                              Flexible(
                                child: Text(
                                  s.modeHint(m),
                                  overflow: TextOverflow.fade,
                                  style: context.text.bodyMedium!.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppTokens.base),
                        LiveModeIcon(m, size: 80, active: m.index == _page),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          ExcludeSemantics(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < GameMode.values.length; i++)
                  AnimatedContainer(
                    duration: context.motion(200),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _page ? 22 : 6,
                    height: 5,
                    decoration: BoxDecoration(
                      color: i == _page ? colors.primary : colors.outline,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The floating bar with the five parts of the app.
class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.selected,
    required this.waiting,
    required this.onSelect,
  });
  final int selected;

  /// Unread messages and requests of friends.
  final int waiting;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final colors = context.colors;
    final items = [
      (Icons.home_outlined, s.home),
      (Icons.people_outline_rounded, s.friendsTab),
      (Icons.bar_chart_rounded, s.stats),
      (Icons.auto_stories_outlined, s.rulesTab),
      (Icons.tune_rounded, s.settings),
    ];
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(
        AppTokens.base,
        0,
        AppTokens.base,
        AppTokens.md,
      ),
      // Labels must stay on one line, so they grow only a little.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.2,
        child: Material(
          color: context.tokens.panelTop,
          shape: StadiumBorder(
            side: BorderSide(color: context.tokens.hairline),
          ),
          clipBehavior: Clip.antiAlias,
          child: Row(
            children: [
              for (final (i, (icon, label)) in items.indexed)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: i == selected,
                    child: InkWell(
                      onTap: () => onSelect(i),
                      child: Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Badge(
                              isLabelVisible:
                                  i == _HomeScreenState._friendsTab &&
                                  waiting > 0,
                              label: Text(
                                waiting > 99 ? '99+' : '$waiting',
                                textScaler: TextScaler.noScaling,
                              ),
                              child: Icon(
                                icon,
                                size: 24,
                                color: i == selected
                                    ? colors.primary
                                    : colors.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 2),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                label,
                                maxLines: 1,
                                style: context.text.bodySmall!.copyWith(
                                  color: i == selected
                                      ? colors.primary
                                      : colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(height: 7),
                            AnimatedContainer(
                              duration: context.motion(200),
                              width: i == selected ? 32 : 0,
                              height: 3,
                              decoration: BoxDecoration(
                                gradient: context.gold,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(3),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks for the code of a room, typed or scanned.
class CodeDialog extends StatefulWidget {
  const CodeDialog(this.initial, {super.key});
  final String initial;

  @override
  State<CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<CodeDialog> {
  late final _code = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    FocusScope.of(context).unfocus();
    final code = await Navigator.of(
      context,
    ).push(MaterialPageRoute<String>(builder: (_) => const ScanScreen()));
    if (code != null && mounted) Navigator.pop(context, code);
  }

  void _submit() {
    if (_code.text.length == 5) Navigator.pop(context, _code.text);
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return AlertDialog(
      title: Text(s.joinRoom),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton.icon(
            onPressed: _scan,
            icon: const Icon(Icons.qr_code_scanner_rounded),
            label: Text(s.scanQr, textAlign: TextAlign.center),
          ),
          const SizedBox(height: AppTokens.base),
          TextField(
            controller: _code,
            autocorrect: false,
            enableSuggestions: false,
            textAlign: TextAlign.center,
            textCapitalization: TextCapitalization.characters,
            style: context.text.headlineSmall!.copyWith(letterSpacing: 6),
            decoration: InputDecoration(labelText: s.roomCode),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
              LengthLimitingTextInputFormatter(5),
              TextInputFormatter.withFunction(
                (_, now) => now.copyWith(text: now.text.toUpperCase()),
              ),
            ],
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(s.cancel),
        ),
        FilledButton(
          onPressed: _code.text.length == 5 ? _submit : null,
          child: Text(s.join),
        ),
      ],
    );
  }
}
