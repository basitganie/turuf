import 'dart:math';

import 'cards.dart';
import 'engine.dart';
import 'teraan_solver.dart';

class TrumpDecision {
  /// Suit to declare now, or null when delaying.
  final int? suit;

  /// When delaying: which card (6..13) of the chooser's hand decides the suit.
  final int n;
  const TrumpDecision.declare(int s)
      : suit = s,
        n = 0;
  const TrumpDecision.delay(this.n) : suit = null;
}

/// Simple computer player. It only looks at its own hand and public
/// information (cards already played and the current trick).
class Bot {
  static int chooseCut(Random r) => r.nextInt(53); // 0..52

  static double _honour(int rank) {
    switch (rank) {
      case 12:
        return 4;
      case 11:
        return 3;
      case 10:
        return 2;
      case 9:
        return 1.5;
      case 8:
        return 1;
      default:
        return 0;
    }
  }

  static TrumpDecision chooseTrump(List<int> firstFive, Random r) {
    int bestSuit = 0;
    double bestScore = -1;
    for (int s = 0; s < 4; s++) {
      final cards = firstFive.where((c) => suitOf(c) == s).toList();
      double score = cards.length * 1.5;
      for (final c in cards) {
        score += _honour(rankOf(c));
      }
      if (score > bestScore) {
        bestScore = score;
        bestSuit = s;
      }
    }
    if (bestScore >= 8) return TrumpDecision.declare(bestSuit);
    return TrumpDecision.delay(9 + r.nextInt(5));
  }

  /// Cards that nobody has played and that are not in [seat]'s hand.
  static Set<int> _unseen(TurufEngine e, int seat) {
    final s = <int>{for (int i = 0; i < 52; i++) i};
    for (final t in e.trickLog) {
      for (final p in t) {
        s.remove(p.card);
      }
    }
    for (final p in e.trick) {
      s.remove(p.card);
    }
    for (final c in e.hands[seat]) {
      s.remove(c);
    }
    return s;
  }

  static bool _isTop(int card, Set<int> unseen) {
    final s = suitOf(card);
    return !unseen.any((c) => suitOf(c) == s && rankOf(c) > rankOf(card));
  }

  static int _value(TurufEngine e, int c) =>
      rankOf(c) + (suitOf(c) == e.trump ? 20 : 0);

  static int _lowest(TurufEngine e, List<int> cards) {
    int best = cards.first;
    for (final c in cards.skip(1)) {
      if (_value(e, c) < _value(e, best)) best = c;
    }
    return best;
  }

  /// Lowest card, but prefer throwing from a short non-trump suit.
  static int _dump(TurufEngine e, int seat, List<int> legal) {
    final nonTrump = legal.where((c) => suitOf(c) != e.trump).toList();
    if (nonTrump.isEmpty) return _lowest(e, legal);
    final hand = e.hands[seat];
    int count(int suit) => hand.where((c) => suitOf(c) == suit).length;
    nonTrump.sort((a, b) {
      final ca = count(suitOf(a)), cb = count(suitOf(b));
      if (ca != cb) return ca.compareTo(cb);
      return rankOf(a).compareTo(rankOf(b));
    });
    // Do not break up a winning honour just to dump.
    return nonTrump.first;
  }

  static int choosePlay(TurufEngine e, int seat, Random r) {
    final legal = e.legalCards(seat);
    if (legal.length == 1) return legal.first;
    if (e.teraanActive && teamOf(seat) == e.teraanTeam) {
      final m = _teraanMove(e, seat);
      if (m != null) return m;
    }
    final unseen = _unseen(e, seat);
    final trump = e.trump;

    // ---- Leading --------------------------------------------------------
    if (e.trick.isEmpty) {
      final topNonTrump = legal
          .where((c) => suitOf(c) != trump && _isTop(c, unseen))
          .toList();
      if (topNonTrump.isNotEmpty) {
        topNonTrump.sort((a, b) => rankOf(b).compareTo(rankOf(a)));
        return topNonTrump.first;
      }
      final trumps = legal.where((c) => suitOf(c) == trump).toList();
      if (trumps.isNotEmpty) {
        final topTrump = trumps.where((c) => _isTop(c, unseen)).toList();
        if (topTrump.isNotEmpty) return topTrump.first;
      }
      return _dump(e, seat, legal);
    }

    // ---- Following ------------------------------------------------------
    TrickPlay best = e.trick.first;
    for (final p in e.trick.skip(1)) {
      if (e.beats(p.card, best.card)) best = p;
    }
    final partnerWinning = teamOf(best.seat) == teamOf(seat);
    final last = e.trick.length == 3;
    final led = suitOf(e.trick.first.card);
    final following = legal.every((c) => suitOf(c) == led);
    final beaters = legal.where((c) => e.beats(c, best.card)).toList();

    if (partnerWinning) {
      // One opponent still to play and partner's card is not safe: help out
      // with a higher card of the led suit.
      if (!last &&
          following &&
          suitOf(best.card) != trump &&
          !_isTop(best.card, unseen) &&
          beaters.isNotEmpty) {
        beaters.sort((a, b) => rankOf(b).compareTo(rankOf(a)));
        return beaters.first;
      }
      return following ? _lowest(e, legal) : _dump(e, seat, legal);
    }

    if (beaters.isNotEmpty) {
      if (!last) {
        final top = beaters.where((c) => _isTop(c, unseen)).toList();
        if (top.isNotEmpty && following) return top.first;
      }
      return _lowest(e, beaters);
    }
    return following ? _lowest(e, legal) : _dump(e, seat, legal);
  }

  /// Everything not played, not in the team's hands and not on the table:
  /// exactly the opponents' remaining cards.
  static List<int> _opponentPool(TurufEngine e, int seat) {
    final partner = (seat + 2) % 4;
    final s = <int>{for (int i = 0; i < 52; i++) i};
    for (final t in e.trickLog) {
      for (final p in t) {
        s.remove(p.card);
      }
    }
    for (final p in e.trick) {
      s.remove(p.card);
    }
    s.removeAll(e.hands[seat]);
    s.removeAll(e.hands[partner]);
    return s.toList();
  }

  /// After a Kourt the partners see each other's cards. A bot team declares
  /// Teraan only when it is mathematically certain to win every remaining
  /// trick, whatever the opponents hold or play.
  static bool wantsTeraan(TurufEngine e, int seat) {
    final partner = (seat + 2) % 4;
    final solver =
        TeraanSolver(trump: e.trump, teamSeats: [seat, partner]);
    return solver.canWinAll(
      turn: e.turn,
      trickSeats: const [],
      trickCards: const [],
      h0: List<int>.from(e.hands[seat]),
      h1: List<int>.from(e.hands[partner]),
      pool: _opponentPool(e, seat),
    );
  }

  /// While a Teraan is being played the team sees both hands and picks a card
  /// that keeps the win guaranteed (null when none is found).
  static int? _teraanMove(TurufEngine e, int seat) {
    final partner = (seat + 2) % 4;
    final solver = TeraanSolver(
        trump: e.trump, teamSeats: [seat, partner], budget: 800000);
    final pool = _opponentPool(e, seat);
    final tSeats = [for (final p in e.trick) p.seat];
    final tCards = [for (final p in e.trick) p.card];
    final legal = e.legalCards(seat)
      ..sort((a, b) => _value(e, b).compareTo(_value(e, a)));
    for (final c in legal) {
      final h0 = [for (final x in e.hands[seat]) if (x != c) x];
      final ok = solver.canWinAll(
        turn: (seat + 1) % 4,
        trickSeats: [...tSeats, seat],
        trickCards: [...tCards, c],
        h0: h0,
        h1: List<int>.from(e.hands[partner]),
        pool: pool,
      );
      if (ok) return c;
      solver.exhausted = false;
    }
    return null;
  }
}
