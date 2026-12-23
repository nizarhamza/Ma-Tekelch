import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../game/cards.dart';
import '../game/engine.dart';
import '../session/session.dart';
import '../session/voice.dart';
import 'card_widgets.dart';
import 'room_tools.dart';
import 'rules_view.dart';
import 'score_sheet.dart';
import 'strings.dart';
import 'theme.dart';

/// The table during a game: opponents, middle, status line and own hand.
class TableView extends StatefulWidget {
  const TableView(this.session, {super.key, required this.onLeave, this.voice});
  final GameSession session;
  final VoiceRoom? voice;
  final VoidCallback onLeave;

  @override
  State<TableView> createState() => _TableViewState();
}

class _TableViewState extends State<TableView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _deal;

  /// Cards that reached their player. All of them, except during a deal.
  int _arrived = Deal.cards;

  /// The round whose cards were dealt last, counted from 0.
  int? _dealtRound;
  final _table = GlobalKey(), _middle = GlobalKey(), _handKey = GlobalKey();
  final _fans = [for (var i = 0; i < 4; i++) GlobalKey()];

  bool get _dealing => _arrived < Deal.cards;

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
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _noticeRound();
  }

  @override
  void didUpdateWidget(TableView old) {
    super.didUpdateWidget(old);
    _noticeRound();
  }

  /// Deals once at the beginning of each round.
  void _noticeRound() {
    final round = view.history.length;
    if (view.phase != Phase.choosing) {
      _dealtRound = round;
      // The game does not wait for a phone that is behind.
      if (view.phase != Phase.playing || view.trick.isNotEmpty) {
        _deal.stop();
        _arrived = Deal.cards;
      }
    } else if (_dealtRound != round) {
      _dealtRound = round;
      if (MediaQuery.disableAnimationsOf(context)) return;
      _arrived = 0;
      _deal.forward(from: 0);
    }
  }

  void _countDealt() {
    final arrived = Deal.arrived(_deal.value);
    if (arrived != _arrived) setState(() => _arrived = arrived);
  }

  @override
  void dispose() {
    _deal.dispose();
    _hintTimer?.cancel();
    super.dispose();
  }

  void _showHint(String text) {
    HapticFeedback.heavyImpact();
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

  String _status(Strings s) {
    if (session.reconnecting) return s.reconnecting;
    if (session.waitingForHost) return s.waitingHost;
    if (_dealing) return s.dealing;
    if (_hint != null) return _hint!;
    final me = view.seat;
    String name(int seat) => session.seats[seat].name;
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
    // Rounds can follow faster than the middle fades from one to the next.
    final round = view.roundNumber;
    final attention =
        _hint != null ||
        view.myTurn ||
        (view.myChoice && !_dealing) ||
        session.waitingForHost ||
        session.reconnecting;
    final table = Column(
      children: [
        _Header(session, onLeave: widget.onLeave),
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
                  child: CustomPaint(
                    key: _middle,
                    painter:
                        view.phase == Phase.playing ||
                            view.phase == Phase.trickDone
                        ? _TableRing(context.colors.primary)
                        : null,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AnimatedSwitcher(
                          duration: context.motion(220),
                          child: switch (view.phase) {
                            _ when _dealing => SizedBox.expand(
                              key: ValueKey(('deal', round)),
                            ),
                            Phase.choosing when view.myChoice => _ModePicker(
                              session,
                              key: ValueKey(('pick', round)),
                            ),
                            Phase.choosing => _Waiting(
                              view,
                              key: ValueKey(('wait', round)),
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
                        if (session.transport != null)
                          Align(
                            alignment: Alignment.bottomCenter,
                            child: ChatToast(session),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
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
      ],
    );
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

/// The gold ring of the home screen, inlaid in the table.
class _TableRing extends CustomPainter {
  const _TableRing(this.gold);
  final Color gold;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide * 0.48;
    final paint = Paint()..style = PaintingStyle.stroke;
    canvas
      ..drawCircle(
        center,
        radius,
        paint
          ..strokeWidth = 1.2
          ..color = gold.withValues(alpha: 0.28),
      )
      ..drawPath(
        starPath(center, radius * 0.62),
        paint
          ..strokeWidth = 1
          ..color = gold.withValues(alpha: 0.16),
      );
  }

  @override
  bool shouldRepaint(_TableRing old) => old.gold != gold;
}

class _Header extends StatelessWidget {
  const _Header(this.session, {required this.onLeave});
  final GameSession session;
  final VoidCallback onLeave;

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
            ModeIcon(mode, size: 36),
            const SizedBox(width: AppTokens.sm),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  mode == null ? s.round(view.roundNumber) : s.mode(mode),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.titleLarge,
                ),
                if (mode != null || session.code != null)
                  Text(
                    [
                      if (mode != null) s.round(view.roundNumber),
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
    return AnimatedContainer(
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
                    BotIcon(size: 15, label: s.bot)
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

class _Waiting extends StatelessWidget {
  const _Waiting(this.view, {super.key});
  final GameView view;

  @override
  Widget build(BuildContext context) => Center(
    child: Wrap(
      spacing: AppTokens.sm,
      children: [
        for (final m in view.modesLeft(view.chooser)) ModeIcon(m, size: 44),
      ],
    ),
  );
}

class _ModePicker extends StatelessWidget {
  const _ModePicker(this.session, {super.key});
  final GameSession session;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final view = session.view!;
    final left = view.modesLeft(view.seat);
    final colors = context.colors;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: AppTokens.sm),
        child: Column(
          children: [
            Text(s.chooseMode, style: context.text.headlineSmall),
            const SizedBox(height: AppTokens.sm),
            for (final m in GameMode.values)
              Padding(
                padding: const EdgeInsets.only(bottom: AppTokens.xs),
                child: Opacity(
                  opacity: left.contains(m) ? 1 : 0.45,
                  child: Material(
                    color: context.tokens.panelBottom,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTokens.radius),
                      side: BorderSide(color: context.tokens.hairline),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: left.contains(m)
                          ? () {
                              HapticFeedback.selectionClick();
                              session.chooseMode(m);
                            }
                          : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppTokens.sm,
                          vertical: 6,
                        ),
                        child: Row(
                          children: [
                            ModeIcon(m, size: 36),
                            const SizedBox(width: AppTokens.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    s.mode(m),
                                    style: context.text.titleSmall,
                                  ),
                                  Text(
                                    left.contains(m) ? s.modeHint(m) : s.used,
                                    style: context.text.bodySmall!.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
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
    required this.onTap,
  });
  final GameView view;

  /// Cards that arrived so far, all of them unless [dealing].
  final int dealt;
  final bool dealing;
  final void Function(PlayingCard) onTap;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final playable = view.playable.toSet();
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
                          dimmed: view.myTurn && !playable.contains(card),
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
