# Turuf online server

Small Dart WebSocket server for Turuf online rooms (4-letter codes, up to 4 players, bots fill empty seats).
The files in `lib/game` are copies of the game rules from the app (`turuf/lib/game`).

Run locally:  `dart run bin/server.dart`  (listens on `$PORT`, default 10000)
Health check: `GET /health`
