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
  @override
  Future<Map<String, dynamic>> emitAck(String event, [Object? data]) async {
    sent.add(event);
    return {'ok': true, 'callId': 'out', 'ringSeconds': 45};
  }

  void receive(String event, String id) => messages.add({
        'event': event,
        'data': {'callerId': 'other', 'callerName': 'Alex', 'callId': id}
      });
}

void main() {
  testWidgets('sender only sends an alarm and receives dismissal or cancels',
      (tester) async {
    final socket = _Socket();
    final alarm = CallController(socket, _Api(), 'me');
    await alarm.start('Alex');
    expect(socket.sent, ['call:invite']);
    expect(alarm.phase, CallPhase.outgoing);
    socket.receive('call:reject', 'out');
    await tester.pump();
    expect(alarm.reason, 'Partner dismissed the alarm');
    await tester.pump(const Duration(seconds: 2));
    await alarm.start('Alex');
    alarm.finish();
    expect(socket.sent, ['call:invite', 'call:invite', 'call:cancel']);
    alarm.dispose();
    await socket.messages.close();
  });

  testWidgets('outgoing alarm shows local time without the partner identity',
      (tester) async {
    final socket = _Socket();
    final call = CallController(socket, _Api(), 'me');
    await tester.pumpWidget(ProviderScope(
      overrides: [callControllerProvider.overrideWith((ref) => call)],
      child: MaterialApp(
        builder: (context, child) => CallOverlay(child: child!),
        home: const Scaffold(),
      ),
    ));
    await call.start('Alex');
    await tester.pump();
    expect(find.text('Alex'), findsNothing);
    expect(find.text('A'), findsNothing);
    final context = tester.element(find.text('Cancel alarm'));
    expect(find.text(TimeOfDay.now().format(context)), findsOneWidget);
    await tester.tap(find.text('Cancel alarm'));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpWidget(const SizedBox());
    await socket.messages.close();
  });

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
    expect(find.text('Alex'), findsNothing);
    expect(
        find.text(TimeOfDay.now().format(tester.element(find.text('Dismiss')))),
        findsOneWidget);
    expect(find.text('Answer'), findsNothing);
    socket.receive('call:end', '2');
    await tester.pump();
    expect(call.phase, CallPhase.incoming);
    await tester.tap(find.text('Dismiss'));
    await tester.pump();
    expect(socket.sent, ['call:reject']);
    await tester.pump(const Duration(seconds: 2));
    expect(call.phase, CallPhase.idle);
    socket.receive('call:invite', '3');
    await tester.pump();
    await tester.pump(const Duration(seconds: 46));
    expect(call.reason, 'Alarm expired');
    await tester.pump(const Duration(seconds: 2));
    expect(call.phase, CallPhase.idle);
    await tester.pumpWidget(const SizedBox());
    await socket.messages.close();
  });
}
