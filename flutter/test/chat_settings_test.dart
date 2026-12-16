import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studysync/core/network/api_client.dart';
import 'package:studysync/core/providers.dart';
import 'package:studysync/features/calls/presentation/alarm_settings_screen.dart';
import 'package:studysync/features/chat/presentation/password_dialog.dart';

class _Api extends Fake implements ApiClient {
  int requests = 0;
  @override
  Future<Map<String, dynamic>> patch(String path, {Object? body}) async {
    expect(path, '/auth/chat-password');
    expect(body, {'current': 'old-pass', 'password': 'new-pass'});
    requests++;
    return {'ok': true};
  }
}

void main() {
  testWidgets(
      'change chat password requires confirmation and targets only the chat endpoint',
      (tester) async {
    final api = _Api();
    await tester.pumpWidget(ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(api)],
        child: MaterialApp(
            home: Scaffold(
                body: Consumer(
                    builder: (context, ref, _) => TextButton(
                        onPressed: () => changeChatPassword(context, ref),
                        child: const Text('Change')))))));
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'old-pass');
    await tester.enterText(fields.at(1), 'new-pass');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(api.requests, 0);
    await tester.enterText(fields.at(2), 'new-pass');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(api.requests, 1);
    expect(find.text('Chat password updated'), findsOneWidget);
  });

  testWidgets('alarm label persists on this phone', (tester) async {
    SharedPreferences.setMockInitialValues({});
    const alarm = MethodChannel('studysync/alarm');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(alarm, (call) async => <dynamic>[]);
    addTearDown(() => messenger.setMockMethodCallHandler(alarm, null));
    await tester.pumpWidget(const MaterialApp(home: AlarmSettingsScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alarm name'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Morning study');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Morning study'), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getString('alarm_name'),
        'Morning study');
  });
}
