import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/time_utils.dart';
import '../data/stats_repository.dart';

class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<StatsSummary> summary = ref.watch(statsSummaryProvider);
    final AsyncValue<List<HeatCell>> heat = ref.watch(heatmapProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Stats')),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(statsSummaryProvider);
          ref.invalidate(heatmapProvider);
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
          children: <Widget>[
            summary.when(
              loading: () => const SizedBox(height: 180, child: Center(child: CircularProgressIndicator())),
              error: (Object e, StackTrace s) => Text('$e', style: theme.textTheme.bodyMedium),
              data: (StatsSummary s) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      SizedBox(
                        height: 120,
                        width: 120,
                        child: Stack(
                          alignment: Alignment.center,
                          children: <Widget>[
                            SizedBox(
                              height: 110,
                              width: 110,
                              child: CircularProgressIndicator(
                                value: s.goalProgress,
                                strokeWidth: 8,
                                backgroundColor: theme.dividerColor,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(
                                  '${(s.goalProgress * 100).round()}%',
                                  style: theme.textTheme.headlineMedium,
                                ),
                                Text('GOAL', style: theme.textTheme.labelSmall),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 20),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(DurationFormat.compact(s.todaySeconds), style: theme.textTheme.displayMedium),
                            Text('TODAY', style: theme.textTheme.labelSmall),
                            const SizedBox(height: 6),
                            Text(
                              'Goal ${DurationFormat.compact(s.goalSeconds)}',
                              style: theme.textTheme.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 32),
                  Text('THIS WEEK', style: theme.textTheme.labelSmall),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 180,
                    child: BarChart(
                      BarChartData(
                        alignment: BarChartAlignment.spaceAround,
                        borderData: FlBorderData(show: false),
                        gridData: const FlGridData(show: false),
                        titlesData: FlTitlesData(
                          leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              getTitlesWidget: (double value, TitleMeta meta) {
                                final int i = value.toInt();
                                if (i < 0 || i >= s.week.length) return const SizedBox.shrink();
                                final String key = s.week[i].dateKey;
                                const List<String> labels = <String>['M', 'T', 'W', 'T', 'F', 'S', 'S'];
                                final String label = labels[LocalDate.parseKey(key).weekday - 1];
                                return Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(label, style: theme.textTheme.labelSmall),
                                );
                              },
                            ),
                          ),
                        ),
                        barGroups: List<BarChartGroupData>.generate(s.week.length, (int i) {
                          final int seconds = s.week[i].seconds;
                          return BarChartGroupData(
                            x: i,
                            barRods: <BarChartRodData>[
                              BarChartRodData(
                                toY: (seconds / 3600).clamp(0, 24).toDouble(),
                                width: 16,
                                borderRadius: BorderRadius.circular(4),
                                color: theme.colorScheme.onSurface,
                              ),
                            ],
                          );
                        }),
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),
                  if (s.subjects.isNotEmpty) ...<Widget>[
                    Text('BY SUBJECT', style: theme.textTheme.labelSmall),
                    const SizedBox(height: 12),
                    ...s.subjects.map(
                      (SubjectSlice slice) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: <Widget>[
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(color: _hex(slice.color), shape: BoxShape.circle),
                            ),
                            const SizedBox(width: 12),
                            Expanded(child: Text(slice.name, style: theme.textTheme.bodyLarge)),
                            Text(DurationFormat.compact(slice.seconds), style: theme.textTheme.titleLarge),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 32),
            Text('LAST 18 WEEKS', style: theme.textTheme.labelSmall),
            const SizedBox(height: 12),
            heat.when(
              loading: () => const SizedBox(height: 80),
              error: (Object e, StackTrace s) => Text('$e', style: theme.textTheme.bodyMedium),
              data: (List<HeatCell> cells) => Wrap(
                spacing: 3,
                runSpacing: 3,
                children: cells.map((HeatCell cell) {
                  final double opacity = switch (cell.level) {
                    0 => 0.06,
                    1 => 0.25,
                    2 => 0.45,
                    3 => 0.7,
                    _ => 1.0,
                  };
                  return Tooltip(
                    message: '${cell.dateKey} - ${DurationFormat.compact(cell.seconds)}',
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.onSurface.withValues(alpha: opacity),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 32),
            OutlinedButton.icon(
              onPressed: () async {
                final String csv = await ref.read(statsRepositoryProvider).exportCsv();
                if (!context.mounted) return;
                showDialog<void>(
                  context: context,
                  builder: (BuildContext context) => AlertDialog(
                    title: const Text('CSV export'),
                    content: SingleChildScrollView(child: Text(csv.isEmpty ? 'No data' : csv)),
                    actions: <Widget>[
                      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
                    ],
                  ),
                );
              },
              icon: const Icon(Icons.download_outlined),
              label: const Text('Export CSV'),
            ),
            const SizedBox(height: 8),
            Text(
              'Save the CSV by sharing it from your phone. It shows every session, split by day.',
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
      backgroundColor: AppColors.amoled,
    );
  }

  Color _hex(String value) {
    final String clean = value.replaceFirst('#', '');
    return Color(int.parse('FF$clean', radix: 16));
  }
}
