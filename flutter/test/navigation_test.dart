import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:studysync/core/widgets/app_shell.dart';

void main() {
  testWidgets(
      'swiping switches one tab, respects edges and preserves tab state',
      (tester) async {
    final router = GoRouter(routes: [
      StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => AppShell(navigationShell: shell),
          branches: [
            for (int i = 0; i < 5; i++)
              StatefulShellBranch(routes: [
                GoRoute(
                    path: i == 0 ? '/' : '/tab$i',
                    builder: (_, __) => Scaffold(
                        body: Column(
                            children: [Text('Page $i'), const TextField()])))
              ])
          ])
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'remember');
    Future<void> swipe(double dx) async {
      await tester.dragFrom(const Offset(300, 300), Offset(dx, 0));
      await tester.pumpAndSettle();
    }

    await swipe(150);
    expect(find.text('Page 0'), findsOneWidget);
    await swipe(-150);
    expect(find.text('Page 1'), findsOneWidget);
    await swipe(150);
    expect(find.text('remember'), findsOneWidget);
  });
}
