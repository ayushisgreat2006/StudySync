import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';

class DayPoint {
  const DayPoint({required this.dateKey, required this.seconds});

  final String dateKey;
  final int seconds;
}

class SubjectSlice {
  final String? subjectId;
  final int todaySeconds;
  const SubjectSlice(
      {this.subjectId,
      this.todaySeconds = 0,
      required this.name,
      required this.color,
      required this.seconds});

  final String name;
  final String color;
  final int seconds;
}

class StatsSummary {
  const StatsSummary({
    required this.todaySeconds,
    required this.goalSeconds,
    required this.week,
    required this.subjects,
  });

  final int todaySeconds;
  final int goalSeconds;
  final List<DayPoint> week;
  final List<SubjectSlice> subjects;

  double get goalProgress =>
      goalSeconds == 0 ? 0 : (todaySeconds / goalSeconds).clamp(0, 1);
}

class HeatCell {
  const HeatCell(
      {required this.dateKey, required this.seconds, required this.level});

  final String dateKey;
  final int seconds;
  final int level;
}

class StatsRepository {
  StatsRepository(this._api);

  final ApiClient _api;

  Future<StatsSummary> summary() async {
    final Map<String, dynamic> res = await _api.get('/stats/summary');
    final List<dynamic> week = (res['week'] as List<dynamic>?) ?? <dynamic>[];
    final List<dynamic> subjects =
        (res['subjects'] as List<dynamic>?) ?? <dynamic>[];
    return StatsSummary(
      todaySeconds: (res['todaySeconds'] as num?)?.toInt() ?? 0,
      goalSeconds: (res['goalSeconds'] as num?)?.toInt() ?? 0,
      week: week
          .map((dynamic e) => DayPoint(
                dateKey: (e as Map)['dateKey'] as String,
                seconds: (e['total'] as num?)?.toInt() ??
                    (e['seconds'] as num?)?.toInt() ??
                    0,
              ))
          .toList(),
      subjects: subjects
          .map((dynamic e) => SubjectSlice(
                subjectId: (e as Map)['subjectId'] as String?,
                todaySeconds: (e['todaySeconds'] as num?)?.toInt() ?? 0,
                name: e['name'] as String? ?? 'Subject',
                color: e['color'] as String? ?? '#888888',
                seconds: (e['seconds'] as num?)?.toInt() ?? 0,
              ))
          .toList(),
    );
  }

  Future<List<HeatCell>> heatmap({int days = 126}) async {
    final Map<String, dynamic> res = await _api
        .get('/stats/heatmap', query: <String, dynamic>{'days': days});
    final List<dynamic> rows = (res['days'] as List<dynamic>?) ?? <dynamic>[];
    return rows
        .map((dynamic e) => HeatCell(
              dateKey: (e as Map)['dateKey'] as String,
              seconds: (e['seconds'] as num?)?.toInt() ?? 0,
              level: (e['level'] as num?)?.toInt() ?? 0,
            ))
        .toList();
  }

  Future<String> exportCsv() async {
    final res = await _api.raw.get<String>('/stats/export.csv');
    return res.data ?? '';
  }
}

final Provider<StatsRepository> statsRepositoryProvider =
    Provider<StatsRepository>((Ref ref) {
  return StatsRepository(ref.watch(apiClientProvider));
});

final FutureProvider<StatsSummary> statsSummaryProvider =
    FutureProvider<StatsSummary>((Ref ref) {
  return ref.watch(statsRepositoryProvider).summary();
});

final FutureProvider<List<HeatCell>> heatmapProvider =
    FutureProvider<List<HeatCell>>((Ref ref) {
  return ref.watch(statsRepositoryProvider).heatmap();
});
