import 'package:flutter/material.dart';

import '../game/bot.dart';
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

  /// The tagline as a headline. The second part is in gold.
  (String, String) get headline => (
    _t('Elli yakel\na9al,', 'Mange\nle moins.', 'Eat less.'),
    _t('yerba7.', 'Gagne tout.', 'Win it all.'),
  );
  String get goodEvening => _t('3aslema', 'Bonsoir', 'Good evening');
  String get goodDay => _t('3aslema', 'Bonjour', 'Hello');
  String get heroHint => _t(
    '4 joueurs, 20 tour.\nKol carta te7seb.',
    '4 joueurs, 20 tours.\nChaque carte compte.',
    '4 players, 20 rounds.\nEvery card counts.',
  );
  String get inProgress =>
      _t('Partie ma kemletch', 'Partie en cours', 'Game in progress');
  String get yourScore => _t('Nou9atek', 'Ton score', 'Your score');
  String get yourPlace => _t('Blastek', 'Ta place', 'Your place');
  String get theModes => _t('El 5 modes', 'Les 5 modes', 'The 5 modes');
  String get createHint =>
      _t('Ab3ath code l s7abek', 'Invite avec un code', 'Invite with a code');
  String get joinHint => _t('3andek code?', 'Tu as un code ?', 'Got a code?');

  String get rulesTab => _t('9awa3ed', 'Règles', 'Rules');
  String get stats => 'Stats';
  String get settings => _t('Réglages', 'Réglages', 'Settings');
  String get yourProgress => _t('Ta9adomek', 'Ta progression', 'Your progress');
  String get noStatsTitle => _t(
    'Mazelt ma kammelt 7atta partie',
    'Aucune partie terminée',
    'No finished game yet',
  );
  String get noStatsBody => _t(
    'Kammel partie w stats mta3ek yodhhrou houni.',
    'Termine une partie pour voir tes statistiques ici.',
    'Finish a game to see your statistics here.',
  );
  String get games => _t('Parties', 'Parties', 'Games');
  String get winsLabel => _t('Rbe7t', 'Victoires', 'Wins');
  String get winRate => _t('% rbe7', '% victoires', 'Win rate');
  String get average => _t('Moyenne', 'Moyenne', 'Average');
  String get averageScore => _t('Moyenne', 'Score moyen', 'Average score');
  String get best => _t('A7sen score', 'Record', 'Best score');
  String get lowerIsBetter => _t(
    'A9al nou9at = a7sen',
    'Moins de points, c\'est mieux',
    'Fewer points is better',
  );
  String get scoreCurve =>
      _t('Ekher parties', 'Dernières parties', 'Latest games');
  String get placesTitle => _t('Blayesek', 'Tes places', 'Your places');
  String get eatenByMode => _t(
    'Nou9at fi kol mode (moyenne)',
    'Points mangés par mode, en moyenne',
    'Average points eaten per mode',
  );
  String get history => _t('Historique', 'Historique', 'History');
  String get online => _t('Online', 'En ligne', 'Online');
  String get offline => _t('M3a bots', 'Contre des bots', 'Against bots');
  String points(int n) => _t('$n nou9ta', '$n points', '$n points');
  String place(int n) => switch (language) {
    AppLanguage.tunisian => '#$n',
    AppLanguage.french => n == 1 ? '1er' : '${n}e',
    AppLanguage.english => const ['1st', '2nd', '3rd', '4th'][n - 1],
  };
  String date(DateTime d) {
    String two(int n) => '$n'.padLeft(2, '0');
    return language == AppLanguage.english
        ? '${d.year}-${two(d.month)}-${two(d.day)}'
        : '${two(d.day)}/${two(d.month)}/${d.year}';
  }

  String get player => _t('El la3eb', 'Joueur', 'Player');
  String get data => _t('Stats', 'Statistiques', 'Statistics');
  String get erase =>
      _t('Fassakh el stats', 'Effacer les statistiques', 'Erase statistics');
  String get eraseBody => _t(
    'El parties el kol bech yetfaskhou mel stats. Ma tnajemch traja3hom.',
    'Toutes tes parties seront retirées des statistiques. '
        'C\'est définitif.',
    'All your games will be removed from the statistics. '
        'This cannot be undone.',
  );
  String get licences => _t('Licences', 'Licences', 'Licences');
  String get eraseConfirm => _t('Fassakh', 'Effacer', 'Erase');

  String get yourName => _t('Esmek', 'Ton nom', 'Your name');
  String get languageTitle => _t('Logha', 'Langue', 'Language');
  String get themeTitle => _t('Thème', 'Thème', 'Theme');
  String get soundTitle => _t('Sout', 'Son', 'Sound');
  String get soundEffects =>
      _t('Aswat el lo3ba', 'Effets sonores', 'Sound effects');
  String get soundEffectsHint => _t(
    'Yosktou ki el telifoun silencieux',
    'Coupés quand le téléphone est en silencieux',
    'Off while the phone is on silent',
  );
  String get music => _t('Mousi9a', 'Musique', 'Music');
  String get musicHint => _t(
    'To9ef ki 7ad ya7ki fel micro',
    'S\'arrête quand quelqu\'un ouvre son micro',
    'Stops while somebody\'s mic is open',
  );
  String get pureBlack => _t('Ak7el khales', 'Noir pur', 'Pure black');
  String get pureBlackHint =>
      _t('Lel thème el ghame9', 'Pour le thème sombre', 'For the dark theme');
  String themeMode(ThemeMode mode) => switch (mode) {
    ThemeMode.system => _t('Auto', 'Auto', 'Auto'),
    ThemeMode.light => _t('Fete7', 'Clair', 'Light'),
    ThemeMode.dark => _t('Ghame9', 'Sombre', 'Dark'),
  };
  String get playBots =>
      _t('El3ab m3a 3 bots', 'Jouer contre 3 bots', 'Play against 3 bots');
  String get opponents =>
      _t('El bots mta3 el partie', 'Tes adversaires', 'Your opponents');
  String get botLevel => _t('Niveau el bot', 'Niveau du bot', 'Bot level');
  String get onTheLeft => _t('3al ysar', 'À gauche', 'Left');
  String get across => _t('9balek', 'En face', 'Across');
  String get onTheRight => _t('3al ymin', 'À droite', 'Right');
  String level(BotLevel level) => switch (level) {
    BotLevel.easy => _t('Sehel', 'Facile', 'Easy'),
    BotLevel.medium => _t('Moyen', 'Moyen', 'Medium'),
    BotLevel.hell => _t('Jhannem', 'Enfer', 'Hell'),
  };
  String levelHint(BotLevel level) => switch (level) {
    BotLevel.easy => _t(
      'Yaghlet barcha',
      'Se trompe souvent',
      'Often makes mistakes',
    ),
    BotLevel.medium => _t('Yal3eb mli7', 'Joue bien', 'Plays well'),
    BotLevel.hell => _t(
      'Ya9ra el cartes w ylawej 3lik',
      'Devine les cartes et te vise',
      'Reads the cards and targets you',
    ),
  };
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
  String get seatOrder => _t(
    'Jbed el la3ebin bech tratteb el dawr',
    'Fais glisser les joueurs pour choisir l\'ordre',
    'Drag the players to choose the order of play',
  );
  String get moveSeat => _t('Baddel el blasa', 'Déplacer', 'Move');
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
  String get playAlone =>
      _t('Kammel m3a el bots', 'Continuer avec des bots', 'Continue with bots');
  String get playAloneHint => _t(
    'S7abek ma ynajmouch yarj3ou lel partie hedhi.',
    'Tes amis ne pourront plus revenir dans cette partie.',
    'Your friends cannot come back to this game.',
  );
  String get asking => _t(
    'Nestannew moula el room ydakhlek...',
    'En attente de l\'accord du créateur de la table...',
    'Waiting for the room\'s creator to let you in...',
  );
  String get declined => _t(
    'Moula el room ma dakhlekch.',
    'Le créateur de la table ne t\'a pas laissé entrer.',
    'The room\'s creator did not let you in.',
  );
  String wantsIn(String name) =>
      _t('$name y7eb yodkhel', '$name veut entrer', '$name wants to come in');
  String get answer => _t('Jaweb', 'Répondre', 'Answer');
  String get whichSeat => _t(
    'Ken kan yal3eb m3akom, a3tih blastou. Yekhou nou9atha.',
    'Si cette personne jouait avec vous, rends-lui sa place. Elle en garde '
        'les points.',
    'If they were playing with you, give them their seat back. It keeps its '
        'points.',
  );
  String seatOf(String name) =>
      _t('Blaset $name', 'Place de $name', '$name\'s seat');
  String gaveUp(String name) => _t(
    '$name ma 3adech yestanna.',
    '$name n\'attend plus.',
    '$name is no longer waiting.',
  );
  String get refuse => _t('La', 'Refuser', 'Refuse');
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
  String get removed => _t(
    'Moula el room na77ak mel partie.',
    'Le créateur de la table t\'a retiré de la partie.',
    'The room\'s creator removed you from the game.',
  );
  String get hostLeft => _t(
    'Moula el room khraj.',
    'Le créateur de la table est parti.',
    'The room\'s creator left.',
  );
  String get goOn =>
      _t('Kammel el partie', 'Continuer la partie', 'Continue the game');
  String get goOnHint => _t(
    'El nou9at yo93dou, w el tour yet3awed.',
    'Les scores restent, et le tour recommence.',
    'The scores stay, and the round is dealt again.',
  );
  String remove(String name) =>
      _t('Na77i $name', 'Retirer $name', 'Remove $name');
  String removeTitle(String name) =>
      _t('Tna77i $name?', 'Retirer $name ?', 'Remove $name?');
  String get removeBody => _t(
    'Ma ynajjamch yarja3 lel room hedhi.',
    'Cette personne ne pourra pas revenir à cette table.',
    'They cannot come back to this room.',
  );
  String get removeButton => _t('Na77i', 'Retirer', 'Remove');
  String seconds(int n) => _t('$n s', '$n s', '$n s');
  String nextIn(int n) =>
      _t('Tour jdid ba3d $n s', 'Tour suivant dans $n s', 'Next round in $n s');
  String get reconnecting => _t(
    'El connexion t9asset, n3awdou njarrbou...',
    'Connexion perdue, nouvelle tentative...',
    'Connection lost, trying again...',
  );
  String get waitingHost => _t(
    'Nestannew moula el room yarja3...',
    'En attente du retour du créateur de la table...',
    'Waiting for the room\'s creator to come back...',
  );

  String get qrLabel => _t('QR code', 'QR code', 'QR code');
  String get qrHint => _t(
    'S7abek yscannouh men "Odkhel l room"',
    'Tes amis le scannent depuis "Rejoindre"',
    'Friends scan it from "Join a room"',
  );
  String get scanQr =>
      _t('Scanni el QR code', 'Scanner le QR code', 'Scan the QR code');
  String get scanHint => _t(
    '7ott el QR code mta3 sa7bek fi west el cadre',
    'Place le QR code de ton ami dans le cadre',
    'Place your friend\'s QR code in the frame',
  );
  String get scanOther => _t(
    'El QR code hedha mouch mta3 room.',
    'Ce QR code n\'est pas celui d\'une table.',
    'This QR code is not from a room.',
  );
  String get cameraRefused => _t(
    'El camera ma t7allethch. Chouf el autorisation fi réglages mta3 el '
        'telifoun, walla ekteb el code.',
    'La caméra n\'a pas pu s\'ouvrir. Autorise-la dans les réglages du '
        'téléphone, ou écris le code.',
    'The camera could not be opened. Allow it in the phone\'s settings, or '
        'type the code.',
  );
  String get shareLink =>
      _t('Ab3ath el lien', 'Partager le lien', 'Share the link');
  String inviteText(String code, String link) => _t(
    'Ija nal3bou Ma Tekelch! Code: $code\n$link',
    'Viens jouer à Ma Tekelch avec moi ! Code : $code\n$link',
    'Come and play Ma Tekelch with me! Code: $code\n$link',
  );
  String get leaveFirst => _t(
    'Okhrej mel partie hedhi 9bal.',
    'Quitte d\'abord cette partie pour rejoindre l\'autre.',
    'Leave this game first to join the other one.',
  );

  String get chat => _t('Messages', 'Messages', 'Messages');
  String unread(int n) => n == 1
      ? _t('Message jdid', '1 nouveau message', '1 new message')
      : _t('$n messages jdod', '$n nouveaux messages', '$n new messages');
  String get chatHint => _t('Ekteb...', 'Écris un message', 'Write a message');
  String get chatEmpty => _t(
    'Mazel 7ad ma kteb chay.',
    'Personne n\'a encore écrit.',
    'Nobody has written anything yet.',
  );
  String get send => _t('Ab3ath', 'Envoyer', 'Send');
  String get sending => _t('Yetba3ath...', 'Envoi en cours', 'Sending');
  String get micOpen => _t('7ell el micro', 'Ouvrir le micro', 'Open the mic');
  String get micClose =>
      _t('Sakker el micro', 'Couper le micro', 'Close the mic');
  String get micRefused => _t(
    'El micro ma t7allech. Chouf el autorisation fi réglages mta3 el telifoun.',
    'Le micro n\'a pas pu s\'ouvrir. Autorise-le dans les réglages du '
        'téléphone.',
    'The mic could not be opened. Allow it in the phone\'s settings.',
  );
  String get soundOn =>
      _t('Esma3 el la3ebin', 'Écouter les joueurs', 'Hear the players');
  String get soundOff => _t(
    'Ma tesma3ch el la3ebin',
    'Ne plus écouter les joueurs',
    'Mute the players',
  );
  String get talking => _t('Micro ma7loul', 'Micro ouvert', 'Mic open');
  String get notHeard => _t(
    'Sotou ma yousselch',
    'Le son ne passe pas',
    'The sound does not get through',
  );

  String get notHeardWhy => _t(
    'Sotou ma yousselch: el réseau yblokih. Jarrbou nafs el Wi-Fi.',
    'Le son ne passe pas entre vos deux réseaux. Essayez le même Wi-Fi.',
    'The sound does not get through between your networks. Try the same Wi-Fi.',
  );

  String get account => _t('Compte', 'Compte', 'Account');
  String get accountHint => _t(
    'Odkhel b compte Google bech esmek w stats mta3ek yab9aw ken tbaddel '
        'telifoun. Mouch lezem bech tal3eb.',
    'Connecte-toi pour garder ton nom et tes statistiques si tu changes de '
        'téléphone. Ce n\'est pas obligatoire pour jouer.',
    'Sign in to keep your name and statistics when you change phones. You can '
        'play without it.',
  );
  String get signInGoogle =>
      _t('Odkhel b Google', 'Continuer avec Google', 'Continue with Google');
  String get signOut => _t('Okhrej', 'Se déconnecter', 'Sign out');
  String get signOutTitle =>
      _t('Tokhrej mel compte?', 'Se déconnecter ?', 'Sign out?');
  String get signOutBody => _t(
    'Stats mta3ek yab9aw fel compte, w yarj3ou ki todkhel marra okhra.',
    'Tes statistiques restent dans ton compte et reviennent à la prochaine '
        'connexion.',
    'Your statistics stay in your account and come back when you sign in '
        'again.',
  );
  String get saved =>
      _t('Kol chay met7afedh', 'Tout est enregistré', 'Everything is saved');
  String get saving => _t('Yetsajjel...', 'Enregistrement...', 'Saving...');
  String get googleNotSetUp => _t(
    'Connexion b Google mazelt ma t7adhretch.',
    'La connexion avec Google n\'est pas encore configurée.',
    'Google sign-in is not set up yet.',
  );
  String get accountFailed => _t(
    'Ma najjamnech nousslou lel compte. Chouf el internet.',
    'Compte inaccessible pour le moment. Vérifie ta connexion.',
    'Your account cannot be reached right now. Check your connection.',
  );

  String updateTitle(String v) =>
      _t('Version $v jdida', 'Version $v disponible', 'Version $v is out');
  String updateBody(int mb) => _t(
    '$mb Mo. El stats mta3ek yab9aw.',
    '$mb Mo. Tes statistiques sont conservées.',
    '$mb MB. Your statistics are kept.',
  );
  String get updateReady => _t(
    'T7ammlet. Stats mta3ek yab9aw.',
    'Déjà téléchargée. Tes statistiques sont conservées.',
    'Already downloaded. Your statistics are kept.',
  );
  String get install => _t('Installi', 'Installer', 'Install');
  String get appTitle => _t('El app', 'Application', 'App');
  String version(String v) => 'Version $v';
  String get checkUpdate => _t(
    'Chouf ken famma version jdida',
    'Rechercher une mise à jour',
    'Check for updates',
  );
  String get checking =>
      _t('N9allbou...', 'Recherche en cours...', 'Checking...');
  String get upToDate => _t(
    '3andek ekher version',
    'Tu as la dernière version',
    'You have the latest version',
  );
  String get checkFailed => _t(
    'Ma najjamnech n9allbou. Chouf el internet.',
    'Recherche impossible. Vérifie ta connexion.',
    'Could not check. Check your connection.',
  );
  String get update => _t('Mise à jour', 'Mettre à jour', 'Update');
  String updateLoading(int percent) => _t(
    'Yet7ammel... $percent %',
    'Téléchargement... $percent %',
    'Downloading... $percent%',
  );
  String get updateInstalling => _t(
    'Wafe9 3al installation ki Android yes2lek.',
    'Accepte l\'installation quand Android te le demande.',
    'Accept the installation when Android asks.',
  );
  String get updateFailed => _t(
    'El mise à jour ma kemletch.',
    'La mise à jour n\'a pas abouti.',
    'The update did not go through.',
  );

  String round(int n) => _t('Tour $n / 20', 'Tour $n / 20', 'Round $n / 20');
  String get you => _t('Enti', 'Toi', 'You');

  /// Shown to the others when somebody plays online without typing a name.
  String guestName(int n) => _t('La3eb $n', 'Joueur $n', 'Player $n');
  String get bot => 'Bot';
  String get away => _t('Ghayeb', 'Absent', 'Away');
  String get chooseMode =>
      _t('Ekhtar el mode', 'Choisis le mode', 'Choose the mode');
  String get lastMode =>
      _t('Ba9alek mode wa7ed', 'Ton dernier mode', 'Your last mode');
  String isChoosing(String name) =>
      _t('$name ykhtar...', '$name choisit...', '$name is choosing...');
  String chose(String name, GameMode m) => _t(
    '$name khtar: ${mode(m)}',
    '$name a choisi : ${mode(m)}',
    '$name chose: ${mode(m)}',
  );
  String youChose(GameMode m) => _t(
    'Khtart: ${mode(m)}',
    'Tu as choisi : ${mode(m)}',
    'You chose: ${mode(m)}',
  );
  String get yourTurn => _t('Dawrek', 'À toi', 'Your turn');
  String get takeAll => _t('Koul el kol', 'Tout manger', 'Take all');
  String get takeAllTitle =>
      _t('Takel el kol?', 'Tout manger ?', 'Take everything?');
  String takeAllBody(int n) => _t(
    'Mazel tnajem ma takelch el kol. Ken tkammel, el cartes el kol lik: '
        '+${points(n)}.',
    'Tu peux encore éviter des cartes. Si tu continues, toutes les cartes '
        'restantes sont pour toi : +${points(n)}.',
    'You may still avoid some cards. If you go on, you take every card that '
        'is left: +${points(n)}.',
  );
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
  String get playAgain => _t('Partie okhra', 'Rejouer', 'Play again');
  String get waitingAgain => _t(
    'Moula el room ynajem ybda partie okhra.',
    'Le créateur de la table peut relancer une partie.',
    'The room\'s creator can start another game.',
  );
  String get dealing =>
      _t('Nfar9ou el cartes...', 'Distribution...', 'Dealing...');
  String get home => _t('Home', 'Accueil', 'Home');
  String get leaveTitle =>
      _t('Tokhrej?', 'Quitter la partie ?', 'Leave the game?');
  String get leaveOffline => _t(
    'El partie tet7fedh, tnajem tkammelha ba3d.',
    'La partie est gardée, tu pourras la reprendre.',
    'The game is saved and you can resume it later.',
  );
  String get leaveHost => _t(
    'Ken tokhrej ma tnajjamch tarja3. S7abek ynajmou ykamlou men 8irek.',
    'Tu ne pourras pas revenir. Tes amis peuvent continuer sans toi.',
    'You cannot come back. Your friends can continue without you.',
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

  /// The letters of the cards played with in Tunisia, in every language.
  String rank(Rank r) => switch (r) {
    Rank.seven => '7',
    Rank.eight => '8',
    Rank.nine => '9',
    Rank.jack => 'V',
    Rank.queen => 'D',
    Rank.king => 'R',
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
