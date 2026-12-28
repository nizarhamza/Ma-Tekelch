import 'package:flutter/services.dart';

import 'session/transport.dart';
import 'ui/strings.dart';

enum NewsKind { text, game, added, asks, accepted }

/// Something a friend did. The same as an answer of social_news in friends.sql.
class News {
  const News({
    required this.seq,
    required this.kind,
    required this.name,
    this.chat = '',
    this.body = '',
    this.group = '',
  });
  final int seq;
  final NewsKind kind;

  /// Who did it.
  final String name;
  final String chat;

  /// The message, or the code of the room.
  final String body;

  /// The name of the group, when it was in one.
  final String group;

  Map<String, Object> toJson() => {
    'seq': seq,
    'kind': kind.name,
    'name': name,
    'chat': chat,
    'body': body,
    'group': group,
  };
}

/// What the phone needs to look for news and show them without the app.
class NoticeTexts {
  const NoticeTexts(this.values);

  factory NoticeTexts.of(Strings s, String secret) => NoticeTexts({
    'url': OnlineConfig.url,
    'key': OnlineConfig.key,
    'secret': secret,
    'messages': s.friendsTab,
    'games': s.invitations,
    'asks': s.newsAsks('{name}'),
    'accepted': s.newsAccepted('{name}'),
    'game': s.newsGame('{name}'),
    'added': s.newsAdded('{name}'),
  });
  final Map<String, String> values;
}

/// The notifications of the phone.
abstract class Notices {
  /// Asks for the permission. False when the player refuses.
  Future<bool> ask();

  /// Looks for news while the app is closed. Null stops it.
  Future<void> watch(NoticeTexts? texts);

  /// Everything up to this number was seen in the app.
  Future<void> seen(int seq);
  Future<void> show(List<News> news);

  /// Takes away what is shown about a chat.
  Future<void> clear(String chat);
}

/// Android's, see Notices.kt. Does nothing elsewhere.
class PhoneNotices implements Notices {
  static const _channel = MethodChannel('matekelch/notices');

  Future<T?> _try<T>(String method, [Object? argument]) async {
    try {
      return await _channel.invokeMethod<T>(method, argument);
    } on PlatformException {
      return null; // The badges in the app still work.
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<bool> ask() async => await _try<bool>('ask') ?? true;
  @override
  Future<void> watch(NoticeTexts? texts) => _try('watch', texts?.values);
  @override
  Future<void> seen(int seq) => _try('seen', seq);
  @override
  Future<void> show(List<News> news) =>
      _try('show', [for (final n in news) n.toJson()]);
  @override
  Future<void> clear(String chat) => _try('clear', chat);
}
