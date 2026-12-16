import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studysync/core/theme/app_theme.dart';
import 'package:studysync/features/chat/application/chat_controller.dart';
import 'package:studysync/features/chat/data/chat_repository.dart';
import 'package:studysync/features/chat/presentation/chat_screen.dart';

class _Repository extends Fake implements ChatRepository {}

class _Chat extends ChatController {
  _Chat(Ref ref) : super(_Repository(), ref) {
    state = ChatState(
        loading: false,
        conversationId: 'pair',
        partnerName: 'Study partner',
        messages: [
          ChatMessage(
              id: 'a',
              clientId: 'a1',
              senderId: 'other',
              createdAt: DateTime.now(),
              plaintext: 'Chapter 2?'),
          ChatMessage(
              id: 'b',
              clientId: 'b1',
              senderId: 'me',
              createdAt: DateTime.now(),
              plaintext: 'Yes',
              replyToId: 'a',
              failed: true)
        ]);
  }
  @override
  bool isMine(ChatMessage message) => message.senderId == 'me';
  @override
  void onTypingChanged() {}
  String? sent;
  @override
  Future<void> send(String text) async {
    sent = text;
  }
}

void main() {
  for (final theme in [AppTheme.light(), AppTheme.dark()]) {
    testWidgets('chat ${theme.brightness} renders replies, retry and composer',
        (tester) async {
      tester.view.physicalSize = const Size(320, 560);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late _Chat chat;
      await tester.pumpWidget(ProviderScope(overrides: [
        chatControllerProvider.overrideWith((ref) => chat = _Chat(ref)),
      ], child: MaterialApp(theme: theme, home: const ChatScreen())));
      await tester.pumpAndSettle();
      expect(find.text('Chapter 2?'), findsNWidgets(2));
      expect(find.text('Not sent · Retry'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Ready');
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(chat.sent, 'Ready');
      expect(find.text('Ready'), findsNothing);
    });
  }
}
