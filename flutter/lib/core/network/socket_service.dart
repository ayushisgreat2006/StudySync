import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import '../config/app_config.dart';
import '../storage/secure_store.dart';
import '../utils/time_utils.dart';

/// One socket for the whole app. Auto reconnect is mandatory because the
/// free Render instance sleeps.
class SocketService {
  SocketService(this._store);

  final SecureStore _store;
  final ServerClock clock = ServerClock();
  io.Socket? _socket;
  StreamSubscription<dynamic>? _connectSub;
  bool _connecting = false;

  final StreamController<Map<String, dynamic>> _events =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<bool> _connection = StreamController<bool>.broadcast();

  Stream<Map<String, dynamic>> get events => _events.stream;
  Stream<bool> get connection => _connection.stream;
  bool get isConnected => _socket?.connected ?? false;

  /// Handshake auth: access token + device id.
  Future<void> connect() async {
    if (_connecting || isConnected) return;
    _connecting = true;
    final String? token = await _store.accessToken();
    final String deviceId = await _store.deviceId();
    if (token == null || token.isEmpty) {
      _connecting = false;
      return;
    }

    final io.Socket socket = io.io(
      AppConfig.normalizedSocketUrl,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .disableAutoConnect()
          .enableReconnection()
          .setReconnectionAttempts(1 << 30)
          .setReconnectionDelay(1000)
          .setReconnectionDelayMax(15000)
          .setAuth({'token': token, 'deviceId': deviceId})
          .build(),
    );

    // Wait for the server to finish joining user and conversation rooms.
    socket.on('hello', (_) {
      _connection.add(true);
      // The server is the clock authority. Sync on every (re)connect.
      socket.emitWithAck('timer:sync', <String, dynamic>{},
          ack: (dynamic data) {
        if (data is Map) {
          final dynamic now = data['serverNow'];
          if (now is int) clock.sync(now);
          _events.add(
              {'event': 'timer:sync', 'data': Map<String, dynamic>.from(data)});
        }
      });
    });

    socket.onDisconnect((_) => _connection.add(false));
    socket.onConnectError(
        (dynamic err) => debugPrint('[socket] connect error: $err'));
    socket.onError((dynamic err) => debugPrint('[socket] error: $err'));

    for (final String event in <String>[
      'timer:started',
      'timer:stopped',
      'timer:paused',
      'timer:resumed',
      'stats:updated',
      'subject:changed',
      'task:changed',
      'exam:changed',
      'presence:updated',
      'pair:changed',
      'device:changed',
      'device:revoked',
      'chat:new',
      'chat:edited',
      'chat:deleted',
      'chat:reaction',
      'chat:read',
      'chat:delivered',
      'chat:typing',
      'chat:pinned',
      'call:invite',
      'call:accept',
      'call:reject',
      'call:cancel',
      'call:offer',
      'call:answer',
      'call:ice',
      'call:end',
    ]) {
      socket.on(event, (dynamic payload) {
        if (payload is Map && payload['serverNow'] is int) {
          clock.sync(payload['serverNow'] as int);
        }
        _events.add({
          'event': event,
          'data': payload is Map
              ? Map<String, dynamic>.from(payload)
              : <String, dynamic>{'payload': payload},
        });
      });
    }

    _connectSub = _connection.stream.listen((bool up) {
      if (!up) debugPrint('[socket] disconnected, reconnecting');
    });

    _socket = socket;
    socket.connect();
    _connecting = false;
  }

  void emit(String event, [Object? data]) {
    _socket?.emit(event, data ?? <String, dynamic>{});
  }

  Future<Map<String, dynamic>> emitAck(String event, [Object? data]) {
    final Completer<Map<String, dynamic>> done =
        Completer<Map<String, dynamic>>();
    final io.Socket? socket = _socket;
    if (socket == null || !socket.connected) {
      return Future<Map<String, dynamic>>.value(<String, dynamic>{
        'ok': false,
        'error': {'message': 'Offline'}
      });
    }
    socket.emitWithAck(event, data ?? <String, dynamic>{},
        ack: (dynamic payload) {
      if (!done.isCompleted) {
        done.complete(payload is Map
            ? Map<String, dynamic>.from(payload)
            : <String, dynamic>{'ok': false});
      }
    });
    return done.future.timeout(const Duration(seconds: 8),
        onTimeout: () => <String, dynamic>{'ok': false});
  }

  Future<void> disconnect() async {
    await _connectSub?.cancel();
    _socket?.dispose();
    _socket = null;
  }
}
