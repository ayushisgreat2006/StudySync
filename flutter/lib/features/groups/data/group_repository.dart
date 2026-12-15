import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';

class GroupSummary {
  const GroupSummary({
    required this.id,
    required this.name,
    required this.members,
    this.inviteCode,
    this.owner = false,
  });

  final String id;
  final String name;
  final int members;
  final String? inviteCode;
  final bool owner;

  factory GroupSummary.fromJson(Map<String, dynamic> json) => GroupSummary(
        id: json['id'] as String,
        name: json['name'] as String? ?? 'Group',
        members: (json['members'] as num?)?.toInt() ?? 0,
        inviteCode: json['inviteCode'] as String?,
        owner: json['owner'] as bool? ?? false,
      );
}

class GroupMember {
  const GroupMember({
    required this.userId,
    required this.displayName,
    required this.todaySeconds,
    required this.weekSeconds,
    required this.studyingNow,
  });

  final String userId;
  final String displayName;
  final int todaySeconds;
  final int weekSeconds;
  final bool studyingNow;

  factory GroupMember.fromJson(Map<String, dynamic> json) => GroupMember(
        userId: json['userId'] as String,
        displayName: json['displayName'] as String? ?? 'Student',
        todaySeconds: (json['todaySeconds'] as num?)?.toInt() ?? 0,
        weekSeconds: (json['weekSeconds'] as num?)?.toInt() ?? 0,
        studyingNow: json['studyingNow'] as bool? ?? false,
      );
}

class GroupDetail {
  const GroupDetail({required this.id, required this.name, required this.members});

  final String id;
  final String name;
  final List<GroupMember> members;

  factory GroupDetail.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> group = Map<String, dynamic>.from(json['group'] as Map);
    final List<dynamic> rows = (json['members'] as List<dynamic>?) ?? <dynamic>[];
    return GroupDetail(
      id: group['id'] as String,
      name: group['name'] as String? ?? 'Group',
      members: rows.map((dynamic e) => GroupMember.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
    );
  }
}

class GroupRepository {
  GroupRepository(this._api);

  final ApiClient _api;

  Future<List<GroupSummary>> mine() async {
    final Map<String, dynamic> res = await _api.get('/groups');
    final List<dynamic> rows = (res['groups'] as List<dynamic>?) ?? <dynamic>[];
    return rows.map((dynamic e) => GroupSummary.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  Future<GroupSummary> create(String name) async {
    final Map<String, dynamic> res = await _api.post('/groups', body: <String, dynamic>{'name': name});
    return GroupSummary.fromJson(Map<String, dynamic>.from(res['group'] as Map));
  }

  Future<void> join(String inviteCode) async {
    await _api.post('/groups/join', body: <String, dynamic>{'inviteCode': inviteCode});
  }

  Future<GroupDetail> detail(String id) async {
    final Map<String, dynamic> res = await _api.get('/groups/$id');
    return GroupDetail.fromJson(res);
  }
}

final Provider<GroupRepository> groupRepositoryProvider = Provider<GroupRepository>((Ref ref) {
  return GroupRepository(ref.watch(apiClientProvider));
});

final FutureProvider<List<GroupSummary>> myGroupsProvider = FutureProvider<List<GroupSummary>>((Ref ref) {
  return ref.watch(groupRepositoryProvider).mine();
});

final FutureProviderFamily<GroupDetail, String> groupDetailProvider =
    FutureProvider.family<GroupDetail, String>((Ref ref, String id) {
  return ref.watch(groupRepositoryProvider).detail(id);
});
