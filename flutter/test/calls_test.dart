import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studysync/core/network/api_client.dart';
import 'package:studysync/core/network/socket_service.dart';
import 'package:studysync/features/calls/application/call_controller.dart';
import 'package:studysync/features/calls/presentation/in_call_screen.dart';

class _Api extends Fake implements ApiClient {}

class _Socket extends Fake implements SocketService {
  final messages = StreamController<Map<String, dynamic>>.broadcast();
  final sent = <String>[];
  @override
  Stream<Map<String, dynamic>> get events => messages.stream;
  @override
  Stream<bool> get connection => const Stream.empty();
  @override
  bool get isConnected => true;
  @override
  void emit(String event, [Object? data]) => sent.add(event);
  void receive(String event, String id) => messages.add({
        'event': event,
        'data': {'callerId': 'other', 'callerName': 'Alex', 'callId': id}
      });
}

void main() {
  testWidgets('incoming calls ignore unrelated hangups, decline and time out',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final socket = _Socket();
    final call = CallController(socket, _Api(), 'me');
    await tester.pumpWidget(ProviderScope(
        overrides: [
          callControllerProvider.overrideWith((ref) => call),
        ],
        child: MaterialApp(
            builder: (context, child) => CallOverlay(child: child!),
            home: const Scaffold())));
    socket.receive('call:invite', '1');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 420));
    expect(find.text('Dismiss'), findsOneWidget);
    expect(find.text('Alex'), findsOneWidget);
    socket.receive('call:end', '2');
    await tester.pump();
    expect(call.phase, CallPhase.incoming);
    await tester.tap(find.byIcon(Icons.call_end));
    await tester.pump();
    expect(socket.sent, ['call:reject']);
    await tester.pump(const Duration(seconds: 2));
    expect(call.phase, CallPhase.idle);
    socket.receive('call:invite', '3');
    await tester.pump();
    await tester.pump(const Duration(seconds: 46));
    expect(call.reason, 'Missed call');
    await tester.pump(const Duration(seconds: 2));
    expect(call.phase, CallPhase.idle);
    await tester.pumpWidget(const SizedBox());
    await socket.messages.close();
  });
}
