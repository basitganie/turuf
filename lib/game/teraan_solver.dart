import 'cards.dart';

/// Decides whether a team can be *certain* of winning every remaining trick.
///
/// The team knows both of its own hands. The opponents' cards are known as a
/// pool (everything not played and not in the team's hands) but not which
/// opponent holds what. To stay safe the opponents are allowed to play any
/// card of the pool at any of their turns, ignoring follow-suit. If the team
/// still wins everything, the win is guaranteed.
class TeraanSolver {
  final int? trump;
  final int teamParity;
  final List<int> teamSeats;
  int budget;
  int _nodes = 0;
  bool exhausted = false;
  final Map<String, bool> _memo = {};

  TeraanSolver({
    required this.trump,
    required this.teamSeats,
    this.budget = 1200000,
  }) : teamParity = teamSeats.first % 2;

  bool _beats(int a, int b) {
    final sa = suitOf(a), sb = suitOf(b);
    if (sa == sb) return rankOf(a) > rankOf(b);
    return sa == trump && sb != trump;
  }

  int _value(int c) => rankOf(c) + (suitOf(c) == trump ? 20 : 0);

  /// True when the team wins all remaining tricks whatever the opponents do.
  /// [h0]/[h1] are the hands of teamSeats[0]/teamSeats[1].
  bool canWinAll({
    required int turn,
    required List<int> trickSeats,
    required List<int> trickCards,
    required List<int> h0,
    required List<int> h1,
    required List<int> pool,
  }) {
    final r = _win(turn, trickSeats, trickCards, h0, h1, pool);
    return r && !exhausted;
  }

  List<int> _options(List<int> source, List<int> trickCards, bool follow,
      Set<int> alive, bool highFirst) {
    List<int> legal = source;
    if (follow && trickCards.isNotEmpty) {
      final led = suitOf(trickCards.first);
      final f = source.where((c) => suitOf(c) == led).toList();
      if (f.isNotEmpty) legal = f;
    }
    // Cards that are equivalent (no live card of that suit between them) are
    // tried only once.
    final sorted = List<int>.from(legal)..sort();
    final out = <int>[];
    int? prev;
    for (final c in sorted) {
      if (prev != null && suitOf(prev) == suitOf(c)) {
        bool between = false;
        for (int r = rankOf(prev) + 1; r < rankOf(c); r++) {
          if (alive.contains(makeCard(suitOf(c), r))) {
            between = true;
            break;
          }
        }
        if (!between) {
          prev = c;
          continue;
        }
      }
      out.add(c);
      prev = c;
    }
    if (highFirst) out.sort((a, b) => _value(b).compareTo(_value(a)));
    return out;
  }

  static List<int> _without(List<int> l, int c) =>
      [for (final x in l) if (x != c) x];

  bool _win(int turn, List<int> tSeats, List<int> tCards, List<int> h0,
      List<int> h1, List<int> pool) {
    if (exhausted) return false;
    if (++_nodes > budget) {
      exhausted = true;
      return false;
    }
    if (tCards.length == 4) {
      int best = 0;
      for (int i = 1; i < 4; i++) {
        if (_beats(tCards[i], tCards[best])) best = i;
      }
      final w = tSeats[best];
      if (w % 2 != teamParity) return false;
      if (h0.isEmpty && h1.isEmpty && pool.isEmpty) return true;
      return _win(w, const [], const [], h0, h1, pool);
    }

    String? key;
    if (tCards.isEmpty) {
      final a = List<int>.from(h0)..sort();
      final b = List<int>.from(h1)..sort();
      final p = List<int>.from(pool)..sort();
      key = '$turn|${a.join(',')}|${b.join(',')}|${p.join(',')}';
      final hit = _memo[key];
      if (hit != null) return hit;
    }

    final alive = <int>{...h0, ...h1, ...pool, ...tCards};
    bool result;
    if (turn == teamSeats[0] || turn == teamSeats[1]) {
      final mine = turn == teamSeats[0] ? h0 : h1;
      result = false;
      for (final c in _options(mine, tCards, true, alive, true)) {
        final nm = _without(mine, c);
        final ok = turn == teamSeats[0]
            ? _win((turn + 1) % 4, [...tSeats, turn], [...tCards, c], nm, h1, pool)
            : _win((turn + 1) % 4, [...tSeats, turn], [...tCards, c], h0, nm, pool);
        if (ok) {
          result = true;
          break;
        }
        if (exhausted) return false;
      }
    } else {
      result = true;
      for (final c in _options(pool, tCards, false, alive, true)) {
        if (!_win((turn + 1) % 4, [...tSeats, turn], [...tCards, c], h0, h1,
            _without(pool, c))) {
          result = false;
          break;
        }
        if (exhausted) return false;
      }
    }
    if (key != null && !exhausted) _memo[key] = result;
    return result;
  }
}
