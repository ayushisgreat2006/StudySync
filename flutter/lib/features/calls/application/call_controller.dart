import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/socket_service.dart';
import '../../../core/providers.dart';
import '../../../core/storage/secure_store.dart';
import '../../auth/application/auth_controller.dart';

enum CallPhase { idle, incoming, outgoing, connecting, connected, ended }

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
      if (!up && active) finish('Connection lost', false);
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
    } catch (_) {/* In-app calling does not require FCM. */}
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
  bool muted = false, speaker = false;
  DateTime? since;
  int _generation = 0;
  Timer? _timeout;
  RTCPeerConnection? _peer;
  MediaStream? _local;
  bool _remoteSet = false;
  final _early = <RTCIceCandidate>[];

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
            'play', {'uri': prefs.getString('alarm_tone_uri')});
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
    if (!await _prepare(generation)) return;
    final ack = await socket.emitAck('call:invite', {'video': false});
    if (generation != _generation) {
      if (ack['ok'] == true) {
        socket.emit('call:cancel', {'callId': ack['callId']});
      }
      return;
    }
    if (ack['ok'] != true) {
      finish('Unable to reach partner');
      return;
    }
    _id = ack['callId'] as String;
    _limit(45, 'No answer');
  }

  Future<void> accept() async {
    if (phase != CallPhase.incoming) return;
    _silence();
    _notice('cancel', _id!);
    _set(CallPhase.connecting);
    final generation = _generation;
    if (!await _prepare(generation)) return;
    final ack = await socket.emitAck('call:accept', {'callId': _id});
    if (generation != _generation) return;
    if (ack['ok'] != true) {
      finish('Call unavailable', false);
      return;
    }
    if (phase == CallPhase.connecting) _limit(25, 'Could not connect');
  }

  Future<bool> _prepare(int generation) async {
    try {
      final permission = await Permission.microphone.request();
      if (generation != _generation) return false;
      if (!permission.isGranted) {
        finish('Microphone access required');
        return false;
      }
      final config = await api.get('/calls/ice-servers');
      if (generation != _generation) return false;
      final stream = await navigator.mediaDevices
          .getUserMedia({'audio': true, 'video': false});
      if (generation != _generation) {
        await _release(stream, null);
        return false;
      }
      _local = stream;
      final pc =
          await createPeerConnection({'iceServers': config['iceServers']});
      if (generation != _generation) {
        await pc.dispose();
        return false;
      }
      _peer = pc;
      pc.onIceCandidate = (ice) {
        if (generation == _generation && ice.candidate != null) {
          socket.emit('call:ice', {'callId': _id, 'ice': ice.toMap()});
        }
      };
      pc.onConnectionState = (status) {
        if (generation != _generation) return;
        switch (status) {
          case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
            _timeout?.cancel();
            since ??= DateTime.now();
            _set(CallPhase.connected);
            break;
          case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
            _set(CallPhase.connecting);
            _limit(10, 'Connection lost');
            break;
          case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
            finish('Could not connect');
            break;
          default:
            break;
        }
      };
      for (final track in stream.getAudioTracks()) {
        await pc.addTrack(track, stream);
      }
      return generation == _generation;
    } catch (_) {
      if (generation == _generation) finish('Audio setup failed');
      return false;
    }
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
      _limit((data['ringSeconds'] as int? ?? 45).clamp(1, 45), 'Missed call');
      unawaited(_ring(_generation));
      return;
    }
    if (id != _id || !active) return;
    if (['call:cancel', 'call:reject', 'call:end'].contains(event)) {
      finish(event == 'call:reject' ? 'Call declined' : 'Call ended', false);
      return;
    }
    if (event == 'call:accept' && data['by'] == user) {
      finish('Answered on another device', false);
      return;
    }
    final pc = _peer;
    if (pc == null) return;
    try {
      if (event == 'call:accept' && phase == CallPhase.outgoing) {
        _set(CallPhase.connecting);
        _limit(25, 'Could not connect');
        await _describe(pc, id, await pc.createOffer());
      } else if (event == 'call:ice') {
        final ice = data['ice'] as Map;
        final candidate = RTCIceCandidate(
            ice['candidate'], ice['sdpMid'], ice['sdpMLineIndex']);
        if (_remoteSet) {
          await pc.addCandidate(candidate);
        } else {
          _early.add(candidate);
        }
      } else if (event == 'call:offer' || event == 'call:answer') {
        await pc.setRemoteDescription(
            RTCSessionDescription(data['sdp'], event.split(':').last));
        if (pc != _peer) return;
        _remoteSet = true;
        final queued = _early.toList();
        _early.clear();
        for (final ice in queued) {
          await pc.addCandidate(ice);
        }
        if (event == 'call:offer') {
          await _describe(pc, id, await pc.createAnswer());
        }
      }
    } catch (_) {
      if (pc == _peer) finish('Connection failed');
    }
  }

  Future<void> _describe(RTCPeerConnection pc, String id,
      RTCSessionDescription description) async {
    await pc.setLocalDescription(description);
    if (pc == _peer) {
      socket.emit(
          'call:${description.type}', {'callId': id, 'sdp': description.sdp});
    }
  }

  void toggleMute() {
    muted = !muted;
    for (final track in _local!.getAudioTracks()) {
      track.enabled = !muted;
    }
    notifyListeners();
  }

  Future<void> toggleSpeaker() async {
    final generation = _generation;
    final next = !speaker;
    try {
      await Helper.setSpeakerphoneOn(next);
    } catch (_) {
      if (generation == _generation) {
        reason = 'Unable to change speaker';
        notifyListeners();
      }
      return;
    }
    reason = '';
    if (generation != _generation) return;
    speaker = next;
    notifyListeners();
  }

  void finish([String message = 'Call ended', bool signal = true]) {
    if (!active) return;
    if (signal && _id != null && socket.isConnected) {
      final action = phase == CallPhase.incoming
          ? 'reject'
          : phase == CallPhase.outgoing
              ? 'cancel'
              : 'end';
      socket.emit('call:$action', {'callId': _id});
    }
    _reset();
    reason = message;
    _set(CallPhase.ended);
    _timeout =
        Timer(const Duration(milliseconds: 1600), () => _set(CallPhase.idle));
  }

  Future<void> _release(MediaStream? stream, RTCPeerConnection? pc) async {
    for (final track in stream?.getTracks() ?? <MediaStreamTrack>[]) {
      await track.stop();
    }
    await stream?.dispose();
    await pc?.close();
    await pc?.dispose();
  }

  void _reset() {
    if (_id != null) _notice('cancel', _id!);
    if (active) _notice('lockScreen', false);
    _generation++;
    _timeout?.cancel();
    if (phase == CallPhase.incoming) _silence();
    if (speaker) unawaited(Helper.setSpeakerphoneOn(false));
    unawaited(_release(_local, _peer));
    _local = null;
    _peer = null;
    _early.clear();
    _remoteSet = muted = speaker = false;
    since = null;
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
