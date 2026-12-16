import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/providers.dart';
import '../../../core/network/api_client.dart';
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

final chatControllerProvider =
    StateNotifierProvider.autoDispose<ChatController, ChatState>((ref) {
  final ChatController controller =
      ChatController(ref.watch(chatRepositoryProvider), ref);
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

  Timer? _refreshTimer;
  bool _busy = false;
  bool _again = false;
  StreamSubscription<bool>? _connection;

  Future<void> init() async {
    final store = _ref.read(secureStoreProvider);
    try {
      if (!await store.isChatUnlocked() || await store.isDecoyMode()) {
        if (mounted) state = const ChatState(loading: false, locked: true);
        return;
      }
      _myUserId = await store.userId() ?? '';
    } catch (_) {
      if (mounted)
        state = const ChatState(
            loading: false,
            error:
                'Secure storage is unavailable. Unlock the phone and retry.');
      return;
    }
    if (!mounted) return;
    _connection = _ref
        .read(socketServiceProvider)
        .connection
        .where((up) => up)
        .listen((_) {
      _reload(full: true);
    });
    _sub = _ref
        .read(socketServiceProvider)
        .events
        .listen((Map<String, dynamic> message) async {
      final String event = message['event'] as String? ?? '';
      final data = message['data'] as Map;
      if (data['conversationId'] != null &&
          state.conversationId.isNotEmpty &&
          data['conversationId'] != state.conversationId) {
        return;
      }
      switch (event) {
        case 'chat:new':
          if (data['senderId'] == _myUserId &&
              state.messages.any((m) => m.clientId == data['clientId'])) {
            return;
          }
          if (_refreshTimer?.isActive != true) {
            _refreshTimer = Timer(const Duration(milliseconds: 90), _reload);
          }
          break;
        case 'chat:read':
          final ids = (data['messageIds'] as List).toSet();
          final user = data['userId'] as String;
          state = state.copyWith(messages: [
            for (final m in state.messages)
              if (ids.contains(m.id) && !m.readBy.contains(user))
                m.copyWith(readBy: [...m.readBy, user])
              else
                m
          ]);
          break;
        case 'chat:deleted':
          final String id =
              (message['data'] as Map)['messageId'] as String? ?? '';
          state = state.copyWith(
            messages: state.messages
                .map((ChatMessage m) =>
                    m.id == id ? m.copyWith(deleted: true, plaintext: null) : m)
                .toList(),
          );
          break;
        case 'chat:reaction':
          final Map<String, dynamic> data =
              message['data'] as Map<String, dynamic>;
          final String id = data['messageId'] as String? ?? '';
          final List<dynamic> rows =
              (data['reactions'] as List<dynamic>?) ?? <dynamic>[];
          state = state.copyWith(
            messages: state.messages.map((ChatMessage m) {
              if (m.id != id) return m;
              final Map<String, List<String>> grouped =
                  <String, List<String>>{};
              for (final dynamic row in rows) {
                final Map<String, dynamic> r =
                    Map<String, dynamic>.from(row as Map);
                grouped
                    .putIfAbsent(r['emoji'] as String, () => <String>[])
                    .add(r['userId'] as String);
              }
              return m.copyWith(reactions: grouped);
            }).toList(),
          );
          break;
        case 'chat:typing':
          final Map<String, dynamic> data =
              message['data'] as Map<String, dynamic>;
          if (data['userId'] != _myUserId) {
            state = state.copyWith(typing: data['isTyping'] as bool? ?? false);
          }
          break;
        case 'pair:changed':
          await _reload(full: true);
          break;
        case 'stats:updated':
          if (state.locked) await _reload(full: true);
          break;
        case 'timer:sync':
          break;
        default:
          break;
      }
    });
    await _reload(full: true);
  }

  String? _cursor;
  bool _needFull = false;
  Future<void> _reload({bool full = false}) async {
    _needFull |= full;
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      final initial = state.conversationId.isEmpty;
      final reset = initial || _needFull;
      _needFull = false;
      PairState? pair;
      if (reset) {
        pair = await _repo.pair();
        if (!mounted) return;
        if (!pair.lock.unlocked || pair.partner == null) {
          state = const ChatState(loading: false, locked: true);
          return;
        }
        await _repo.prepare(_myUserId, pair.partner!.id);
        if (!mounted) return;
      }
      final history = await _repo.history(after: reset ? null : _cursor);
      if (!mounted) return;
      if (reset) _ref.read(socketServiceProvider).emit('chat:join');
      final fresh = history.messages;
      if (fresh.isNotEmpty) _cursor = fresh.last.id;
      final same = history.conversationId == state.conversationId;
      final merged =
          mergeMessages(same ? state.messages : [], fresh, reset: reset);
      state = state.copyWith(
          loading: false,
          locked: false,
          messages: merged,
          conversationId: history.conversationId,
          partnerName: pair?.partner?.displayName,
          partnerId: pair?.partner?.id,
          clearError: true);
      final unread = [
        for (final m in fresh)
          if (m.senderId != _myUserId && !m.readBy.contains(_myUserId)) m.id
      ];
      if (unread.isNotEmpty) {
        unawaited(_repo
            .markRead(state.conversationId, unread)
            .catchError((Object _) {}));
      }
    } catch (e) {
      if (mounted) _error(e);
    } finally {
      _busy = false;
      if (mounted && _again) {
        _again = false;
        unawaited(_reload());
      }
    }
  }

  void _error(Object e) {
    state = e is ApiException && e.isLocked
        ? const ChatState(loading: false, locked: true)
        : state.copyWith(
            loading: false, error: e is FormatException ? e.message : '$e');
  }

  void setReply(ChatMessage? message) {
    state = message == null
        ? state.copyWith(clearReply: true)
        : state.copyWith(replyTo: message);
  }

  Future<void> send(String text) => sendPayload(text, 'text');

  Future<void> sendPayload(String text, String kind) async {
    final String body = text.trim();
    if (body.isEmpty || state.conversationId.isEmpty) return;
    final String clientId = _uuid.v4();
    final ChatMessage optimistic = ChatMessage(
      id: clientId,
      senderId: _myUserId,
      clientId: clientId,
      createdAt: DateTime.now(),
      plaintext: body,
      kind: kind,
      pending: true,
      replyToId: state.replyTo?.id,
    );
    state = state.copyWith(
      messages: <ChatMessage>[...state.messages, optimistic],
      clearReply: true,
    );

    await _submit(optimistic);
  }

  Future<void> retry(ChatMessage message) async {
    if (!message.failed) return;
    state = state.copyWith(clearError: true, messages: [
      for (final m in state.messages)
        if (m == message) m.copyWith(pending: true, failed: false) else m
    ]);
    await _submit(message);
  }

  Future<void> _submit(ChatMessage item) async {
    final conversation = state.conversationId;
    try {
      final result = await _repo.send(
          conversationId: conversation,
          clientId: item.clientId,
          text: item.plaintext!,
          kind: item.kind,
          replyToId: item.replyToId);
      if (!mounted || state.conversationId != conversation) return;
      final id = result['message']['id'] as String;
      state = state.copyWith(messages: [
        for (final m in state.messages)
          if (m.clientId == item.clientId)
            m.copyWith(id: id, pending: false, failed: false)
          else
            m
      ], clearError: true);
    } catch (e) {
      if (!mounted || state.conversationId != conversation) return;
      state = state.copyWith(messages: [
        for (final m in state.messages)
          if (m.clientId == item.clientId && m.pending)
            m.copyWith(pending: false, failed: true)
          else
            m
      ]);
      _error(e);
    }
  }

  Future<void> deleteForEveryone(ChatMessage message) async {
    if (message.id == message.clientId) return;
    await _repo.deleteForEveryone(message.id);
    if (!mounted) return;
    state = state.copyWith(
      messages: state.messages
          .map((ChatMessage m) => m.id == message.id
              ? m.copyWith(deleted: true, plaintext: null)
              : m)
          .toList(),
    );
  }

  Future<void> react(ChatMessage message, String emoji) async {
    if (message.id == message.clientId) return;
    try {
      await _repo.react(message.id, emoji);
    } catch (e) {
      if (mounted) _error(e);
    }
  }

  Future<void> pinMessage(ChatMessage message) async {
    if (message.id == message.clientId) return;
    await _repo.pin(message.id, true);
  }

  void onTypingChanged() {
    if (state.conversationId.isEmpty) return;
    if (_typingTimer?.isActive != true) {
      _repo.typing(state.conversationId, true);
    }
    _typingTimer?.cancel();
    _typingTimer = Timer(const Duration(seconds: 2), () {
      _repo.typing(state.conversationId, false);
    });
  }

  bool isMine(ChatMessage message) => message.senderId == _myUserId;

  @override
  void dispose() {
    _connection?.cancel();
    _refreshTimer?.cancel();
    _sub?.cancel();
    _typingTimer?.cancel();
    super.dispose();
  }
}

List<ChatMessage> mergeMessages(
    List<ChatMessage> current, List<ChatMessage> incoming,
    {bool reset = false}) {
  final byId = {
    for (final m in current)
      if (!reset || m.pending || m.failed) m.clientId: m
  };
  for (final m in incoming) {
    byId[m.clientId] = m;
  }
  final rows = byId.values.toList()
    ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  return rows;
}
