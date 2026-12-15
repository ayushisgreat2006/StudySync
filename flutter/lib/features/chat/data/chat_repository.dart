import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../../pair/data/pair_repository.dart';
import 'chat_crypto.dart';

class ChatMessage {
  ChatMessage({
    required this.id,
    required this.senderId,
    required this.clientId,
    required this.createdAt,
    this.plaintext,
    this.reactions = const <String, List<String>>{},
    this.deleted = false,
    this.readBy = const <String>[],
    this.replyToId,
    this.pending = false,
    this.failed = false,
    this.kind = 'text',
  });

  final String id;
  final String senderId;
  final String clientId;
  final DateTime createdAt;
  final String? plaintext;
  final Map<String, List<String>> reactions;
  final bool deleted;
  final List<String> readBy;
  final String? replyToId;
  final bool pending;
  final bool failed;
  final String kind;

  ChatMessage copyWith({
    String? plaintext,
    Map<String, List<String>>? reactions,
    bool? deleted,
    List<String>? readBy,
    bool? pending,
    bool? failed,
    String? id,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      senderId: senderId,
      clientId: clientId,
      createdAt: createdAt,
      plaintext: plaintext ?? this.plaintext,
      reactions: reactions ?? this.reactions,
      deleted: deleted ?? this.deleted,
      readBy: readBy ?? this.readBy,
      replyToId: replyToId,
      pending: pending ?? this.pending,
      failed: failed ?? this.failed,
      kind: kind,
    );
  }
}

class ChatRepository {
  ChatRepository(this._api, this._crypto, this._socket);

  final ApiClient _api;
  final ChatCrypto _crypto;
  final dynamic _socket;

  Future<ChatLock> lock() async {
    final Map<String, dynamic> res = await _api.get('/chat/lock');
    return ChatLock.fromJson(res);
  }

  Future<PairState> pair() async {
    final Map<String, dynamic> res = await _api.get('/pairs/me');
    final Map<String, dynamic> lockJson = Map<String, dynamic>.from(res['lock'] as Map);
    final dynamic pair = res['pair'];
    return PairState(
      paired: pair != null,
      lock: ChatLock.fromJson(lockJson),
      partner: pair == null || (pair as Map)['partner'] == null
          ? null
          : Partner.fromJson(Map<String, dynamic>.from(pair['partner'] as Map)),
    );
  }

  /// One ciphertext per receiving device. The server never reads it.
  Future<List<Map<String, dynamic>>> envelopesFor({
    required String conversationId,
    required Map<String, dynamic> plaintext,
    required List<String> deviceIds,
  }) async {
    final SealedPayload sealed = await _crypto.seal(conversationId: conversationId, plaintext: plaintext);
    return deviceIds.map((String id) => sealed.toEnvelope(id)).toList();
  }

  Future<List<String>> deviceIdsOf(String userId) async {
    final Map<String, dynamic> res = await _api.get('/keys/bundles/$userId');
    final List<dynamic> rows = (res['devices'] as List<dynamic>?) ?? <dynamic>[];
    return rows.map((dynamic e) => (e as Map)['deviceId'] as String).toList();
  }

  Future<({String conversationId, List<ChatMessage> messages})> history({String? before}) async {
    final Map<String, dynamic> res = await _api.get(
      '/chat/messages',
      query: <String, dynamic>{'limit': 40, if (before != null) 'before': before},
    );
    final String conversationId = res['conversationId'] as String? ?? '';
    final List<dynamic> rows = (res['messages'] as List<dynamic>?) ?? <dynamic>[];
    final List<ChatMessage> messages = <ChatMessage>[];
    for (final dynamic row in rows) {
      final Map<String, dynamic> json = Map<String, dynamic>.from(row as Map);
      String? plain;
      final dynamic envelope = json['envelope'];
      final bool deleted = json['deletedAt'] != null;
      if (!deleted && envelope is Map) {
        try {
          final Map<String, dynamic> opened = await _crypto.open(
            conversationId: conversationId,
            ciphertext: envelope['ciphertext'] as String,
            iv: envelope['iv'] as String,
          );
          plain = opened['text'] as String?;
        } catch (_) {
          plain = null;
        }
      }
      messages.add(
        ChatMessage(
          id: json['id'] as String,
          senderId: json['senderId'] as String,
          clientId: json['clientId'] as String? ?? '',
          createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
          plaintext: plain,
          deleted: deleted,
          readBy: ((json['readBy'] as List<dynamic>?) ?? <dynamic>[]).map((dynamic e) => '$e').toList(),
          replyToId: json['replyToId'] as String?,
          kind: json['kind'] as String? ?? 'text',
        ),
      );
    }
    return (conversationId: conversationId, messages: messages);
  }

  Future<Map<String, dynamic>> send({
    required String conversationId,
    required String clientId,
    required String text,
    required List<String> deviceIds,
    String? replyToId,
    int? ttlSeconds,
  }) async {
    final List<Map<String, dynamic>> envelopes = await envelopesFor(
      conversationId: conversationId,
      plaintext: <String, dynamic>{'text': text, 'sentAt': DateTime.now().toIso8601String()},
      deviceIds: deviceIds,
    );
    return _api.post('/chat/messages', body: <String, dynamic>{
      'clientId': clientId,
      'kind': 'text',
      'envelopes': envelopes,
      if (replyToId != null) 'replyToId': replyToId,
      if (ttlSeconds != null) 'ttlSeconds': ttlSeconds,
    });
  }

  Future<void> deleteForEveryone(String messageId) => _api.delete('/chat/messages/$messageId');

  Future<void> react(String messageId, String emoji) =>
      _api.post('/chat/messages/$messageId/reaction', body: <String, dynamic>{'emoji': emoji});

  Future<void> markRead(String conversationId, List<String> ids) =>
      _api.post('/chat/read', body: <String, dynamic>{'messageIds': ids});

  Future<void> pin(String messageId, bool pinned) =>
      _api.post('/chat/messages/$messageId/pin', body: <String, dynamic>{'pinned': pinned});

  Future<void> typing(String conversationId, bool isTyping) async {
    _socket?.emit('chat:typing', <String, dynamic>{'conversationId': conversationId, 'isTyping': isTyping});
  }
}

final Provider<ChatCrypto> chatCryptoProvider = Provider<ChatCrypto>((Ref ref) => ChatCrypto());

final Provider<ChatRepository> chatRepositoryProvider = Provider<ChatRepository>((Ref ref) {
  return ChatRepository(
    ref.watch(apiClientProvider),
    ref.watch(chatCryptoProvider),
    ref.watch(socketServiceProvider),
  );
});
