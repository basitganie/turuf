import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'bot.dart';
import 'cards.dart';
import 'engine.dart';
import 'view.dart';

const List<String> kBotNames = ['Basit', 'Aarif', 'Shafkat', 'Aadil'];

/// One table: the rules engine, who sits where, the bots and their timing.
///
/// It knows nothing about sockets. The Wi-Fi host phone and the online server
/// both drive a [GameRoom] and plug in [send] to reach remote players.
class GameRoom {
  final TurufEngine engine;
  final Random _rng;

  final List<String> names = List<String>.from(kBotNames);

  /// True for seats played by a person (a bot plays every other seat).
  final List<bool> human = [false, false, false, false];

  bool started = false;
  bool closed = false;

  /// Seat shown on this device itself (the Wi-Fi host phone), if any.
  final int? localSeat;
  GameView? localView;

  /// Seat that may press "Start" (online rooms).
  int owner = 0;
  String code = '';

  /// Delivers a message to the player at [seat] (not called for [localSeat]).
  void Function(int seat, Map<String, dynamic> msg)? send;

  /// Called after every state change.
  void Function()? onChanged;

  Timer? _timer;

  GameRoom({this.localSeat, Random? rng})
      : _rng = rng ?? Random(),
        engine = TurufEngine(rng: rng);

  // ---- seats -------------------------------------------------------------

  int? firstFreeSeat({int from = 0}) {
    for (int s = from; s < 4; s++) {
      if (!human[s]) return s;
    }
    return null;
  }

  bool get hasHumans => human.contains(true);

  void seat(int s, String name) {
    human[s] = true;
    names[s] = name;
  }

  /// A player left. Before the game the seat becomes free; during the game a
  /// bot takes over so the others can carry on.
  void unseat(int s) {
    human[s] = false;
    if (!started) names[s] = kBotNames[s];
  }

  /// Lobby only: move a player to a free seat.
  bool moveSeat(int from, int to) {
    if (started || to < 0 || to > 3 || human[to] || !human[from]) return false;
    final name = names[from];
    human[from] = false;
    names[from] = kBotNames[from];
    seat(to, name);
    return true;
  }

  // ---- game --------------------------------------------------------------

  void startGame() {
    if (started) return;
    started = true;
    engine.startMatch();
    changed();
  }

  void handle(int seat, Map<String, dynamic> a) {
    if (!started || closed) return;
    final e = engine;
    final v = a['v'];
    switch (a['k']) {
      case 'cut':
        if (e.phase == Phase.cut && e.chooser == seat && v is int) {
          e.cut(v);
        } else {
          return;
        }
        break;
      case 'trump':
        if (e.phase == Phase.trumpChoice &&
            e.chooser == seat &&
            v is int &&
            v >= 0 &&
            v < 4) {
          e.declareTrump(v);
        } else {
          return;
        }
        break;
      case 'delay':
        if (e.phase == Phase.trumpChoice && e.chooser == seat && v is int) {
          e.delayTrump(v);
        } else {
          return;
        }
        break;
      case 'play':
        if (v is int && e.canPlay(seat, v)) {
          e.play(seat, v);
        } else {
          return;
        }
        break;
      case 'teraan':
        if (e.phase == Phase.teraanOffer &&
            teamOf(seat) == e.offerTeam &&
            v is bool) {
          e.answerTeraan(v);
        } else {
          return;
        }
        break;
      case 'next':
        if (e.phase == Phase.gameOver && human[seat]) {
          e.nextGame();
        } else {
          return;
        }
        break;
      default:
        return;
    }
    changed();
  }

  // ---- publishing ----------------------------------------------------------

  Map<String, dynamic> viewJson(int seat) {
    final m = engine.toView(seat);
    m['names'] = names;
    m['human'] = human;
    return m;
  }

  Map<String, dynamic> lobbyJson(int seat) => {
        't': 'lobby',
        'names': names,
        'human': human,
        'seat': seat,
        'owner': owner,
        'code': code,
      };

  /// Publish the new state to everyone and schedule the next bot action.
  void changed() {
    if (closed) return;
    if (started) {
      if (localSeat != null) {
        localView = GameView.fromJson(
            jsonDecode(jsonEncode(viewJson(localSeat!))) as Map<String, dynamic>);
      }
      for (int s = 0; s < 4; s++) {
        if (human[s] && s != localSeat) {
          send?.call(s, {'t': 'view', 'v': viewJson(s)});
        }
      }
    } else {
      for (int s = 0; s < 4; s++) {
        if (human[s] && s != localSeat) send?.call(s, lobbyJson(s));
      }
    }
    onChanged?.call();
    _schedule();
  }

  // ---- bots & timing ---------------------------------------------------------

  void _schedule() {
    _timer?.cancel();
    if (!started || closed) return;
    // Nobody is here: pause instead of letting bots play alone.
    if (!hasHumans) return;
    final e = engine;
    Duration? delay;
    void Function()? action;

    switch (e.phase) {
      case Phase.trickDone:
        delay = const Duration(milliseconds: 1500);
        action = e.finishTrick;
        break;
      case Phase.cut:
        if (!human[e.chooser]) {
          delay = const Duration(milliseconds: 1500);
          action = () => e.cut(Bot.chooseCut(_rng));
        }
        break;
      case Phase.trumpChoice:
        if (!human[e.chooser]) {
          delay = const Duration(milliseconds: 3800); // after the cut + deal animation
          action = () {
            final d = Bot.chooseTrump(e.hands[e.chooser], _rng);
            if (d.suit != null) {
              e.declareTrump(d.suit!);
            } else {
              e.delayTrump(d.n);
            }
          };
        }
        break;
      case Phase.playing:
        if (!human[e.turn]) {
          final firstLead = e.trickLog.isEmpty && e.trick.isEmpty;
          delay = Duration(
              milliseconds: (firstLead ? 4200 : 800) + _rng.nextInt(500));
          final seat = e.turn;
          action = () => e.play(seat, Bot.choosePlay(e, seat, _rng));
        }
        break;
      case Phase.teraanOffer:
        final anyHuman = [for (int s = 0; s < 4; s++) s]
            .any((s) => teamOf(s) == e.offerTeam && human[s]);
        if (!anyHuman) {
          delay = const Duration(milliseconds: 3200); // let the Kourt banner play
          action = () => e.answerTeraan(Bot.wantsTeraan(e, e.leader));
        }
        break;
      default:
        break;
    }
    if (delay != null && action != null) {
      final run = action;
      _timer = Timer(delay, () {
        if (closed) return;
        run();
        changed();
      });
    }
  }

  void close() {
    closed = true;
    _timer?.cancel();
  }
}
