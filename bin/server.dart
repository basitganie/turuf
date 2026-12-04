import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:turuf_server/game/room.dart';

/// Turuf online server: rooms with 4-letter codes, WebSocket transport.
/// All game rules live in lib/game (shared with the phone app).

const String _letters = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
const int _maxRooms = 200;

final Random _rng = Random.secure();
final Map<String, OnlineRoom> rooms = {};

class Peer {
  final WebSocket ws;
  OnlineRoom? room;
  int seat = -1;
  Peer(this.ws);

  void send(Map<String, dynamic> m) {
    try {
      ws.add(jsonEncode(m));
    } catch (_) {}
  }
}

class OnlineRoom {
  final String code;
  final GameRoom game;
  final Map<int, Peer> peers = {};
  final Map<int, String> tokens = {};
  DateTime lastActive = DateTime.now();

  OnlineRoom(this.code) : game = GameRoom() {
    game.code = code;
    game.send = (seat, msg) => peers[seat]?.send(msg);
  }

  void touch() => lastActive = DateTime.now();

  /// Seats [peer] (new or returning) and tells it about the room.
  void attach(Peer peer, int seat, String name, String token) {
    final old = peers[seat];
    if (old != null && old != peer) {
      old.send({'t': 'bye', 'why': 'You joined from another device.'});
      old.room = null;
      try {
        old.ws.close();
      } catch (_) {}
    }
    peers[seat] = peer;
    tokens[seat] = token;
    peer.room = this;
    peer.seat = seat;
    game.seat(seat, name);
    peer.send({
      't': 'room',
      'code': code,
      'seat': seat,
      'token': token,
      'owner': game.owner,
    });
    touch();
    game.changed();
  }

  void detach(Peer peer) {
    final seat = peer.seat;
    if (seat < 0 || peers[seat] != peer) return;
    peers.remove(seat);
    game.unseat(seat);
    if (game.owner == seat) {
      for (int s = 0; s < 4; s++) {
        if (game.human[s]) {
          game.owner = s;
          break;
        }
      }
    }
    touch();
    game.changed();
  }
}

String _cleanName(dynamic n) {
  final s = (n is String ? n : '').trim();
  if (s.isEmpty) return 'Player';
  return s.length > 14 ? s.substring(0, 14) : s;
}

String _newCode() {
  for (int i = 0; i < 200; i++) {
    final c = String.fromCharCodes(
        List.generate(4, (_) => _letters.codeUnitAt(_rng.nextInt(_letters.length))));
    if (!rooms.containsKey(c)) return c;
  }
  throw StateError('no free codes');
}

String _newToken() => List.generate(16, (_) => _rng.nextInt(36).toRadixString(36)).join();

void _bye(Peer p, String why) {
  p.send({'t': 'bye', 'why': why});
  Timer(const Duration(milliseconds: 200), () {
    try {
      p.ws.close();
    } catch (_) {}
  });
}

void _onMessage(Peer p, Map<String, dynamic> m) {
  switch (m['t']) {
    case 'create':
      if (p.room != null) return;
      if (rooms.length >= _maxRooms) {
        _bye(p, 'The server is busy. Try again in a few minutes.');
        return;
      }
      final room = OnlineRoom(_newCode());
      rooms[room.code] = room;
      room.game.owner = 0;
      room.attach(p, 0, _cleanName(m['name']), _newToken());
      break;
    case 'join':
      if (p.room != null) return;
      final code = (m['code'] is String ? m['code'] as String : '')
          .trim()
          .toUpperCase();
      final room = rooms[code];
      if (room == null) {
        _bye(p, 'No room with code "$code". Check the code and try again.');
        return;
      }
      final token = m['token'];
      if (token is String) {
        for (final e in room.tokens.entries) {
          if (e.value == token) {
            // Returning player gets the same seat back.
            room.attach(p, e.key, room.game.names[e.key], token);
            return;
          }
        }
      }
      if (room.game.started) {
        _bye(p, 'That game has already started.');
        return;
      }
      final seat = room.game.firstFreeSeat();
      if (seat == null) {
        _bye(p, 'The room is full.');
        return;
      }
      room.attach(p, seat, _cleanName(m['name']), _newToken());
      break;
    case 'sit':
      final r = p.room;
      if (r == null || r.game.started) return;
      final target = m['seat'];
      if (target is int && r.game.moveSeat(p.seat, target)) {
        final tok = r.tokens.remove(p.seat) ?? _newToken();
        r.peers.remove(p.seat);
        final wasOwner = r.game.owner == p.seat;
        p.seat = target;
        r.peers[target] = p;
        r.tokens[target] = tok;
        if (wasOwner) r.game.owner = target;
        p.send({'t': 'room', 'code': r.code, 'seat': target, 'token': tok, 'owner': r.game.owner});
        r.touch();
        r.game.changed();
      }
      break;
    case 'start':
      final r = p.room;
      if (r == null || r.game.started || r.game.owner != p.seat) return;
      r.touch();
      r.game.startGame();
      break;
    case 'act':
      final r = p.room;
      if (r == null || p.seat < 0) return;
      r.touch();
      r.game.handle(p.seat, Map<String, dynamic>.from(m['a'] as Map));
      break;
    case 'ping':
      p.send({'t': 'pong'});
      break;
  }
}

void _onSocket(WebSocket ws) {
  ws.pingInterval = const Duration(seconds: 25);
  final peer = Peer(ws);
  ws.listen((data) {
    if (data is! String || data.length > 4000) return;
    try {
      _onMessage(peer, jsonDecode(data) as Map<String, dynamic>);
    } catch (e) {
      stderr.writeln('bad message: $e');
    }
  }, onDone: () => peer.room?.detach(peer), onError: (_) => peer.room?.detach(peer));
}

void _cleanup() {
  final now = DateTime.now();
  rooms.removeWhere((code, r) {
    final idle = now.difference(r.lastActive);
    final empty = !r.game.hasHumans;
    final dead = (empty && idle.inMinutes >= 10) || idle.inHours >= 6;
    if (dead) r.game.close();
    return dead;
  });
}

Future<void> main() async {
  final port = int.tryParse(Platform.environment['PORT'] ?? '') ?? 10000;
  final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
  stdout.writeln('Turuf server listening on $port');
  Timer.periodic(const Duration(minutes: 1), (_) => _cleanup());
  await for (final req in server) {
    try {
      if (WebSocketTransformer.isUpgradeRequest(req)) {
        _onSocket(await WebSocketTransformer.upgrade(req));
      } else {
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.text
          ..write('Turuf server OK. Rooms: ${rooms.length}\n');
        await req.response.close();
      }
    } catch (e) {
      stderr.writeln('request error: $e');
    }
  }
}
