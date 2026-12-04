import 'dart:math';

import 'cards.dart';

/// Game phases.
class Phase {
  static const int cut = 1; // trump chooser splits the deck
  static const int trumpChoice = 2; // first 5 cards dealt, chooser decides
  static const int playing = 3;
  static const int trickDone = 4; // 4 cards on the table, waiting to be swept
  static const int teraanOffer = 5; // 7-0 reached, winners may declare Teraan
  static const int gameOver = 6;
}

class TrickPlay {
  final int seat;
  final int card;
  const TrickPlay(this.seat, this.card);

  List<int> toJson() => [seat, card];
  factory TrickPlay.fromJson(List<dynamic> j) =>
      TrickPlay(j[0] as int, j[1] as int);
}

class GameResult {
  /// Winning team (0 = seats 0&2, 1 = seats 1&3).
  final int winner;

  /// Winner took all of the first 7 tricks (7-0) and did not fail a Teraan.
  final bool kourt;

  /// Team that earned the "Teraan" title, or -1.
  final int teraanTeam;

  /// True when a declared Teraan failed (so the opponents earn the title).
  final bool teraanFailed;

  /// Tricks won by team 0 and team 1 when the game ended.
  final List<int> tricks;

  const GameResult({
    required this.winner,
    required this.kourt,
    required this.teraanTeam,
    required this.teraanFailed,
    required this.tricks,
  });

  Map<String, dynamic> toJson() => {
        'w': winner,
        'k': kourt,
        'tt': teraanTeam,
        'tf': teraanFailed,
        'tr': tricks,
      };

  factory GameResult.fromJson(Map<String, dynamic> j) => GameResult(
        winner: j['w'] as int,
        kourt: j['k'] as bool,
        teraanTeam: j['tt'] as int,
        teraanFailed: j['tf'] as bool,
        tricks: (j['tr'] as List).cast<int>(),
      );
}

/// The authoritative Turuf rules engine. Pure Dart, no UI, no networking.
class TurufEngine {
  final Random rng;

  TurufEngine({Random? rng}) : rng = rng ?? Random();

  List<int> deck = freshDeck();
  final List<List<int>> hands = List.generate(4, (_) => <int>[]);

  int phase = Phase.cut;
  int gameNo = 0;
  int dealer = 0;
  int chooser = 1;

  int? trump;

  /// Number of cards that were in the top part when the deck was last cut.
  int cutK = 0;

  /// 'declared' or 'revealed' (n-th card option).
  String trumpMode = '';
  int trumpN = 0;
  int trumpCard = -1;

  List<TrickPlay> trick = [];
  final List<List<TrickPlay>> trickLog = [];
  int leader = 0;
  int turn = 0;
  int lastWinner = -1;
  final List<int> tricksWon = [0, 0];

  bool teraanActive = false;
  int teraanTeam = -1;
  int offerTeam = -1;

  GameResult? result;

  /// Cards shown during the very first "who is the dealer" draw.
  List<TrickPlay> roleCards = [];

  final List<int> gamesWon = [0, 0];
  final List<int> kourts = [0, 0];
  final List<int> teraans = [0, 0];

  // ---------------------------------------------------------------------
  // Step 1: roles
  // ---------------------------------------------------------------------

  /// Shuffle, draw 4 temporary cards to find the dealer and trump chooser.
  void startMatch() {
    deck = freshDeck()..shuffle(rng);
    final temp = [
      for (int s = 0; s < 4; s++) TrickPlay(s, deck[s]),
    ];
    // Highest card wins; ties on rank broken by suit (spades highest).
    TrickPlay best = temp.first;
    for (final t in temp.skip(1)) {
      final a = rankOf(t.card) * 4 + _suitStrength(suitOf(t.card));
      final b = rankOf(best.card) * 4 + _suitStrength(suitOf(best.card));
      if (a > b) best = t;
    }
    dealer = best.seat;
    chooser = (dealer + 1) % 4;
    roleCards = temp;
    // Temporary cards go back to the bottom of the deck.
    deck = [...deck.sublist(4), ...deck.sublist(0, 4)];
    gamesWon[0] = gamesWon[1] = 0;
    kourts[0] = kourts[1] = 0;
    teraans[0] = teraans[1] = 0;
    gameNo = 1;
    _resetGameState();
    phase = Phase.cut;
  }

  int _suitStrength(int suit) => const [0, 1, 2, 3][suit]; // C < D < H < S

  void _resetGameState() {
    for (final h in hands) {
      h.clear();
    }
    trump = null;
    trumpMode = '';
    trumpN = 0;
    trumpCard = -1;
    trick = [];
    trickLog.clear();
    lastWinner = -1;
    tricksWon[0] = tricksWon[1] = 0;
    teraanActive = false;
    teraanTeam = -1;
    offerTeam = -1;
    result = null;
  }

  // ---------------------------------------------------------------------
  // Steps 2 & 3: cut, deal, trump
  // ---------------------------------------------------------------------

  /// Split the deck at [k] cards from the top (0..52); the bottom part goes on top.
  /// 0 and 52 leave the order unchanged.
  /// Then deal the first 5 cards to everyone.
  void cut(int k) {
    assert(phase == Phase.cut);
    k = k.clamp(0, 52);
    cutK = k;
    deck = [...deck.sublist(k), ...deck.sublist(0, k)];
    roleCards = [];
    for (final h in hands) {
      h.clear();
    }
    _deal(5);
    phase = Phase.trumpChoice;
  }

  int _dealPtr = 0;

  void _deal(int n) {
    if (hands[chooser].isEmpty) _dealPtr = 0;
    for (int i = 0; i < 4; i++) {
      final seat = (chooser + i) % 4;
      for (int j = 0; j < n; j++) {
        hands[seat].add(deck[_dealPtr++]);
      }
    }
  }

  void _dealRest() {
    _deal(4);
    _deal(4);
    phase = Phase.playing;
    leader = chooser;
    turn = chooser;
    trick = [];
  }

  /// Option A: declare the trump suit now.
  void declareTrump(int suit) {
    assert(phase == Phase.trumpChoice);
    trump = suit;
    trumpMode = 'declared';
    _dealRest();
  }

  /// Option B: the suit of the chooser's [n]-th card (6..13) becomes trump.
  void delayTrump(int n) {
    assert(phase == Phase.trumpChoice);
    n = n.clamp(6, 13);
    _dealRest();
    trumpN = n;
    trumpCard = hands[chooser][n - 1];
    trump = suitOf(trumpCard);
    trumpMode = 'revealed';
  }

  // ---------------------------------------------------------------------
  // Step 4: tricks
  // ---------------------------------------------------------------------

  List<int> legalCards(int seat) {
    final hand = hands[seat];
    if (trick.isEmpty) return List<int>.from(hand);
    final led = suitOf(trick.first.card);
    final follow = hand.where((c) => suitOf(c) == led).toList();
    return follow.isNotEmpty ? follow : List<int>.from(hand);
  }

  bool beats(int challenger, int current) {
    final sc = suitOf(challenger), sb = suitOf(current);
    if (sc == sb) return rankOf(challenger) > rankOf(current);
    return sc == trump && sb != trump;
  }

  int trickWinner(List<TrickPlay> t) {
    TrickPlay best = t.first;
    for (final p in t.skip(1)) {
      if (beats(p.card, best.card)) best = p;
    }
    return best.seat;
  }

  bool canPlay(int seat, int card) =>
      phase == Phase.playing && seat == turn && legalCards(seat).contains(card);

  void play(int seat, int card) {
    assert(canPlay(seat, card));
    hands[seat].remove(card);
    trick.add(TrickPlay(seat, card));
    if (trick.length == 4) {
      lastWinner = trickWinner(trick);
      tricksWon[teamOf(lastWinner)]++;
      phase = Phase.trickDone;
    } else {
      turn = (turn + 1) % 4;
    }
  }

  /// Sweep the finished trick off the table and decide what happens next.
  void finishTrick() {
    assert(phase == Phase.trickDone);
    trickLog.add(trick);
    trick = [];
    leader = lastWinner;
    turn = lastWinner;
    final wTeam = teamOf(lastWinner);
    final played = trickLog.length;

    if (teraanActive) {
      if (wTeam != teraanTeam) {
        // Teraan failed: the opponents earn the title and win.
        _end(winner: 1 - teraanTeam, kourt: false, teraan: 1 - teraanTeam, failed: true);
      } else if (played == 13) {
        _end(winner: teraanTeam, kourt: true, teraan: teraanTeam, failed: false);
      } else {
        phase = Phase.playing;
      }
      return;
    }

    if (tricksWon[wTeam] >= 7) {
      if (tricksWon[1 - wTeam] == 0) {
        offerTeam = wTeam;
        phase = Phase.teraanOffer;
      } else {
        _end(winner: wTeam, kourt: false, teraan: -1, failed: false);
      }
    } else {
      phase = Phase.playing;
    }
  }

  /// The team that just scored a Kourt chooses whether to go for all 13.
  void answerTeraan(bool declare) {
    assert(phase == Phase.teraanOffer);
    if (declare) {
      teraanActive = true;
      teraanTeam = offerTeam;
      phase = Phase.playing;
    } else {
      _end(winner: offerTeam, kourt: true, teraan: -1, failed: false);
    }
  }

  void _end({
    required int winner,
    required bool kourt,
    required int teraan,
    required bool failed,
  }) {
    result = GameResult(
      winner: winner,
      kourt: kourt,
      teraanTeam: teraan,
      teraanFailed: failed,
      tricks: List<int>.from(tricksWon),
    );
    gamesWon[winner]++;
    if (kourt) kourts[winner]++;
    if (teraan >= 0) teraans[teraan]++;
    phase = Phase.gameOver;
  }

  // ---------------------------------------------------------------------
  // Step 5: next game (deck is NOT reshuffled)
  // ---------------------------------------------------------------------

  void nextGame() {
    assert(phase == Phase.gameOver);
    final res = result!;
    // Gather cards in the order they were played, then whatever is left in hands.
    final gathered = <int>[
      for (final t in trickLog) ...t.map((p) => p.card),
      for (int s = 0; s < 4; s++) ...hands[s],
    ];
    assert(gathered.length == 52);
    deck = gathered;
    if (teamOf(chooser) != res.winner) {
      chooser = (chooser + 1) % 4;
    }
    dealer = (chooser + 3) % 4;
    gameNo++;
    _resetGameState();
    phase = Phase.cut;
  }

  // ---------------------------------------------------------------------
  // View for one seat (never leaks other hands)
  // ---------------------------------------------------------------------

  /// After a Kourt (7-0) the two partners of the winning team may look at
  /// each other's remaining cards while they decide on, and play, a Teraan.
  List<int> _partnerHandFor(int seat) {
    final team = teamOf(seat);
    final visible = (phase == Phase.teraanOffer && team == offerTeam) ||
        (teraanActive && phase != Phase.gameOver && team == teraanTeam);
    if (!visible) return const [];
    return sortedHand(hands[(seat + 2) % 4]);
  }

  Map<String, dynamic> toView(int seat) => {
        'phase': phase,
        'seat': seat,
        'hand': sortedHand(hands[seat]),
        'counts': [for (final h in hands) h.length],
        'trump': trump,
        'tmode': trumpMode,
        'tn': trumpN,
        'tcard': trumpCard,
        'trick': [for (final p in trick) p.toJson()],
        'turn': turn,
        'leader': leader,
        'dealer': dealer,
        'chooser': chooser,
        'won': tricksWon,
        'games': gamesWon,
        'kourts': kourts,
        'teraans': teraans,
        'gameNo': gameNo,
        'tact': teraanActive,
        'tteam': teraanTeam,
        'offer': offerTeam,
        'lastWinner': lastWinner,
        'played': trickLog.length,
        'phand': _partnerHandFor(seat),
        'ck': cutK,
        'result': result?.toJson(),
        'roles': [for (final p in roleCards) p.toJson()],
      };
}
