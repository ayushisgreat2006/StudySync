import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:studysync/core/network/api_client.dart';
import 'package:studysync/core/providers.dart';
import 'package:studysync/features/stealth/presentation/quote_screen.dart';

class _Api extends Fake implements ApiClient {
  bool configured = false;
  bool offline = false;
  int created = 0;
  @override
  Future<Map<String, dynamic>> get(String path,
      {Map<String, dynamic>? query}) async {
    return {'configured': configured};
  }

  @override
  Future<Map<String, dynamic>> put(String path, {Object? body}) async {
    expect(path, '/auth/chat-password');
    created++;
    configured = true;
    return {'ok': true};
  }

  @override
  Future<Map<String, dynamic>> post(String path, {Object? body}) async {
    expect(path, '/auth/chat-password/verify');
    if (offline) throw ApiException(0, 'network_error', 'unreachable');
    if ((body as Map)['password'] != '4321') {
      throw ApiException(403, 'wrong_chat_password', 'Wrong password');
    }
    return {'mode': 'real'};
  }
}

void main() {
  for (final existing in [false, true]) {
    testWidgets(
        'chat entry handles setup and retries, existing password $existing',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final api = _Api()..configured = existing;
      final router = GoRouter(routes: [
        GoRoute(path: '/', builder: (_, __) => const QuoteScreen()),
        GoRoute(
            path: '/chat',
            builder: (_, __) => const Scaffold(body: Text('Chat route'))),
      ]);
      addTearDown(router.dispose);
      await tester.pumpWidget(ProviderScope(
          overrides: [apiClientProvider.overrideWithValue(api)],
          child: MaterialApp.router(routerConfig: router)));
      final quote = find.byKey(const ValueKey<String>('quote'));
      await tester.tap(quote);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(quote);
      await tester.pumpAndSettle();
      expect(find.text(existing ? 'Enter password' : 'Create chat password'),
          findsOneWidget);
      Future<void> submit(String value) async {
        await tester.enterText(find.byType(TextField), value);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
      }

      if (existing) {
        api.offline = true;
        await submit('4321');
        expect(find.text('Connection failed. Try again.'), findsOneWidget);
        api.offline = false;
        await submit('1111');
        expect(find.text('Chat route'), findsNothing);
        expect(find.text('Check your password and try again.'), findsOneWidget);
      }
      await submit('4321');
      expect(find.text('Chat route'), findsOneWidget);
      expect(api.created, existing ? 0 : 1);
    });
  }
}
