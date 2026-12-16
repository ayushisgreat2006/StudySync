import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../../auth/application/auth_controller.dart';
import '../../../core/utils/time_utils.dart';

class TaskItem {
  const TaskItem({
    required this.id,
    required this.title,
    required this.done,
    required this.order,
    this.subjectId,
    this.carriedFrom,
  });

  final String id;
  final String title;
  final bool done;
  final int order;
  final String? subjectId;
  final String? carriedFrom;

  factory TaskItem.fromJson(Map<String, dynamic> json) => TaskItem(
        id: json['id'] as String,
        title: json['title'] as String? ?? '',
        done: json['done'] as bool? ?? false,
        order: (json['order'] as num?)?.toInt() ?? 0,
        subjectId: json['subjectId'] as String?,
        carriedFrom: json['carriedFrom'] as String?,
      );
}

class ExamItem {
  const ExamItem({
    required this.id,
    required this.title,
    required this.dateKey,
    required this.daysLeft,
    this.subjectId,
    this.notes = '',
  });

  final String id;
  final String title;
  final String dateKey;
  final int daysLeft;
  final String? subjectId;
  final String notes;

  factory ExamItem.fromJson(Map<String, dynamic> json) => ExamItem(
        id: json['id'] as String,
        title: json['title'] as String? ?? '',
        dateKey: json['dateKey'] as String? ?? LocalDate.today(),
        daysLeft: (json['daysLeft'] as num?)?.toInt() ?? 0,
        subjectId: json['subjectId'] as String?,
        notes: json['notes'] as String? ?? '',
      );
}

class PlanRepository {
  PlanRepository(this._api);

  final ApiClient _api;

  Future<List<TaskItem>> tasks({String? dateKey}) async {
    final Map<String, dynamic> res = await _api.get(
      '/tasks',
      query: dateKey == null ? null : <String, dynamic>{'dateKey': dateKey},
    );
    final List<dynamic> rows = (res['tasks'] as List<dynamic>?) ?? <dynamic>[];
    return rows.map((dynamic e) => TaskItem.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  Future<void> addTask(String title, {String? subjectId}) async {
    await _api.post('/tasks', body: <String, dynamic>{
      'title': title,
      if (subjectId != null) 'subjectId': subjectId,
    });
  }

  Future<void> toggleTask(String id, bool done) async {
    await _api.patch('/tasks/$id', body: <String, dynamic>{'done': done});
  }

  Future<void> deleteTask(String id) => _api.delete('/tasks/$id');

  Future<void> reorder(String dateKey, List<String> ids) async {
    await _api.post('/tasks/reorder', body: <String, dynamic>{'dateKey': dateKey, 'ids': ids});
  }

  Future<int> carryOver() async {
    final Map<String, dynamic> res = await _api.post('/tasks/carry-over');
    return (res['created'] as num?)?.toInt() ?? 0;
  }

  Future<List<ExamItem>> exams() async {
    final Map<String, dynamic> res = await _api.get('/exams');
    final List<dynamic> rows = (res['exams'] as List<dynamic>?) ?? <dynamic>[];
    return rows.map((dynamic e) => ExamItem.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  Future<void> addExam({required String title, required String dateKey, String? subjectId}) async {
    await _api.post('/exams', body: <String, dynamic>{
      'title': title,
      'dateKey': dateKey,
      if (subjectId != null) 'subjectId': subjectId,
    });
  }

  Future<void> deleteExam(String id) => _api.delete('/exams/$id');
}

final Provider<PlanRepository> planRepositoryProvider = Provider<PlanRepository>((Ref ref) {
  return PlanRepository(ref.watch(apiClientProvider));
});

final FutureProvider<List<TaskItem>> tasksProvider = FutureProvider<List<TaskItem>>((Ref ref) {
  final owner = ref.watch(authControllerProvider.select((s) => s.user?.id));
  if (owner == null) return Future.value(const <TaskItem>[]);
  final now = DateTime.now();
  final midnight = DateTime(now.year, now.month, now.day + 1);
  final rollover = Timer(midnight.difference(now), ref.invalidateSelf);
  ref.onDispose(rollover.cancel);
  return ref.watch(planRepositoryProvider).tasks();
});

final FutureProvider<List<ExamItem>> examsProvider = FutureProvider<List<ExamItem>>((Ref ref) {
  return ref.watch(planRepositoryProvider).exams();
});
