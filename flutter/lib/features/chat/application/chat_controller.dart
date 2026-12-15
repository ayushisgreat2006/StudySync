import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/providers.dart';
import '../../pair/data/pair_repository.dart';
import '../data/chat_repository.dart';

class ChatState {
  const ChatState({
    this.loading = true,
    this.messages = const <ChatMessage>[],
    this.conversationId = '',
    this.partnerName = '',
    this.partnerId = '',
    this.error,
    this.locked = false,
    this.typing = false,
    this.replyTo,
  });

  final bool loading;
  final List<ChatMessage> messages;
  final String conversationId;
  final String partnerName;
  final String partnerId;
  final String? error;
  final bool locked;
  final bool typing;
  final ChatMessage? replyTo;

  ChatState copyWith({
    bool? loading,
    List<ChatMessage>? messages,
    String? conversationId,
    String? partnerName,
    String? partnerId,
    String? error,
    bool? locked,
    bool? typing,
    ChatMessage? replyTo,
    bool clearReply = false,
    bool clearError = false,
  }) {
    return ChatState(
      loading: loading ?? this.loading,
      messages: messages ?? this.messages,
      conversationId: conversationId ?? this.conversationId,
      partnerName: partnerName ?? this.partnerName,
      partnerId: partnerId ?? this.partnerId,
      error: clearError ? null : (error ?? this.error),
      locked: locked ?? this.locked,
      typing: typing ?? this.typing,
      replyTo: clearReply ? null : (replyTo ?? this.replyTo),
    );
  }
}

final StateNotifierProvider<ChatController, ChatState> chatControllerProvider =
    StateNotifierProvider<ChatController, ChatState>((Ref ref) {
  final ChatController controller = ChatController(ref.watch(chatRepositoryProvider), ref);
  controller.init();
  return controller;
});

class ChatController extends StateNotifier<ChatState> {
  ChatController(this._repo, this._ref) : super(const ChatState());

  final ChatRepository _repo;
  final Ref _ref;
  final Uuid _uuid = const Uuid();
  String _myUserId = '';
  StreamSubscription<Map<String, dynamic>>? _sub;
  Timer? _typingTimer;

  Future<void> init() async {
    _myUserId = await _ref.read(secureStoreProvider).userId() ?? '';
    _sub = _ref.read(socketServiceProvider).events.listen((Map<String, dynamic> message) async {
      final String event = message['event'] as String? ?? '';
      switch (event) {
        case 'chat:new':
          await _reload();
          break;
        case 'chat:deleted':
          final String id = (message['data'] as Map)['messageId'] as String? ?? '';
          state = state.copyWith(
            messages: state.messages
                .map((ChatMessage m) => m.id == id ? m.copyWith(deleted: true, plaintext: null) : m)
                .toList(),
          );
          break;
        case 'chat:reaction':
          final Map<String, dynamic> data = message['data'] as Map<String, dynamic>;
          final String id = data['messageId'] as String? ?? '';
          final List<dynamic> rows = (data['reactions'] as List<dynamic>?) ?? <dynamic>[];
          state = state.copyWith(
            messages: state.messages.map((ChatMessage m) {
              if (m.id != id) return m;
              final Map<String, List<String>> grouped = <String, List<String>>{};
              for (final dynamic row in rows) {
                final Map<String, dynamic> r = Map<String, dynamic>.from(row as Map);
                grouped.putIfAbsent(r['emoji'] as String, () => <String>[]).add(r['userId'] as String);
              }
              return m.copyWith(reactions: grouped);
            }).toList(),
          );
          break;
        case 'chat:typing':
          final Map<String, dynamic> data = message['data'] as Map<String, dynamic>;
          if (data['userId'] != _myUserId) {
            state = state.copyWith(typing: data['isTyping'] as bool? ?? false);
          }
          break;
        case 'timer:sync':
          break;
        default:
          break;
      }
    });
    await _reload();
    if (state.messages.isNotEmpty) {
      final List<String> unread = state.messages
          .where((ChatMessage m) => m.senderId != _myUserId && !m.readBy.contains(_myUserId))
          .map((ChatMessage m) => m.id)
          .toList();
      if (unread.isNotEmpty) {
        await _repo.markRead(state.conversationId, unread).catchError((Object _) {});
      }
    }
  }

  Future<void> _reload() async {
    try {
      final PairState pair = await _repo.pair();
      if (!pair.lock.unlocked) {
        state = state.copyWith(loading: false, locked: true, error: 'Study more to unlock chat');
        return;
      }
      final ({String conversationId, List<ChatMessage> messages}) history = await _repo.history();
      state = state.copyWith(
        loading: false,
        locked: false,
        conversationId: history.conversationId,
        messages: history.messages,
        partnerName: pair.partner?.displayName ?? 'Partner',
        partnerId: pair.partner?.id ?? '',
        clearError: true,
      );
    } catch (e) {
      state = state.copyWith(loading: false, error: '$e');
    }
  }

  void setReply(ChatMessage? message) {
    state = message == null ? state.copyWith(clearReply: true) : state.copyWith(replyTo: message);
  }

  Future<void> send(String text) async {
    final String body = text.trim();
    if (body.isEmpty || state.conversationId.isEmpty) return;
    final String clientId = _uuid.v4();
    final ChatMessage optimistic = ChatMessage(
      id: clientId,
      senderId: _myUserId,
      clientId: clientId,
      createdAt: DateTime.now(),
      plaintext: body,
      pending: true,
      replyToId: state.replyTo?.id,
    );
    state = state.copyWith(
      messages: <ChatMessage>[...state.messages, optimistic],
      clearReply: true,
    );

    try {
      final List<String> devices = await _repo.deviceIdsOf(state.partnerId);
      await _repo.send(
        conversationId: state.conversationId,
        clientId: clientId,
        text: body,
        deviceIds: devices,
        replyToId: state.replyTo?.id,
      );
      state = state.copyWith(
        messages: state.messages
            .map((ChatMessage m) => m.clientId == clientId ? m.copyWith(pending: false) : m)
            .toList(),
      );
      await _reload();
    } catch (e) {
      state = state.copyWith(
        messages: state.messages
            .map((ChatMessage m) => m.clientId == clientId ? m.copyWith(pending: false, failed: true) : m)
            .toList(),
        error: '$e',
      );
    }
  }

  Future<void> deleteForEveryone(ChatMessage message) async {
    if (message.id == message.clientId) return;
    await _repo.deleteForEveryone(message.id);
    state = state.copyWith(
      messages: state.messages
          .map((ChatMessage m) => m.id == message.id ? m.copyWith(deleted: true, plaintext: null) : m)
          .toList(),
    );
  }

  Future<void> react(ChatMessage message, String emoji) async {
    if (message.id == message.clientId) return;
    await _repo.react(message.id, emoji);
  }

  Future<void> pinMessage(ChatMessage message) async {
    if (message.id == message.clientId) return;
    await _repo.pin(message.id, true);
  }

  void onTypingChanged() {
    if (state.conversationId.isEmpty) return;
    _repo.typing(state.conversationId, true);
    _typingTimer?.cancel();
    _typingTimer = Timer(const Duration(seconds: 2), () {
      _repo.typing(state.conversationId, false);
    });
  }

  bool isMine(ChatMessage message) => message.senderId == _myUserId;

  @override
  void dispose() {
    _sub?.cancel();
    _typingTimer?.cancel();
    super.dispose();
  }
}
