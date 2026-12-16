import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';

class Partner {
  const Partner({required this.id, required this.displayName, required this.username});

  final String id;
  final String displayName;
  final String username;

  factory Partner.fromJson(Map<String, dynamic> json) => Partner(
        id: json['id'] as String,
        displayName: json['displayName'] as String? ?? 'Partner',
        username: json['username'] as String? ?? '',
      );
}

class ChatLock {
  const ChatLock({
    required this.unlocked,
    required this.minMinutes,
    required this.todaySeconds,
    required this.remainingSeconds,
    required this.paired,
  });

  final bool unlocked;
  final int minMinutes;
  final int todaySeconds;
  final int remainingSeconds;
  final bool paired;

  double get progress {
    final int target = minMinutes * 60;
    if (target <= 0) return 1;
    return (todaySeconds / target).clamp(0, 1);
  }

  factory ChatLock.fromJson(Map<String, dynamic> json) => ChatLock(
        unlocked: json['unlocked'] as bool? ?? false,
        minMinutes: (json['minMinutes'] as num?)?.toInt() ?? 0,
        todaySeconds: (json['todaySeconds'] as num?)?.toInt() ?? 0,
        remainingSeconds: (json['remainingSeconds'] as num?)?.toInt() ?? 0,
        paired: json['paired'] as bool? ?? false,
      );
}

class PendingRequest {
  const PendingRequest({
    required this.pairId,
    required this.incoming,
    required this.proposedMinutes,
    this.partner,
  });

  final String pairId;
  final bool incoming;
  final int proposedMinutes;
  final Partner? partner;
}

class PairState {
  const PairState({
    required this.paired,
    required this.lock,
    this.partner,
    this.streak = 0,
    this.myMinMinutes = 0,
    this.freezesUsed = 0,
    this.freezeBudget = 2,
    this.pendingMin,
    this.pendingRequest,
  });

  final bool paired;
  final ChatLock lock;
  final Partner? partner;
  final int streak;
  final int myMinMinutes;
  final int freezesUsed;
  final int freezeBudget;
  final int? pendingMin;
  final PendingRequest? pendingRequest;
}

class PairRepository {
  PairRepository(this._api);

  final ApiClient _api;

  Future<PairState> me() async {
    final Map<String, dynamic> res = await _api.get('/pairs/me');
    final dynamic pair = res['pair'];
    final ChatLock lock = ChatLock.fromJson(Map<String, dynamic>.from(res['lock'] as Map));
    if (pair == null) {
      final dynamic pending = res['pending'];
      PendingRequest? request;
      if (pending is Map) {
        final Map<String, dynamic> p = Map<String, dynamic>.from(pending);
        request = PendingRequest(
          pairId: p['pairId'] as String,
          incoming: p['incoming'] as bool? ?? false,
          proposedMinutes: (p['proposedMinutes'] as num?)?.toInt() ?? 180,
          partner: p['partner'] == null ? null : Partner.fromJson(Map<String, dynamic>.from(p['partner'] as Map)),
        );
      }
      return PairState(paired: false, lock: lock, pendingRequest: request);
    }
    final Map<String, dynamic> p = Map<String, dynamic>.from(pair as Map);
    return PairState(
      paired: true,
      lock: lock,
      partner: p['partner'] == null ? null : Partner.fromJson(Map<String, dynamic>.from(p['partner'] as Map)),
      streak: (p['streak'] as num?)?.toInt() ?? 0,
      myMinMinutes: (p['myMinMinutes'] as num?)?.toInt() ?? 0,
      freezesUsed: (p['freezesUsed'] as num?)?.toInt() ?? 0,
      freezeBudget: (p['freezeBudget'] as num?)?.toInt() ?? 2,
      pendingMin: (p['pendingMinMinutes'] as num?)?.toInt(),
    );
  }

  Future<void> request({String? username, String? email, int minMinutes = 180}) async {
    await _api.post('/pairs/request', body: <String, dynamic>{
      if (username != null) 'username': username,
      if (email != null) 'email': email,
      'minMinutes': minMinutes,
    });
  }

  Future<void> accept(String pairId) => _api.post('/pairs/accept', body: <String, dynamic>{'pairId': pairId});
  Future<void> decline(String pairId) => _api.post('/pairs/decline', body: <String, dynamic>{'pairId': pairId});
  Future<void> unlockPartner() => _api.post('/pairs/unlock-partner');
  Future<void> acceptMinimum() => _api.post('/pairs/minimum/accept');
  Future<void> useFreeze() => _api.post('/pairs/freeze');
  Future<void> endPair() => _api.delete('/pairs');
}

final Provider<PairRepository> pairRepositoryProvider = Provider<PairRepository>((Ref ref) {
  return PairRepository(ref.watch(apiClientProvider));
});

final FutureProvider<PairState> pairStateProvider = FutureProvider<PairState>((Ref ref) {
  final socket = ref.watch(socketServiceProvider);
  final events = socket.events.where((e) => e['event'] == 'pair:changed').listen((_) => ref.invalidateSelf());
  final reconnect = socket.connection.where((up) => up).listen((_) => ref.invalidateSelf());
  ref.onDispose(events.cancel);
  ref.onDispose(reconnect.cancel);
  return ref.watch(pairRepositoryProvider).me();
});
