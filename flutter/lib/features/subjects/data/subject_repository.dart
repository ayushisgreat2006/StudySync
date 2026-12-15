import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';

class Subject {
  const Subject({required this.id, required this.name, required this.color, required this.icon});

  final String id;
  final String name;
  final String color;
  final String icon;

  factory Subject.fromJson(Map<String, dynamic> json) => Subject(
        id: json['id'] as String,
        name: json['name'] as String? ?? 'Subject',
        color: json['color'] as String? ?? '#FFFFFF',
        icon: json['icon'] as String? ?? 'book',
      );
}

class TopicItem {
  const TopicItem({
    required this.id,
    required this.subjectId,
    required this.name,
    required this.done,
    this.parentId,
  });

  final String id;
  final String subjectId;
  final String name;
  final bool done;
  final String? parentId;

  factory TopicItem.fromJson(Map<String, dynamic> json) => TopicItem(
        id: json['id'] as String,
        subjectId: json['subjectId'] as String? ?? '',
        name: json['name'] as String? ?? '',
        done: json['done'] as bool? ?? false,
        parentId: json['parentId'] as String?,
      );
}

class SubjectRepository {
  SubjectRepository(this._api);

  final ApiClient _api;

  Future<List<Subject>> list() async {
    final Map<String, dynamic> res = await _api.get('/subjects');
    final List<dynamic> rows = (res['subjects'] as List<dynamic>?) ?? <dynamic>[];
    return rows.map((dynamic e) => Subject.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  Future<Subject> create({required String name, required String color, required String icon}) async {
    final Map<String, dynamic> res = await _api.post('/subjects', body: <String, dynamic>{
      'name': name,
      'color': color,
      'icon': icon,
    });
    return Subject.fromJson(Map<String, dynamic>.from(res['subject'] as Map));
  }

  Future<void> remove(String id) => _api.delete('/subjects/$id');

  Future<List<TopicItem>> topics(String subjectId) async {
    final Map<String, dynamic> res = await _api.get('/topics', query: <String, dynamic>{'subjectId': subjectId});
    final List<dynamic> rows = (res['topics'] as List<dynamic>?) ?? <dynamic>[];
    return rows.map((dynamic e) => TopicItem.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  Future<void> addTopic({required String subjectId, required String name, String? parentId}) async {
    await _api.post('/topics', body: <String, dynamic>{
      'subjectId': subjectId,
      'name': name,
      if (parentId != null) 'parentId': parentId,
    });
  }

  Future<void> toggleTopic(String id, bool done) async {
    await _api.patch('/topics/$id', body: <String, dynamic>{'done': done});
  }
}

final Provider<SubjectRepository> subjectRepositoryProvider = Provider<SubjectRepository>((Ref ref) {
  return SubjectRepository(ref.watch(apiClientProvider));
});

final FutureProvider<List<Subject>> subjectsProvider = FutureProvider<List<Subject>>((Ref ref) {
  return ref.watch(subjectRepositoryProvider).list();
});
