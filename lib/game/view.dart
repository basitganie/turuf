import 'cards.dart';
import 'engine.dart';

/// What one player is allowed to see. Built from [TurufEngine.toView] on the
/// host and sent over the network as JSON to the other phones.
class GameView {
  final int phase;
  final int seat;
  final List<int> hand;

  /// Partner's remaining cards; only filled for the team going for Teraan.
  final List<int> partnerHand;
  final List<int> counts;
  final int cutK;
  final int? trump;
  final String trumpMode;
  final int trumpN;
  final int trumpCard;
  final List<TrickPlay> trick;
  final int turn;
  final int leader;
  final int dealer;
  final int chooser;
  final List<int> won;
  final List<int> games;
  final List<int> kourts;
  final List<int> teraans;
  final int gameNo;
  final bool teraanActive;
  final int teraanTeam;
  final int offerTeam;
  final int lastWinner;
  final int played;
  final GameResult? result;
  final List<TrickPlay> roles;
  final List<String> names;
  final List<bool> human;

  const GameView({
    required this.phase,
    required this.seat,
    required this.hand,
    required this.partnerHand,
    required this.counts,
    required this.cutK,
    required this.trump,
    required this.trumpMode,
    required this.trumpN,
    required this.trumpCard,
    required this.trick,
    required this.turn,
    required this.leader,
    required this.dealer,
    required this.chooser,
    required this.won,
    required this.games,
    required this.kourts,
    required this.teraans,
    required this.gameNo,
    required this.teraanActive,
    required this.teraanTeam,
    required this.offerTeam,
    required this.lastWinner,
    required this.played,
    required this.result,
    required this.roles,
    required this.names,
    required this.human,
  });

  factory GameView.fromJson(Map<String, dynamic> j) {
    List<TrickPlay> plays(dynamic l) => [
          for (final x in (l as List)) TrickPlay.fromJson(x as List),
        ];
    return GameView(
      phase: j['phase'] as int,
      seat: j['seat'] as int,
      hand: (j['hand'] as List).cast<int>(),
      partnerHand: (j['phand'] as List).cast<int>(),
      counts: (j['counts'] as List).cast<int>(),
      cutK: j['ck'] as int,
      trump: j['trump'] as int?,
      trumpMode: j['tmode'] as String,
      trumpN: j['tn'] as int,
      trumpCard: j['tcard'] as int,
      trick: plays(j['trick']),
      turn: j['turn'] as int,
      leader: j['leader'] as int,
      dealer: j['dealer'] as int,
      chooser: j['chooser'] as int,
      won: (j['won'] as List).cast<int>(),
      games: (j['games'] as List).cast<int>(),
      kourts: (j['kourts'] as List).cast<int>(),
      teraans: (j['teraans'] as List).cast<int>(),
      gameNo: j['gameNo'] as int,
      teraanActive: j['tact'] as bool,
      teraanTeam: j['tteam'] as int,
      offerTeam: j['offer'] as int,
      lastWinner: j['lastWinner'] as int,
      played: j['played'] as int,
      result: j['result'] == null
          ? null
          : GameResult.fromJson(Map<String, dynamic>.from(j['result'] as Map)),
      roles: plays(j['roles']),
      names: (j['names'] as List).cast<String>(),
      human: (j['human'] as List).cast<bool>(),
    );
  }

  int get myTeam => teamOf(seat);

  /// Cards from [hand] that may be played right now.
  List<int> get legal {
    if (phase != Phase.playing || turn != seat) return const [];
    if (trick.isEmpty) return hand;
    final led = suitOf(trick.first.card);
    final follow = hand.where((c) => suitOf(c) == led).toList();
    return follow.isNotEmpty ? follow : hand;
  }

  /// Seat shown at a screen position: 0 = me (bottom), 1 = left, 2 = top
  /// (my partner), 3 = right.
  int seatAt(int position) => (seat + position) % 4;

  String nameOf(int s) => names[s];
}
