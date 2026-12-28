import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../game/cards.dart';
import '../game/engine.dart';
import '../session/session.dart';
import '../session/voice.dart';
import '../settings.dart';
import '../sound.dart';
import 'card_widgets.dart';
import 'game_switches.dart';
import 'mode_circle.dart';
import 'mode_icon.dart';
import 'room_tools.dart';
import 'rules_view.dart';
import 'score_sheet.dart';
import 'strings.dart';
import 'theme.dart';

/// The table during a game: opponents, middle, status line and own hand.
class TableView extends StatefulWidget {
  const TableView(
    this.session, {
    super.key,
    required this.onLeave,
    this.voice,
    this.settings,
  });
  final GameSession session;
  final VoiceRoom? voice;
  final Settings? settings;
  final VoidCallback onLeave;

  /// Between the turn and picking up the rest by itself.
  static const takeDelay = Duration(milliseconds: 1500);

  @override
  State<TableView> createState() => _TableViewState();
}

class _TableViewState extends State<TableView> with TickerProviderStateMixin {
  late final AnimationController _deal, _reveal;

  /// Cards that reached their player. All of them, except during a deal.
  int _arrived = Deal.cards;

  /// The round whose cards were dealt last, counted from 1.
  int? _dealtRound;
  final _table = GlobalKey(), _middle = GlobalKey(), _handKey = GlobalKey();
  final _modeKey = GlobalKey();
  final _fans = [for (var i = 0; i < 4; i++) GlobalKey()];

  /// Whether the mode of round [_dealtRound] was still open when last seen.
  bool _wasChoosing = false;

  /// The circle of modes, another one for each choice.
  var _circle = GlobalKey<ModeCircleState>();

  /// Where the mode of this player was in the circle, on the whole table.
  Rect? _picked;

  bool get _dealing => _arrived < Deal.cards;

  /// The chosen mode is being shown, and the round starts after that.
  bool get _revealing => _reveal.isAnimating;

  String? _hintText;
  bool _hintOnMyTurn = false;
  Timer? _hintTimer;

  GameSession get session => widget.session;
  GameView get view => session.view!;

  /// A hint is outdated as soon as the turn passes to or from this player.
  String? get _hint => view.myTurn == _hintOnMyTurn ? _hintText : null;

  @override
  void initState() {
    super.initState();
    _deal = AnimationController(vsync: this, duration: Deal.total)
      ..addListener(_countDealt);
    _reveal =
        AnimationController(
          vsync: this,
          duration: ModeReveal.total,
          // With reduced motion the mode stands still, but just as long.
          animationBehavior: AnimationBehavior.preserve,
        )..addStatusListener((status) {
          if (status != AnimationStatus.completed) return;
          setState(() {});
          _planTake();
          _hearTurn();
        });
    widget.settings?.addListener(_settingsChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _noticeRound();
    _planTake();
    _hear();
  }

  @override
  void didUpdateWidget(TableView old) {
    super.didUpdateWidget(old);
    if (old.settings != widget.settings) {
      old.settings?.removeListener(_settingsChanged);
      widget.settings?.addListener(_settingsChanged);
    }
    _noticeRound();
    _planTake();
    _hear();
  }

  late final _sounds = SoundScope.of(context);

  /// The table when it was last listened to.
  GameView? _heard;

  /// The game was already waiting for this player.
  bool _awaited = false;

  /// Plays what happened since the last time, at most one sound for it.
  void _hear() {
    final before = _heard, now = view;
    _heard = now;
    if (before != null && now.step > before.step) {
      if (now.phase == Phase.gameDone) {
        _sounds?.play(now.winners.contains(now.seat) ? Sound.win : Sound.lose);
      } else if (now.phase == Phase.roundDone) {
        _sounds?.play(Sound.round);
      } else if (now.trick.isNotEmpty) {
        _sounds?.play(Sound.card);
      }
    } else if (before?.phase == Phase.trickDone && now.phase == Phase.playing) {
      _sounds?.play(Sound.take);
    }
    _hearTurn();
  }

  /// Not for what happens by itself: a single card, a last mode, the rest.
  void _hearTurn() {
    final awaited =
        !_dealing &&
        !_revealing &&
        !_takesByItself &&
        (_mustPlay || view.myChoice && view.modesLeft(view.seat).length > 1);
    if (awaited && !_awaited) _sounds?.play(Sound.turn);
    _awaited = awaited;
  }

  /// Deals once at the beginning of each round, and shows its mode once.
  void _noticeRound() {
    // A finished round keeps its number until the next one is dealt.
    final round = view.roundNumber;
    final untouched =
        view.phase == Phase.playing &&
        view.trick.isEmpty &&
        view.pastTricks.isEmpty;
    if (!untouched) {
      _reveal.stop();
    } else if (_wasChoosing && _dealtRound == round) {
      _picked = view.chooser == view.seat ? _takeMode(view.mode!) : null;
      _deal.stop();
      _arrived = Deal.cards;
      _reveal.forward(from: 0);
      _sounds?.play(Sound.reveal);
    }
    if (view.phase == Phase.choosing && !_wasChoosing) _circle = GlobalKey();
    _wasChoosing = view.phase == Phase.choosing;
    if (view.phase != Phase.choosing) {
      _dealtRound = round;
      // The game does not wait for a phone that is behind.
      if (view.phase != Phase.playing || view.trick.isNotEmpty) {
        _deal.stop();
        _arrived = Deal.cards;
      }
    } else if (_dealtRound != round) {
      _dealtRound = round;
      _sounds?.play(Sound.deal);
      if (MediaQuery.disableAnimationsOf(context)) return;
      _arrived = 0;
      _deal.forward(from: 0);
    }
  }

  void _countDealt() {
    final arrived = Deal.arrived(_deal.value);
    if (arrived == _arrived) return;
    setState(() => _arrived = arrived);
    _planTake();
    _hearTurn();
  }

  @override
  void dispose() {
    _deal.dispose();
    _reveal.dispose();
    _hintTimer?.cancel();
    _takeTimer?.cancel();
    widget.settings?.removeListener(_settingsChanged);
    super.dispose();
  }

  void _showHint(String text) {
    HapticFeedback.heavyImpact();
    _sounds?.play(Sound.refuse);
    _hintTimer?.cancel();
    setState(() {
      _hintText = text;
      _hintOnMyTurn = view.myTurn;
    });
    _hintTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _hintText = null);
    });
  }

  void _tap(PlayingCard card) {
    if (_revealing) return;
    final s = Strings.of(context);
    if (!view.myTurn) {
      if (view.phase == Phase.playing) _showHint(s.notYourTurn);
      return;
    }
    if (!view.playable.contains(card)) {
      _showHint(s.mustFollow(view.trick.first.card.suit));
      return;
    }
    HapticFeedback.selectionClick();
    _hintTimer?.cancel();
    _hintText = null;
    session.playCard(card);
  }

  Timer? _takeTimer;
  int? _takeStep;
  bool _settingsOpen = false;

  /// The game waits for a card of this player, and does not play it for them.
  bool get _mustPlay => view.playable.length > (session.autoPlay ? 1 : 0);

  /// The player wants it, and there is nothing left to decide.
  bool get _takesByItself =>
      (widget.settings?.autoTake ?? false) &&
      view.takesAll &&
      _mustPlay &&
      !_dealing &&
      !_revealing;

  /// Picks up the rest in a moment, so that the last trick is seen before.
  void _planTake() {
    // Whoever tries the switch keeps the time to change it back.
    if (!_takesByItself || _settingsOpen) {
      _takeTimer?.cancel();
      _takeStep = null;
    } else if (_takeStep != view.step) {
      _takeStep = view.step;
      _takeTimer?.cancel();
      _takeTimer = Timer(TableView.takeDelay, () {
        _takeStep = null;
        if (_takesByItself) _takeAll();
      });
    }
  }

  void _settingsChanged() {
    setState(() {});
    _planTake();
  }

  Future<void> _openSettings(Settings settings) async {
    _settingsOpen = true;
    _planTake();
    await showTableSettings(context, settings);
    if (!mounted) return;
    _settingsOpen = false;
    _planTake();
  }

  /// Asks first when this player could still avoid something.
  Future<void> _takeAll() async {
    final asked = view;
    if (!asked.takesAll) {
      final s = Strings.of(context);
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(s.takeAllTitle),
          content: Text(s.takeAllBody(asked.pointsLeft)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(s.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(s.takeAll),
            ),
          ],
        ),
      );
      // A bot may have played for this player in the meantime.
      if (sure != true || !mounted || session.view?.step != asked.step) return;
    }
    HapticFeedback.mediumImpact();
    _hintTimer?.cancel();
    _hintText = null;
    session.takeAll();
  }

  String _status(Strings s) {
    if (session.reconnecting) return s.reconnecting;
    if (session.hostLeft) return s.hostLeft;
    if (session.waitingForHost) return s.waitingHost;
    if (_dealing) return s.dealing;
    if (_hint != null) return _hint!;
    if (_takesByItself) return s.takingAll;
    final me = view.seat;
    String name(int seat) => session.seats[seat].name;
    if (_revealing) {
      return view.chooser == me
          ? s.youChose(view.mode!)
          : s.chose(name(view.chooser), view.mode!);
    }
    return switch (view.phase) {
      Phase.choosing =>
        view.myChoice ? s.doubled : s.isChoosing(name(view.chooser)),
      Phase.playing => view.myTurn ? s.yourTurn : s.turnOf(name(view.turn)),
      Phase.trickDone => switch (trickWinner(view.trick)) {
        final w when w == me => s.youEat,
        final w => s.eats(name(w)),
      },
      Phase.roundDone || Phase.gameDone => '',
    };
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final tokens = context.tokens;
    final me = view.seat;
    final playing =
        view.phase == Phase.playing || view.phase == Phase.trickDone;
    // Rounds can follow faster than the middle fades from one to the next.
    final round = view.roundNumber;
    // The last mode of a player is chosen by itself.
    final alone = view.modesLeft(view.chooser).length == 1;
    final attention =
        _hint != null ||
        _revealing ||
        view.myTurn ||
        (view.myChoice && !_dealing) ||
        session.waitingForHost ||
        session.reconnecting;
    final table = Column(
      children: [
        _Header(
          session,
          onLeave: widget.onLeave,
          onSettings: switch (widget.settings) {
            final settings? => () => _openSettings(settings),
            null => null,
          },
          modeKey: _modeKey,
          revealing: _revealing,
        ),
        Expanded(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: AppTokens.sm),
            padding: const EdgeInsets.all(AppTokens.sm),
            decoration: BoxDecoration(
              gradient: RadialGradient(
                colors: [tokens.table, tokens.tableEdge],
                radius: 0.95,
              ),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: tokens.hairline),
            ),
            child: Column(
              children: [
                // Left, across, right, as they sit around the table.
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final step in [3, 2, 1])
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(
                            top: step == 2 ? 0 : AppTokens.base,
                            left: AppTokens.xs,
                            right: AppTokens.xs,
                          ),
                          child: PlayerBadge(
                            session,
                            (me + step) % 4,
                            voice: widget.voice,
                            fanKey: _fans[(me + step) % 4],
                            dealt: Deal.arrivedAt(
                              (me + step) % 4,
                              _arrived,
                              me,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                Expanded(
                  child: Stack(
                    key: _middle,
                    fit: StackFit.expand,
                    children: [
                      AnimatedOpacity(
                        opacity: playing && !_revealing ? 1 : 0,
                        duration: context.motion(220),
                        child: const _TableLogo(),
                      ),
                      AnimatedSwitcher(
                        duration: context.motion(220),
                        child: switch (view.phase) {
                          _ when _dealing => SizedBox.expand(
                            key: ValueKey(('deal', round)),
                          ),
                          Phase.choosing => ModeCircle(
                            key: _circle,
                            left: view.modesLeft(view.chooser),
                            title: view.myChoice
                                ? (alone ? s.lastMode : s.chooseMode)
                                : s.isChoosing(
                                    session.seats[view.chooser].name,
                                  ),
                            onPick: view.myChoice && !alone ? _pickMode : null,
                          ),
                          Phase.playing || Phase.trickDone => TrickArea(
                            view,
                            key: ValueKey(('trick', round)),
                          ),
                          Phase.roundDone || Phase.gameDone => ResultPanel(
                            session,
                            key: ValueKey(('result', round)),
                            onHome: widget.onLeave,
                          ),
                        },
                      ),
                      // Under the trick: this player's card is not there yet.
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (session.transport != null) ChatToast(session),
                            // Of no use for the last card.
                            if (_mustPlay &&
                                view.hand.length > 1 &&
                                !_dealing &&
                                !_revealing)
                              Padding(
                                padding: const EdgeInsets.all(AppTokens.sm),
                                // Stands out when nothing can be avoided.
                                child: view.takesAll
                                    ? FilledButton(
                                        onPressed: _takeAll,
                                        child: Text(s.takeAll),
                                      )
                                    : OutlinedButton(
                                        onPressed: _takeAll,
                                        child: Text(s.takeAll),
                                      ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        RequestBar(session),
        if (session.canTakeOver)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.base,
              AppTokens.sm,
              AppTokens.base,
              0,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    view.phase == Phase.roundDone ? '' : s.goOnHint,
                    style: context.text.bodyMedium,
                  ),
                ),
                const SizedBox(width: AppTokens.md),
                FilledButton(onPressed: session.takeOver, child: Text(s.goOn)),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppTokens.base,
            AppTokens.sm,
            AppTokens.base,
            AppTokens.xs,
          ),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _status(s),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleMedium!.copyWith(
                      color: attention
                          ? context.colors.primary
                          : context.colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
              Countdown(session, builder: _timeLeft),
              if (session.transport != null) ...[
                if (widget.voice case final voice?) MicButton(voice),
                ChatButton(session, voice: widget.voice),
              ],
              const SizedBox(width: AppTokens.sm),
              _MyScore(view),
            ],
          ),
        ),
        _Hand(
          view,
          key: _handKey,
          dealt: Deal.arrivedAt(me, _arrived, me),
          dealing: _dealing,
          waiting: _revealing,
          onTap: _tap,
        ),
        const SizedBox(height: AppTokens.md),
      ],
    );
    return Stack(
      key: _table,
      fit: StackFit.expand,
      children: [
        table,
        if (_dealing)
          IgnorePointer(
            child: ExcludeSemantics(
              child: AnimatedBuilder(
                animation: _deal,
                builder: (context, _) => _FlyingCards(
                  _deal.value,
                  me: me,
                  deck: _place(_middle)?.center,
                  target: _target,
                ),
              ),
            ),
          ),
        if (_revealing)
          IgnorePointer(
            // The status line says the same to screen readers.
            child: ExcludeSemantics(
              child: AnimatedBuilder(
                animation: _reveal,
                builder: (context, _) => ModeReveal(
                  view.mode!,
                  time: _reveal.value,
                  middle: _place(_middle),
                  from: _place(
                    me == view.chooser ? _handKey : _fans[view.chooser],
                  )?.center,
                  to: _place(_modeKey)?.center,
                  picked: _picked,
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// Below this many seconds, everybody sees how long a player still has.
  static const _hurry = 15;

  /// The moment this player was last told to hurry.
  int? _hurried;

  Widget _timeLeft(BuildContext context, int? seconds) {
    final waiting = view.phase == Phase.choosing || view.phase == Phase.playing;
    if (seconds == null || seconds > _hurry || !waiting || _dealing) {
      return const SizedBox.shrink();
    }
    final mine = view.myTurn || view.myChoice;
    if (mine && _hurried != view.step) {
      _hurried = view.step;
      HapticFeedback.heavyImpact();
      _sounds?.play(Sound.turn);
    }
    final color = mine ? context.colors.error : context.colors.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppTokens.sm),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.timer_outlined, size: 18, color: color),
          const SizedBox(width: AppTokens.xs),
          Text(
            Strings.of(context).seconds(seconds),
            style: context.text.titleMedium!.copyWith(
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  void _pickMode(GameMode mode) {
    HapticFeedback.selectionClick();
    session.chooseMode(mode);
  }

  /// Takes [mode] out of the circle and tells where it was.
  Rect? _takeMode(GameMode mode) {
    final all = _table.currentContext?.findRenderObject() as RenderBox?;
    if (all == null || !all.hasSize) return null;
    return _circle.currentState
        ?.take(mode)
        ?.shift(-all.localToGlobal(Offset.zero));
  }

  /// Where a part of the table is, or null before it was drawn once.
  Rect? _place(GlobalKey key) {
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    final all = _table.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || all == null || !box.hasSize || !all.hasSize) return null;
    return box.localToGlobal(Offset.zero, ancestor: all) & box.size;
  }

  /// Where card number [n] of [seat] comes to rest, and how wide it is there.
  (Offset, double)? _target(int seat, int n) {
    if (seat != view.seat) {
      final fan = _place(_fans[seat]);
      return fan == null ? null : (fan.center, _BackFan._width);
    }
    final hand = _place(_handKey);
    if (hand == null) return null;
    final slots = _HandSlots(hand.width, view.hand.length);
    return (
      hand.topLeft +
          Offset(
            slots.left + n * slots.step + slots.width / 2,
            _HandSlots.lift + slots.width * cardRatio / 2,
          ),
      slots.width,
    );
  }
}

/// The rhythm of a deal: one card after the other, around the table.
abstract final class Deal {
  static const cards = 32;
  static const total = Duration(milliseconds: 1900);

  /// Share of the time one card is in the air.
  static const flight = 0.17;

  static double leaves(int card) => card / (cards - 1) * (1 - flight);

  /// How many cards have arrived at [time], from 0 to 1.
  static int arrived(double time) => time >= 1
      ? cards
      : time < flight
      ? 0
      : ((time - flight) / (1 - flight) * (cards - 1)).floor() + 1;

  /// The player to the right of [me] gets the first card.
  static int seatOf(int card, int me) => (me + 1 + card) % 4;

  /// How many of the first [arrived] cards belong to [seat].
  static int arrivedAt(int seat, int arrived, int me) =>
      (arrived + 3 - (seat - me - 1) % 4) ~/ 4;
}

/// The deck in the middle, and the cards on their way to the players.
class _FlyingCards extends StatelessWidget {
  const _FlyingCards(
    this.time, {
    required this.me,
    required this.deck,
    required this.target,
  });
  final double time;
  final int me;
  final Offset? deck;
  final (Offset, double)? Function(int seat, int n) target;

  static const _width = 46.0;

  Widget _card(Offset at, double width, {double angle = 0}) => Positioned(
    left: at.dx - width / 2,
    top: at.dy - width * cardRatio / 2,
    child: Transform.rotate(
      angle: angle,
      child: CardBack(width: width),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final deck = this.deck;
    if (deck == null) return const SizedBox.shrink();
    final gone = [
      for (var i = 0; i < Deal.cards; i++)
        if (time >= Deal.leaves(i)) i,
    ].length;
    final flying = <Widget>[];
    for (var i = Deal.arrived(time); i < gone; i++) {
      final place = target(Deal.seatOf(i, me), i ~/ 4);
      if (place == null) continue;
      final t = Curves.easeOutCubic.transform(
        ((time - Deal.leaves(i)) / Deal.flight).clamp(0, 1),
      );
      flying.add(
        _card(
          Offset.lerp(deck, place.$1, t)!,
          _width + (place.$2 - _width) * t,
          angle: (1 - t) * pi * (i.isEven ? 1 : -1),
        ),
      );
    }
    final left = Deal.cards - gone;
    return Stack(
      children: [
        for (var i = 0; i < (left / 5).ceil(); i++)
          _card(deck - Offset(i * 1.2, i * 1.6), _width),
        ...flying,
      ],
    );
  }
}

/// The mode of the round, before its first card. A card comes from the player
/// who chose and turns over in the middle. The mode makes its own move there,
/// and then goes to its place at the top of the screen. For the player who
/// chose it, the icon itself comes from the circle, already open.
class ModeReveal extends StatelessWidget {
  const ModeReveal(
    this.mode, {
    super.key,
    required this.time,
    required this.middle,
    required this.from,
    required this.to,
    this.picked,
  });

  static const total = Duration(milliseconds: 2800);

  /// Size of the mode in the header, where it ends.
  static const smallIcon = 36.0;

  final GameMode mode;

  /// From 0 to 1.
  final double time;

  /// The middle of the table, null before it was drawn once.
  final Rect? middle;
  final Offset? from, to;

  /// Where the icon was in the circle of the player who chose it.
  final Rect? picked;

  /// How far the part between [begin] and [end] is.
  double _part(double begin, double end, [Curve curve = Curves.linear]) =>
      curve.transform(((time - begin) / (end - begin)).clamp(0, 1));

  @override
  Widget build(BuildContext context) {
    final middle = this.middle;
    if (middle == null) return const SizedBox.shrink();
    final s = Strings.of(context);
    final gold = context.colors.primary;
    final still = MediaQuery.disableAnimationsOf(context);

    final arrive = still ? 1.0 : _part(0, 0.19, Curves.easeOutCubic);
    final picked = this.picked;
    final turn = still || picked != null
        ? 1.0
        : _part(0.05, 0.24, Curves.easeInOutCubic);
    final burst = still ? 0.0 : _part(0.16, 0.42, Curves.easeOutCubic);
    final move = still ? 1.0 : _part(0.2, 0.84);
    final leave = still ? 0.0 : _part(0.86, 1, Curves.easeInOutCubic);
    final shown = still
        ? _part(0, 0.08) * (1 - _part(0.92, 1))
        : _part(0.18, 0.28, Curves.easeOut) * (1 - _part(0.83, 0.89));

    final size = min(120.0, min(middle.width * 0.4, middle.height * 0.42));
    final center = middle.center - Offset(0, middle.height * 0.14);
    final glow = size * 2;
    final textTop = center.dy + size / 2 + AppTokens.lg;

    var at = Offset.lerp(picked?.center ?? from ?? center, center, arrive)!;
    at = Offset.lerp(at, to ?? center, leave)!;
    // As small as the cards of an opponent at first, a little too large as it
    // turns, and as small as in the header at last.
    final start = picked == null ? 0.25 : picked.width / size;
    var scale = start + (1 - start) * arrive + 0.12 * sin(burst * pi);
    scale += (smallIcon / size - scale) * leave;
    final angle = (1 - turn) * pi;
    final Widget face = angle > pi / 2
        ? CardBack(width: size / cardRatio)
        : ModeIcon(mode, size: size, at: move);

    return Stack(
      children: [
        Positioned(
          left: center.dx - glow / 2,
          top: center.dy - glow / 2,
          child: CustomPaint(
            size: Size.square(glow),
            painter: _GlowPainter(gold, strength: shown, burst: burst),
          ),
        ),
        Positioned(
          left: middle.left + AppTokens.sm,
          top: textTop,
          width: middle.width - 2 * AppTokens.sm,
          height: max(0, middle.bottom - textTop),
          child: Opacity(
            opacity: shown,
            child: Transform.translate(
              offset: Offset(0, still ? 0 : (1 - shown) * AppTokens.md),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: middle.width - 2 * AppTokens.sm,
                  child: Column(
                    children: [
                      Text(
                        s.mode(mode),
                        textAlign: TextAlign.center,
                        style: context.text.headlineMedium!.copyWith(
                          color: gold,
                        ),
                      ),
                      const SizedBox(height: AppTokens.xs),
                      Text(
                        s.modeHint(mode),
                        textAlign: TextAlign.center,
                        style: context.text.bodyMedium!.copyWith(
                          color: context.colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: at.dx - size / 2,
          top: at.dy - size / 2,
          child: Opacity(
            opacity: still ? shown : 1,
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.001)
                ..rotateY(angle)
                ..scaleByDouble(scale, scale, 1, 1),
              child: SizedBox.square(
                dimension: size,
                child: Center(child: face),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A warm light behind the mode, and a ring that spreads as it lands.
class _GlowPainter extends CustomPainter {
  const _GlowPainter(this.color, {required this.strength, required this.burst});
  final Color color;
  final double strength, burst;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    if (strength > 0) {
      canvas.drawCircle(
        middle,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: 0.3 * strength),
              color.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: middle, radius: radius)),
      );
    }
    if (burst > 0 && burst < 1) {
      canvas.drawCircle(
        middle,
        radius * (0.5 + 0.6 * burst),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = color.withValues(alpha: 0.7 * (1 - burst)),
      );
    }
  }

  @override
  bool shouldRepaint(_GlowPainter old) =>
      old.color != color || old.strength != strength || old.burst != burst;
}

/// The logo of the app in the middle of the table, faint enough to play on.
class _TableLogo extends StatelessWidget {
  const _TableLogo();

  @override
  Widget build(BuildContext context) => Center(
    child: FractionallySizedBox(
      widthFactor: 0.52,
      heightFactor: 0.52,
      child: Image.asset(
        'assets/logo.png',
        color: context.colors.primary.withValues(alpha: 0.32),
        filterQuality: FilterQuality.medium,
        excludeFromSemantics: true,
      ),
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header(
    this.session, {
    required this.onLeave,
    required this.onSettings,
    required this.modeKey,
    required this.revealing,
  });
  final GameSession session;
  final VoidCallback onLeave;
  final VoidCallback? onSettings;
  final Key modeKey;

  /// Keeps the place of the mode free until it arrives there.
  final bool revealing;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final view = session.view!;
    final mode = view.mode;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.xs,
        vertical: AppTokens.xs,
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: s.leave,
            onPressed: onLeave,
            icon: const Icon(Icons.close_rounded),
          ),
          if (mode != null) ...[
            Opacity(
              key: modeKey,
              opacity: revealing ? 0 : 1,
              child: ModeIcon(mode, size: ModeReveal.smallIcon),
            ),
            const SizedBox(width: AppTokens.sm),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The longest mode has to fit on a small phone.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    mode == null || revealing
                        ? s.round(view.roundNumber)
                        : s.mode(mode),
                    maxLines: 1,
                    style: context.text.titleLarge,
                  ),
                ),
                if (mode != null && !revealing || session.code != null)
                  Text(
                    [
                      // Leaves room for the code.
                      if (mode != null && !revealing)
                        session.code == null
                            ? s.round(view.roundNumber)
                            : '${view.roundNumber} / 20',
                      if (session.code != null) session.code!,
                    ].join('   '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodySmall!.copyWith(
                      color: context.colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: s.rules,
            onPressed: () => showRules(context),
            icon: const Icon(Icons.menu_book_rounded),
          ),
          IconButton(
            tooltip: s.scores,
            onPressed: () => showScores(context, session),
            icon: const Icon(Icons.leaderboard_rounded),
          ),
          if (onSettings != null)
            IconButton(
              tooltip: s.settings,
              onPressed: onSettings,
              icon: const Icon(Icons.tune_rounded),
            ),
        ],
      ),
    );
  }
}

/// An opponent: name, cards left, total, and points eaten this round.
class PlayerBadge extends StatelessWidget {
  const PlayerBadge(
    this.session,
    this.seat, {
    super.key,
    this.voice,
    this.fanKey,
    this.dealt = 8,
  });
  final GameSession session;
  final VoiceRoom? voice;
  final int seat;
  final Key? fanKey;

  /// Cards that arrived so far, less than 8 only during a deal.
  final int dealt;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final view = session.view!;
    final player = session.seats[seat];
    final active =
        (view.phase == Phase.playing && view.turn == seat) ||
        (view.phase == Phase.choosing && view.chooser == seat);
    final colors = context.colors;
    final badge = AnimatedContainer(
      duration: context.motion(180),
      padding: const EdgeInsets.all(AppTokens.sm),
      decoration: BoxDecoration(
        color: context.tokens.panelBottom,
        borderRadius: BorderRadius.circular(AppTokens.radius),
        border: Border.all(
          color: active ? colors.primary : context.tokens.hairline,
          width: 1.5,
        ),
        boxShadow: [
          if (active)
            BoxShadow(
              color: colors.primary.withValues(alpha: 0.3),
              blurRadius: 16,
            ),
        ],
      ),
      child: MergeSemantics(
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (player.kind == SeatKind.bot || !player.online) ...[
                  if (player.online)
                    BotIcon(
                      size: 15,
                      level: player.level,
                      label: '${s.bot}, ${s.level(player.level)}',
                    )
                  else
                    Icon(
                      Icons.wifi_off_rounded,
                      size: 14,
                      semanticLabel: s.away,
                      color: colors.onSurfaceVariant,
                    ),
                  const SizedBox(width: AppTokens.xs),
                ],
                Flexible(
                  child: Text(
                    player.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleSmall,
                  ),
                ),
                if (voice case final voice?) TalkingMark(voice, seat, size: 14),
              ],
            ),
            const SizedBox(height: AppTokens.xs),
            ExcludeSemantics(
              child: _BackFan(min(dealt, view.handCounts[seat]), key: fanKey),
            ),
            const SizedBox(height: AppTokens.xs),
            FittedBox(fit: BoxFit.scaleDown, child: _Points(view, seat)),
          ],
        ),
      ),
    );
    if (!mayRemove(session, seat)) return badge;
    return Tooltip(
      message: s.remove(player.name),
      excludeFromSemantics: true,
      child: MergeSemantics(
        child: Semantics(
          button: true,
          onTapHint: s.remove(player.name),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => removePlayer(context, session, seat),
            child: badge,
          ),
        ),
      ),
    );
  }
}

class _BackFan extends StatelessWidget {
  const _BackFan(this.count, {super.key});
  final int count;

  static const _width = 18.0, _step = 7.0;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _width * cardRatio,
    width: _width + 7 * _step,
    child: Stack(
      children: [
        for (var i = 0; i < count; i++)
          Positioned(
            left: (8 - count) * _step / 2 + i * _step,
            child: const CardBack(width: _width),
          ),
      ],
    ),
  );
}

/// Total so far, points of this round, and x2 for the chooser.
class _Points extends StatelessWidget {
  const _Points(this.view, this.seat);
  final GameView view;
  final int seat;

  @override
  Widget build(BuildContext context) {
    final running =
        view.phase == Phase.playing || view.phase == Phase.trickDone;
    final eaten = running ? view.roundPoints[seat] : 0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('${view.liveScores[seat]}', style: context.text.titleMedium),
        if (eaten > 0) ...[
          const SizedBox(width: AppTokens.xs),
          Text(
            '+$eaten',
            style: context.text.titleSmall!.copyWith(
              color: context.colors.error,
            ),
          ),
        ],
        if (view.chooser == seat) ...[
          const SizedBox(width: AppTokens.xs),
          const DoubleTag(),
        ],
      ],
    );
  }
}

class DoubleTag extends StatelessWidget {
  const DoubleTag({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
    decoration: BoxDecoration(
      color: context.colors.primary,
      borderRadius: BorderRadius.circular(AppTokens.xs),
    ),
    child: Text(
      'x2',
      style: context.text.labelMedium!.copyWith(
        color: context.colors.onPrimary,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

class _MyScore extends StatelessWidget {
  const _MyScore(this.view);
  final GameView view;

  @override
  Widget build(BuildContext context) => _Points(view, view.seat);
}

/// The four cards on the table. They arrive from their player's side and
/// leave towards whoever eats them.
class TrickArea extends StatefulWidget {
  const TrickArea(this.view, {super.key});
  final GameView view;

  @override
  State<TrickArea> createState() => _TrickAreaState();
}

class _TrickAreaState extends State<TrickArea> {
  List<PlayedCard> _leaving = const [];

  @override
  void didUpdateWidget(TrickArea old) {
    super.didUpdateWidget(old);
    final before = old.view.trick;
    if (before.length == 4 && widget.view.trick.isEmpty) {
      _leaving = before;
    } else if (widget.view.trick.isNotEmpty) {
      _leaving = const [];
    }
  }

  Offset _side(int seat) => switch ((seat - widget.view.seat) % 4) {
    0 => const Offset(0, 1),
    1 => const Offset(1, 0),
    2 => const Offset(0, -1),
    _ => const Offset(-1, 0),
  };

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // Wide enough apart that no card hides another one's corner.
      final width = min(84.0, min(box.maxWidth / 3.3, box.maxHeight / 3.1));
      final near = Offset(width * 1.06, width * 0.74);
      final far = Offset(box.maxWidth / 2, box.maxHeight / 2);
      Offset at(int seat, Offset distance) {
        final side = _side(seat);
        return Offset(side.dx * distance.dx, side.dy * distance.dy);
      }

      final trick = widget.view.trick;
      final done = trick.length == 4;
      final winner = done ? trickWinner(trick) : -1;
      final s = Strings.of(context);
      return Stack(
        alignment: Alignment.center,
        children: [
          for (final p in _leaving)
            TweenAnimationBuilder<double>(
              key: ValueKey('out${p.card.id}'),
              tween: Tween(begin: 0, end: 1),
              duration: context.motion(320),
              curve: Curves.easeInCubic,
              builder: (_, t, child) => Transform.translate(
                offset: Offset.lerp(
                  at(p.seat, near),
                  at(trickWinner(_leaving), far),
                  t,
                )!,
                child: Opacity(opacity: 1 - t, child: child),
              ),
              child: ExcludeSemantics(child: CardFace(p.card, width: width)),
            ),
          for (final p in trick)
            TweenAnimationBuilder<double>(
              key: ValueKey(p.card.id),
              tween: Tween(begin: 0, end: 1),
              duration: context.motion(260),
              curve: Curves.easeOutCubic,
              builder: (_, t, child) => Transform.translate(
                offset: Offset.lerp(at(p.seat, far), at(p.seat, near), t)!,
                child: child,
              ),
              child: Semantics(
                label: s.card(p.card),
                excludeSemantics: true,
                child: CardFace(
                  p.card,
                  width: width,
                  highlighted: p.seat == winner,
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// Where the cards of a hand lie in a given room.
class _HandSlots {
  factory _HandSlots(double room, int cards) {
    final inner = room - 2 * AppTokens.md;
    final width = min(84.0, inner * 0.2);
    final step = cards < 2
        ? 0.0
        : min(width + AppTokens.xs, (inner - width) / (cards - 1));
    final used = cards == 0 ? 0.0 : width + step * (cards - 1);
    return _HandSlots._(width, step, (room - used) / 2);
  }
  const _HandSlots._(this.width, this.step, this.left);
  final double width, step, left;

  /// How far a card that can be played stands out.
  static const lift = 10.0;
}

class _Hand extends StatelessWidget {
  const _Hand(
    this.view, {
    super.key,
    required this.dealt,
    required this.dealing,
    required this.waiting,
    required this.onTap,
  });
  final GameView view;

  /// Cards that arrived so far, all of them unless [dealing].
  final int dealt;
  final bool dealing;

  /// No card can be played yet, whoever begins.
  final bool waiting;
  final void Function(PlayingCard) onTap;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final playable = waiting ? <PlayingCard>{} : view.playable.toSet();
    return LayoutBuilder(
      builder: (context, box) {
        final cards = view.hand;
        final slots = _HandSlots(box.maxWidth, cards.length);
        final width = slots.width;
        const lift = _HandSlots.lift;
        return SizedBox(
          height: width * cardRatio + lift,
          child: Stack(
            children: [
              for (final (i, card) in cards.take(dealt).indexed)
                AnimatedPositioned(
                  key: ValueKey(card.id),
                  duration: context.motion(180),
                  curve: Curves.easeOutCubic,
                  left: slots.left + i * slots.step,
                  top: playable.contains(card) ? 0 : lift,
                  child: Semantics(
                    button: true,
                    enabled: playable.contains(card),
                    label: s.card(card),
                    excludeSemantics: true,
                    onTap: () => onTap(card),
                    child: GestureDetector(
                      onTap: () => onTap(card),
                      // A dealt card is turned over when it arrives.
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: dealing ? 0 : 1, end: 1),
                        duration: context.motion(180),
                        builder: (_, t, child) => Transform(
                          alignment: Alignment.center,
                          transform: Matrix4.identity()
                            ..rotateY((1 - t) * pi / 2),
                          child: child,
                        ),
                        child: CardFace(
                          card,
                          width: width,
                          dimmed:
                              view.myTurn &&
                              !waiting &&
                              !playable.contains(card),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
