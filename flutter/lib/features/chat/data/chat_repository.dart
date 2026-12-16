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
  String get preview => deleted
      ? 'Message deleted'
      : switch (kind) {
          'sticker' => 'Sticker',
          'media' => 'Attachment',
          _ => plaintext ?? 'Message'
        };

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
      plaintext: deleted == true ? null : plaintext ?? this.plaintext,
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
    final Map<String, dynamic> lockJson =
        Map<String, dynamic>.from(res['lock'] as Map);
    final dynamic pair = res['pair'];
    return PairState(
      paired: pair != null,
      lock: ChatLock.fromJson(lockJson),
      partner: pair == null || (pair as Map)['partner'] == null
          ? null
          : Partner.fromJson(Map<String, dynamic>.from(pair['partner'] as Map)),
    );
  }

  List<Map<String, dynamic>> _devices = [];
  late String _partner;
  DateTime? _updated;
  Future<void> prepare(String userId, String partner) async {
    _partner = partner;
    await _crypto.initialize(userId);
    await _refreshDevices();
  }

  Future<void> _refreshDevices() async {
    final result = await _api.post('/keys/chat-devices',
        body: {'publicKey': _crypto.publicKey, 'partnerId': _partner});
    _devices = (result['devices'] as List).cast<Map<String, dynamic>>();
    _updated = DateTime.now();
  }

  Future<({String conversationId, List<ChatMessage> messages})> history(
      {String? before, String? after}) async {
    final Map<String, dynamic> res = await _api.get(
      '/chat/messages',
      query: <String, dynamic>{
        'limit': 40,
        if (after != null) 'after': after,
        if (before != null) 'before': before
      },
    );
    final String conversationId = res['conversationId'] as String? ?? '';
    final List<dynamic> rows =
        (res['messages'] as List<dynamic>?) ?? <dynamic>[];
    final List<ChatMessage> messages = <ChatMessage>[];
    for (final dynamic row in rows) {
      if (messages.isNotEmpty && messages.length % 8 == 0) {
        await Future<void>.delayed(Duration.zero);
      }
      final Map<String, dynamic> json = Map<String, dynamic>.from(row as Map);
      String? plain;
      final dynamic envelope = json['envelope'];
      final bool deleted = json['deletedAt'] != null;
      if (!deleted && envelope is Map) {
        try {
          if (envelope['messageType'] == 4) {
            plain = _crypto.openBox(
                envelope['iv'] as String,
                envelope['ciphertext'] as String,
                conversationId,
                json['clientId'] as String);
          } else {
            final Map<String, dynamic> opened = await _crypto.open(
              conversationId: conversationId,
              ciphertext: envelope['ciphertext'] as String,
              iv: envelope['iv'] as String,
            );
            plain = opened['text'] as String?;
          }
        } catch (_) {
          plain = null;
        }
      }
      final reactions = <String, List<String>>{};
      for (final row in json['reactions'] as List? ?? []) {
        (reactions[row['emoji'] as String] ??= []).add(row['userId'] as String);
      }
      messages.add(
        ChatMessage(
          id: json['id'] as String,
          senderId: json['senderId'] as String,
          clientId: json['clientId'] as String? ?? '',
          createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
              DateTime.now(),
          reactions: reactions,
          plaintext: plain,
          deleted: deleted,
          readBy: ((json['readBy'] as List<dynamic>?) ?? <dynamic>[])
              .map((dynamic e) => '$e')
              .toList(),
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
    String kind = 'text',
    String? replyToId,
    int? ttlSeconds,
  }) async {
    bool hasPartner() => _devices.any((d) => d['userId'] == _partner);
    if (!hasPartner() ||
        DateTime.now().difference(_updated!) > const Duration(seconds: 30)) {
      await _refreshDevices();
    }
    if (!hasPartner()) {
      throw const FormatException(
          'Ask your partner to open chat once, then tap retry.');
    }
    final envelopes = [
      for (final d in _devices)
        _crypto.sealFor(d['publicKey'] as String, d['deviceId'] as String,
            conversationId, clientId, text)
    ];
    try {
      return await _api.post('/chat/messages', body: <String, dynamic>{
        'clientId': clientId,
        'kind': kind,
        'envelopes': envelopes,
        if (replyToId != null) 'replyToId': replyToId,
        if (ttlSeconds != null) 'ttlSeconds': ttlSeconds,
      });
    } on ApiException {
      _devices = [];
      rethrow;
    }
  }

  Future<void> deleteForEveryone(String messageId) =>
      _api.delete('/chat/messages/$messageId');

  Future<void> react(String messageId, String emoji) =>
      _api.post('/chat/messages/$messageId/reaction',
          body: <String, dynamic>{'emoji': emoji});

  Future<void> markRead(String conversationId, List<String> ids) =>
      _api.post('/chat/read', body: <String, dynamic>{'messageIds': ids});

  Future<void> pin(String messageId, bool pinned) =>
      _api.post('/chat/messages/$messageId/pin',
          body: <String, dynamic>{'pinned': pinned});

  Future<void> typing(String conversationId, bool isTyping) async {
    _socket?.emit('chat:typing', <String, dynamic>{
      'conversationId': conversationId,
      'isTyping': isTyping
    });
  }
}

final chatRepositoryProvider = Provider.autoDispose<ChatRepository>((ref) {
  return ChatRepository(ref.watch(apiClientProvider), ChatCrypto(),
      ref.watch(socketServiceProvider));
});
