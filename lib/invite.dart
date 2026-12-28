/// Links that bring a friend into a room.
///
/// The web page (docs/index.html) opens the app through [scheme], or offers
/// the download to those who do not have it.
const scheme = 'matekelch';
const invitePage = 'https://nizarhamza.github.io/Ma-Tekelch/';

/// Where Google sends the player back to after signing in.
const signInLink = '$scheme://login';

final _code = RegExp(r'^[A-HJ-NP-Z2-9]{5}$');

/// Longer than the code of a room, so that nobody mixes them up.
final _friendCode = RegExp(r'^[A-HJ-NP-Z2-9]{8}$');

/// After the #, so the code is not sent to the server of the page.
String inviteLink(String code) => '$invitePage#$code';

/// The room code in a link that opened the app, or null.
String? codeFromLink(Uri link) {
  final found = switch (link) {
    Uri(scheme: scheme, host: 'join', pathSegments: [final code]) => code,
    Uri(scheme: 'https', :final fragment)
        when link.toString().startsWith(invitePage) =>
      fragment,
    _ => '',
  }.toUpperCase();
  return _code.hasMatch(found) ? found : null;
}

/// The room code in a scanned QR code, or null when it is something else.
String? codeFromQr(String text) {
  final trimmed = text.trim();
  if (_code.hasMatch(trimmed.toUpperCase())) return trimmed.toUpperCase();
  final link = Uri.tryParse(trimmed);
  return link == null ? null : codeFromLink(link);
}

/// The code of a player in a link, or null.
String? friendFromLink(Uri link) {
  final found = switch (link) {
    Uri(scheme: scheme, host: 'friend', pathSegments: [final code]) => code,
    Uri(scheme: 'https', :final fragment)
        when link.toString().startsWith(invitePage) =>
      fragment,
    _ => '',
  }.toUpperCase();
  return _friendCode.hasMatch(found) ? found : null;
}

/// The code of a player, typed or scanned.
String? friendFromText(String text) {
  final trimmed = text.trim();
  if (_friendCode.hasMatch(trimmed.toUpperCase())) return trimmed.toUpperCase();
  final link = Uri.tryParse(trimmed);
  return link == null ? null : friendFromLink(link);
}

/// What a notification opens: the id of a chat, '' for the friends, or null for
/// another link.
String? chatFromLink(Uri link) => switch (link) {
  Uri(scheme: scheme, host: 'chat', pathSegments: [final id]) => id,
  Uri(scheme: scheme, host: 'friends') => '',
  _ => null,
};
