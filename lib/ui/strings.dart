import 'package:flutter/widgets.dart';

import '../game/cards.dart';

enum AppLanguage {
  tunisian('Tounsi'),
  french('Français'),
  english('English');

  const AppLanguage(this.label);
  final String label;

  static AppLanguage forDevice(Locale locale) => switch (locale.languageCode) {
    'ar' => tunisian,
    'fr' => french,
    _ => english,
  };
}

/// Every text of the app, in the order Tunisian, French, English.
class Strings {
  const Strings(this.language);

  final AppLanguage language;

  static Strings of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StringsScope>()!.strings;

  String _t(String tn, String fr, String en) => switch (language) {
    AppLanguage.tunisian => tn,
    AppLanguage.french => fr,
    AppLanguage.english => en,
  };

  String get tagline => _t(
    'Elli yakel a9al, yerba7',
    'Celui qui mange le moins gagne',
    'Eat the least to win',
  );
  String get yourName => _t('Esmek', 'Ton nom', 'Your name');
  String get languageTitle => _t('Logha', 'Langue', 'Language');
  String get playBots =>
      _t('El3ab m3a 3 bots', 'Jouer contre 3 bots', 'Play against 3 bots');
  String get resume =>
      _t('Kammel el partie', 'Reprendre la partie', 'Resume game');
  String resumeRound(int n) =>
      _t('Tour $n / 20', 'Tour $n / 20', 'Round $n / 20');
  String get withFriends => _t('M3a s7abek', 'Avec des amis', 'With friends');
  String get createRoom => _t('A3mel room', 'Créer une table', 'Create a room');
  String get joinRoom => _t('Odkhel l room', 'Rejoindre', 'Join a room');
  String get join => _t('Odkhel', 'Rejoindre', 'Join');
  String get roomCode => _t('Code el room', 'Code de la table', 'Room code');
  String get onlineMissing => _t(
    'El online mazel ma t7adharch. Chouf README.',
    'Le jeu en ligne n\'est pas encore configuré. Voir le README.',
    'Online play is not set up yet. See the README.',
  );
  String get replaceTitle => _t(
    'Tebda partie jdida?',
    'Commencer une nouvelle partie ?',
    'Start a new game?',
  );
  String get replaceBody => _t(
    'El partie elli ma kemletch bech tetfasakh.',
    'La partie en cours sera effacée.',
    'Your unfinished game will be erased.',
  );
  String get newGame => _t('Partie jdida', 'Nouvelle partie', 'New game');
  String get cancel => _t('Batel', 'Annuler', 'Cancel');
  String get back => _t('Arja3', 'Retour', 'Back');
  String get rules => _t('Kifech tal3eb', 'Règles', 'How to play');

  String get shareCode => _t(
    'A3ti el code hedha l s7abek',
    'Donne ce code à tes amis',
    'Give this code to your friends',
  );
  String get copyCode => _t('Copier', 'Copier le code', 'Copy code');
  String get copied => _t('Tcopia', 'Code copié', 'Code copied');
  String get openSeat => _t('Blasa fergha', 'Place libre', 'Open seat');
  String get botFills => _t(
    'El blayes el fergha yakhdhouhom bots',
    'Des bots prennent les places libres',
    'Bots take the open seats',
  );
  String get start => _t('Ebda', 'Commencer', 'Start');
  String get waitingStart => _t(
    'Nestannew moula el room yebda',
    'En attente du créateur de la table',
    'Waiting for the room\'s creator to start',
  );
  String get connecting => _t('Connexion...', 'Connexion...', 'Connecting...');
  String get retry => _t('3awed', 'Réessayer', 'Try again');
  String get noConnection => _t(
    'Ma famech connexion. Chouf el internet.',
    'Connexion impossible. Vérifie ton accès internet.',
    'Could not connect. Check your internet connection.',
  );
  String get roomNotFound => _t(
    'Ma l9inech room b hal code.',
    'Aucune table avec ce code.',
    'No room answers to this code.',
  );
  String get roomFull =>
      _t('El room m3abia.', 'Cette table est complète.', 'This room is full.');
  String get wrongVersion => _t(
    'Lezem nafs el version mta3 el app.',
    'Vous n\'avez pas la même version de l\'application.',
    'You do not have the same version of the app.',
  );
  String get hostGone => _t(
    'Moula el room khraj. El partie wfet.',
    'Le créateur de la table est parti. La partie est terminée.',
    'The room\'s creator left. The game is over.',
  );
  String get waitingHost => _t(
    'Nestannew moula el room yarja3...',
    'En attente du retour du créateur de la table...',
    'Waiting for the room\'s creator to come back...',
  );

  String round(int n) => _t('Tour $n / 20', 'Tour $n / 20', 'Round $n / 20');
  String get you => _t('Enti', 'Toi', 'You');

  /// Shown to the others when somebody plays online without typing a name.
  String guestName(int n) => _t('La3eb $n', 'Joueur $n', 'Player $n');
  String get bot => 'Bot';
  String get away => _t('Ghayeb', 'Absent', 'Away');
  String get chooseMode =>
      _t('Ekhtar el mode', 'Choisis le mode', 'Choose the mode');
  String isChoosing(String name) =>
      _t('$name ykhtar...', '$name choisit...', '$name is choosing...');
  String get yourTurn => _t('Dawrek', 'À toi', 'Your turn');
  String turnOf(String name) =>
      _t('Dawr $name', 'Au tour de $name', '$name\'s turn');
  String eats(String name) => _t('$name kla', '$name mange', '$name eats');
  String get youEat => _t('Klit', 'Tu manges', 'You eat');
  String mustFollow(Suit s) => _t(
    'Lezem tal3eb ${suit(s)}',
    'Tu dois jouer ${suit(s)}',
    'You must play ${suit(s)}',
  );
  String get notYourTurn =>
      _t('Mouch dawrek', 'Ce n\'est pas ton tour', 'It is not your turn');
  String get doubled => _t(
    'Enti tekhtar, nou9atek x2',
    'Tes points comptent double',
    'Your points count double',
  );
  String get used => _t('T3addet', 'Déjà joué', 'Already played');

  String get scores => _t('Nou9at', 'Scores', 'Scores');
  String get total => _t('Total', 'Total', 'Total');
  String get modesLeft => _t('Modes mazelou', 'Modes restants', 'Modes left');
  String get roundOver => _t('Wfa el tour', 'Fin du tour', 'Round over');
  String get nextRound => _t('Tour jdid', 'Tour suivant', 'Next round');
  String get waitingNext => _t(
    'Nestannew moula el room...',
    'En attente du créateur de la table...',
    'Waiting for the room\'s creator...',
  );
  String wins(String name) => _t('$name rba7!', '$name gagne !', '$name wins!');
  String get youWin => _t('Rba7t!', 'Tu gagnes !', 'You win!');
  String get home => _t('Home', 'Accueil', 'Home');
  String get leaveTitle =>
      _t('Tokhrej?', 'Quitter la partie ?', 'Leave the game?');
  String get leaveOffline => _t(
    'El partie tet7fedh, tnajem tkammelha ba3d.',
    'La partie est gardée, tu pourras la reprendre.',
    'The game is saved and you can resume it later.',
  );
  String get leaveHost => _t(
    'Ken tokhrej, el partie twa9ef 3al ness el kol.',
    'Si tu quittes, la partie s\'arrête pour tout le monde.',
    'If you leave, the game stops for everyone.',
  );
  String get leaveGuest => _t(
    'Bot bech yel3ab fi blastek.',
    'Un bot prendra ta place.',
    'A bot will take your seat.',
  );
  String get leave => _t('Okhrej', 'Quitter', 'Leave');
  String get stay => _t('O93od', 'Rester', 'Stay');

  String mode(GameMode m) => switch (m) {
    GameMode.dineri => _t('Dineri', 'Carreaux', 'Diamonds'),
    GameMode.king => _t('R 9alb ahmer', 'Roi de cœur', 'King of hearts'),
    GameMode.dames => _t('Dame', 'Dames', 'Queens'),
    GameMode.last => _t('Final', 'Dernier pli', 'Last trick'),
    GameMode.generale => _t('Generale', 'Générale', 'Generale'),
  };

  String modeHint(GameMode m) => switch (m) {
    GameMode.dineri => _t(
      'Ma tekelch dineri: 10 el wa7da',
      'Ne mange aucun carreau : 10 chacun',
      'Eat no diamonds: 10 each',
    ),
    GameMode.king => _t(
      'Ma tekelch R 9alb ahmer: 75',
      'Ne mange pas le roi de cœur : 75',
      'Do not eat the king of hearts: 75',
    ),
    GameMode.dames => _t(
      'Ma tekelch el dames: 25 el wa7da',
      'Ne mange aucune dame : 25 chacune',
      'Eat no queens: 25 each',
    ),
    GameMode.last => _t(
      'Ma tekelch ekher 4 cartes: 100',
      'Ne mange pas le dernier pli : 100',
      'Do not eat the last 4 cards: 100',
    ),
    GameMode.generale => _t(
      'El 4 modes lkol m3a b3adhhom',
      'Les 4 autres modes à la fois',
      'All 4 other modes at once',
    ),
  };

  String suit(Suit s) => switch (s) {
    Suit.hearts => _t('9alb ahmer', 'cœur', 'hearts'),
    Suit.spades => _t('sbata', 'pique', 'spades'),
    Suit.diamonds => _t('dineri', 'carreau', 'diamonds'),
    Suit.clubs => _t('trefel', 'trèfle', 'clubs'),
  };

  String rank(Rank r) => switch (r) {
    Rank.seven => '7',
    Rank.eight => '8',
    Rank.nine => '9',
    Rank.jack => _t('V', 'V', 'J'),
    Rank.queen => _t('D', 'D', 'Q'),
    Rank.king => _t('R', 'R', 'K'),
    Rank.ten => '10',
    Rank.ace => 'A',
  };

  String card(PlayingCard c) => '${rank(c.rank)} ${suit(c.suit)}';

  String get rankOrder => Rank.values.map(rank).join('  ');

  List<(String, String)> get ruleSections => [
    (
      _t('El hadaf', 'Le but', 'The goal'),
      _t(
        '4 joueurs, 20 tour. Elli 3andou a9al nou9at fel ekher yerba7.',
        '4 joueurs, 20 tours. Le plus petit total à la fin gagne.',
        '4 players, 20 rounds. The lowest total at the end wins.',
      ),
    ),
    (
      _t('El la3b', 'Le jeu', 'Playing'),
      _t(
        'Kol wa7ed 3andou 8 cartes. Lezem tal3eb nafs el naw3. Ken ma 3andekch, '
            'al3eb elli t7eb. Akber carta mel naw3 elli bdina bih takel el 4 '
            'cartes, w moulaha yebda elli ba3dha.',
        'Chacun a 8 cartes. Il faut jouer la couleur demandée. Si tu n\'en as '
            'pas, joue ce que tu veux. La plus forte carte de la couleur '
            'demandée mange les 4 cartes, et son joueur commence le pli '
            'suivant.',
        'Everyone has 8 cards. You must follow the suit that was led. If you '
            'cannot, play anything. The highest card of that suit eats the 4 '
            'cards, and its player leads next.',
      ),
    ),
    (_t('Tartib el cartes', 'Ordre des cartes', 'Card order'), rankOrder),
    (
      _t('Chkoun ykhtar', 'Qui choisit', 'Who chooses'),
      _t(
        'Elli 3andou 7 9alb ahmer ykhtar el loul, ba3d elli 3al ymin. Kol wa7ed '
            'ykhtar kol mode marra barka. Elli ykhtar yebda el la3b, w nou9atou '
            'x2.',
        'Celui qui a le 7 de cœur choisit en premier, puis son voisin de '
            'droite. Chacun choisit chaque mode une seule fois. Celui qui '
            'choisit commence, et ses points comptent double.',
        'The holder of the 7 of hearts chooses first, then the player to the '
            'right. Everyone chooses each mode once. The chooser leads, and '
            'their points count double.',
      ),
    ),
  ];
}

class StringsScope extends InheritedWidget {
  const StringsScope({super.key, required this.strings, required super.child});

  final Strings strings;

  @override
  bool updateShouldNotify(StringsScope old) =>
      old.strings.language != strings.language;
}
