import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/socket_service.dart';
import '../../../core/providers.dart';
import '../../../core/storage/secure_store.dart';
import '../../auth/application/auth_controller.dart';

enum CallPhase { idle, incoming, outgoing, ended }

final callControllerProvider = ChangeNotifierProvider((ref) => CallController(
      ref.watch(socketServiceProvider),
      ref.watch(apiClientProvider),
      ref.watch(authControllerProvider.select((s) => s.user?.id)),
      store: ref.read(secureStoreProvider),
    ));

class CallController extends ChangeNotifier {
  CallController(this.socket, this.api, this.user, {SecureStore? store}) {
    if (user == null || !AppConfig.enableCalls) return;
    if (store != null) {
      _notices.setMethodCallHandler((call) async {
        if (call.method == 'incoming') await _consumeNotice();
      });
      unawaited(_registerPush(store));
      if (socket.isConnected) unawaited(_consumeNotice());
    }
    _events = socket.events
        .where((e) => e['event'].toString().startsWith('call:'))
        .listen((e) {
      _handle(e['event'] as String, e['data'] as Map);
    });
    _network = socket.connection.listen((up) {
      if (up && store != null) unawaited(_consumeNotice());
      if (!up && phase == CallPhase.outgoing) finish('Connection lost', false);
    });
  }
  static const _notices = MethodChannel('studysync/callNotice');
  bool _disposed = false;
  Future<void> _registerPush(SecureStore store) async {
    try {
      final token = await _notices.invokeMethod<String>('token');
      if (token == null ||
          _disposed ||
          !(await Permission.notification.request()).isGranted) {
        return;
      }
      final device = await store.deviceId();
      if (!_disposed) {
        await api.post('/devices/push-token',
            body: {'deviceId': device, 'fcmToken': token});
      }
    } catch (_) {/* In-app alarms does not require FCM. */}
  }

  Future<void> _consumeNotice() async {
    if (!socket.isConnected || _disposed) return;
    try {
      final pending = await _notices.invokeMapMethod<String, String>('pending');
      final id = pending?['callId'];
      if (id == null || _disposed) return;
      final info = (await api.get('/calls/$id'))['call'] as Map;
      if (_disposed ||
          info['calleeId'] != user ||
          info['status'] != 'ringing' ||
          info['ringSeconds'] <= 0) {
        return;
      }
      if (pending?['action'] == 'dismiss') {
        if (_id == id && phase == CallPhase.incoming) {
          finish();
        } else {
          socket.emit('call:reject', {'callId': id});
        }
      } else if (phase == CallPhase.idle) {
        await _handle('call:invite', {
          'callId': id,
          'callerId': info['callerId'],
          'ringSeconds': info['ringSeconds']
        });
      }
    } catch (_) {/* A late notification can refer to an expired call. */}
  }

  void _notice(String method, Object value) {
    unawaited(_notices.invokeMethod<void>(method, value).catchError((_) {}));
  }

  final SocketService socket;
  final ApiClient api;
  final String? user;
  static const _alarm = MethodChannel('studysync/alarm');
  StreamSubscription<Map<String, dynamic>>? _events;
  StreamSubscription<bool>? _network;
  CallPhase phase = CallPhase.idle;
  bool get active => phase != CallPhase.idle && phase != CallPhase.ended;
  String name = '', reason = '';
  String? _id;
  int _generation = 0;
  Timer? _timeout;
  bool get sending => phase == CallPhase.outgoing && _id == null;

  void _set(CallPhase next) {
    phase = next;
    notifyListeners();
  }

  void _limit(int seconds, String message) {
    _timeout?.cancel();
    _timeout = Timer(Duration(seconds: seconds), () => finish(message));
  }

  Future<void> _ring(int generation) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (generation == _generation && phase == CallPhase.incoming) {
        await _alarm.invokeMethod<void>(
            'play', {'uri': prefs.getString('alarm_tone_uri'), 'callId': _id});
      }
    } catch (_) {
      /* Sound is optional on platforms without the alarm channel. */
    }
  }

  void _silence() {
    unawaited(_alarm.invokeMethod<void>('stop').catchError((_) {}));
  }

  Future<void> start(String partner) async {
    if (phase != CallPhase.idle || user == null || !AppConfig.enableCalls) {
      return;
    }
    reason = '';
    name = partner;
    _set(CallPhase.outgoing);
    final generation = _generation;
    final ack = await socket.emitAck('call:invite', <String, dynamic>{});
    if (generation != _generation || _disposed) {
      if (ack['ok'] == true && socket.isConnected) {
        socket.emit('call:cancel', {'callId': ack['callId']});
      }
      return;
    }
    if (ack['ok'] != true || ack['callId'] is! String) {
      finish('Could not send alarm', false);
      return;
    }
    _id = ack['callId'] as String;
    _limit((ack['ringSeconds'] as int? ?? 45).clamp(1, 45), 'Alarm expired');
    notifyListeners();
  }

  Future<void> _handle(String event, Map data) async {
    final id = data['callId'];
    if (id is! String) return;
    if (event == 'call:invite') {
      if (data['callerId'] == user) return;
      if (phase != CallPhase.idle) {
        if (_id != id) socket.emit('call:reject', {'callId': id});
        return;
      }
      reason = '';
      _id = id;
      name = data['callerName'] as String? ?? 'Study partner';
      _set(CallPhase.incoming);
      _notice('lockScreen', true);
      _notice('background', id);
      _limit((data['ringSeconds'] as int? ?? 45).clamp(1, 45), 'Alarm expired');
      unawaited(_ring(_generation));
      return;
    }
    if (id != _id || !active) return;
    if (event == 'call:reject') {
      finish(
          phase == CallPhase.outgoing
              ? 'Partner dismissed the alarm'
              : 'Dismissed',
          false);
    } else if (event == 'call:cancel') {
      finish('Alarm cancelled', false);
    } else if (event == 'call:end') {
      finish('Alarm expired', false);
    }
  }

  void finish([String? message, bool signal = true]) {
    if (!active) return;
    final incoming = phase == CallPhase.incoming;
    if (signal && _id != null && socket.isConnected) {
      socket.emit(incoming ? 'call:reject' : 'call:cancel', {'callId': _id});
    }
    _reset();
    reason = message ?? (incoming ? 'Dismissed' : 'Alarm cancelled');
    _set(CallPhase.ended);
    _timeout =
        Timer(const Duration(milliseconds: 1600), () => _set(CallPhase.idle));
  }

  void _reset() {
    _generation++;
    _timeout?.cancel();
    if (_id != null) _notice('cancel', _id!);
    if (phase == CallPhase.incoming) {
      _notice('lockScreen', false);
      _silence();
    }
    _id = null;
  }

  @override
  void dispose() {
    _disposed = true;
    if (user != null) _notices.setMethodCallHandler(null);
    _events?.cancel();
    _network?.cancel();
    _reset();
    super.dispose();
  }
}
