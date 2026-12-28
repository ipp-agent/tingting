import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/listening_stats_store.dart';
import 'theme.dart';
import 'widgets.dart';

/// 独立听书统计页，只依赖 [ListeningStatsStore]。
class StatsPage extends StatelessWidget {
  const StatsPage({super.key, required this.store});

  final ListeningStatsStore store;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: AnimatedBuilder(
          animation: store,
          builder: (BuildContext context, Widget? child) {
            if (store.totalSeconds == 0) return _EmptyStats(store: store);
            return _StatsContent(store: store);
          },
        ),
      ),
    );
  }
}

class _StatsMenu extends StatelessWidget {
  const _StatsMenu({required this.store});

  final ListeningStatsStore store;

  void _toast(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _export(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: store.exportJson()));
    if (context.mounted) _toast(context, '统计 JSON 已复制到剪贴板');
  }

  Future<void> _import(BuildContext context) async {
    final TextEditingController controller = TextEditingController();
    final String? raw = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('导入听书统计'),
        content: TextField(
          controller: controller,
          minLines: 8,
          maxLines: 14,
          decoration: const InputDecoration(
            hintText: '粘贴之前导出的统计 JSON；相同时间段会累计合并',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('导入'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (raw == null || !context.mounted) return;
    final bool imported = store.importJson(raw);
    _toast(context, imported ? '统计已导入并合并' : '导入失败：JSON 格式不正确');
  }

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: '统计备份',
      icon: const Icon(Icons.more_vert_rounded),
      onSelected: (String action) {
        if (action == 'export') _export(context);
        if (action == 'import') _import(context);
      },
      itemBuilder: (BuildContext context) => const <PopupMenuEntry<String>>[
        PopupMenuItem<String>(value: 'export', child: Text('导出 JSON')),
        PopupMenuItem<String>(value: 'import', child: Text('导入 JSON')),
      ],
    );
  }
}

class _EmptyStats extends StatelessWidget {
  const _EmptyStats({required this.store});

  final ListeningStatsStore store;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: PageHeader(
            title: '听书统计',
            subtitle: '记录每一段专注聆听',
            action: _StatsMenu(store: store),
          ),
        ),
        const SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyView(
            icon: Icons.insights_rounded,
            title: '还没有听书记录',
            message: '开始收听后，这里会展示累计时长、收听习惯与连续打卡。',
          ),
        ),
      ],
    );
  }
}

class _StatsContent extends StatelessWidget {
  const _StatsContent({required this.store});

  final ListeningStatsStore store;

  @override
  Widget build(BuildContext context) {
    final List<BookListeningStats> books = store.bookRanking;
    return CustomScrollView(
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: PageHeader(
            title: '听书统计',
            subtitle: '记录每一段专注聆听',
            action: _StatsMenu(store: store),
          ),
        ),
        SliverToBoxAdapter(
          child: _SummaryCards(
            totalSeconds: store.totalSeconds,
            consecutiveDays: store.consecutiveDays,
          ),
        ),
        SliverToBoxAdapter(
          child: SectionHeader(
            title: '按书排行',
            subtitle: '共 ${books.length} 本有声内容',
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: AppTheme.gutter),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate((
              BuildContext context,
              int index,
            ) {
              return Padding(
                padding: EdgeInsets.only(
                  bottom: index == books.length - 1 ? 0 : 10,
                ),
                child: _RankingTile(
                  rank: index + 1,
                  stats: books[index],
                  maxSeconds: books.first.seconds,
                ),
              );
            }, childCount: books.length),
          ),
        ),
        const SliverToBoxAdapter(
          child: SectionHeader(title: '24 小时分布', subtitle: '看看你通常在什么时间收听'),
        ),
        SliverToBoxAdapter(
          child: _ChartCard(
            child: _DistributionBars(
              values: store.hourlyDistribution,
              labels: List<String>.generate(
                24,
                (int hour) => hour % 6 == 0 ? '$hour' : '',
              ),
              tooltip: (int hour, int seconds) =>
                  '$hour:00–${(hour + 1) % 24}:00 · ${_formatDuration(seconds)}',
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SectionHeader(title: '星期分布')),
        SliverToBoxAdapter(
          child: _ChartCard(
            child: _DistributionBars(
              values: store.weekdayDistribution,
              labels: const <String>['一', '二', '三', '四', '五', '六', '日'],
              tooltip: (int index, int seconds) =>
                  '星期${const <String>['一', '二', '三', '四', '五', '六', '日'][index]} · ${_formatDuration(seconds)}',
            ),
          ),
        ),
        const SliverToBoxAdapter(
          child: SectionHeader(title: '最近 12 周', subtitle: '每列一周，颜色越深代表收听越久'),
        ),
        SliverToBoxAdapter(
          child: _ChartCard(child: _Heatmap(days: store.recent12Weeks)),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 32)),
      ],
    );
  }
}

class _SummaryCards extends StatelessWidget {
  const _SummaryCards({
    required this.totalSeconds,
    required this.consecutiveDays,
  });

  final int totalSeconds;
  final int consecutiveDays;

  @override
  Widget build(BuildContext context) {
    final Widget total = _MetricCard(
      icon: Icons.schedule_rounded,
      label: '总收听时长',
      value: _formatDuration(totalSeconds),
      detail: '真实累计收听时间',
    );
    final Widget streak = _MetricCard(
      icon: Icons.local_fire_department_rounded,
      label: '连续打卡',
      value: '$consecutiveDays 天',
      detail: consecutiveDays == 0 ? '今天听一会儿，开启打卡' : '保持每天的收听节奏',
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppTheme.gutter,
        12,
        AppTheme.gutter,
        4,
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          if (constraints.maxWidth < 420) {
            return Column(
              children: <Widget>[total, const SizedBox(height: 12), streak],
            );
          }
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(child: total),
                const SizedBox(width: 12),
                Expanded(child: streak),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.detail,
  });

  final IconData icon;
  final String label;
  final String value;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(icon, size: 20, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(child: Text(label, style: theme.textTheme.labelLarge)),
              ],
            ),
            const SizedBox(height: 14),
            Text(value, style: theme.textTheme.headlineSmall),
            const SizedBox(height: 5),
            Text(
              detail,
              style: theme.textTheme.bodySmall!.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RankingTile extends StatelessWidget {
  const _RankingTile({
    required this.rank,
    required this.stats,
    required this.maxSeconds,
  });

  final int rank;
  final BookListeningStats stats;
  final int maxSeconds;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 26,
              child: Text(
                '$rank',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleSmall!.copyWith(
                  color: rank <= 3 ? scheme.primary : scheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 8),
            CoverImage(
              url: stats.coverUrl,
              title: stats.title,
              width: 44,
              height: 58,
              radius: AppTheme.rSm,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    stats.title.isEmpty ? '未命名书籍' : stats.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge!.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    _formatDuration(stats.seconds),
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 9),
                  ProgressLine(value: stats.seconds / maxSeconds),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppTheme.gutter),
      child: Card(
        child: Padding(padding: const EdgeInsets.all(16), child: child),
      ),
    );
  }
}

class _DistributionBars extends StatelessWidget {
  const _DistributionBars({
    required this.values,
    required this.labels,
    required this.tooltip,
  });

  final List<int> values;
  final List<String> labels;
  final String Function(int index, int seconds) tooltip;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextStyle? labelStyle = Theme.of(context).textTheme.labelSmall;
    final int maxValue = values.fold<int>(
      0,
      (int current, int value) => value > current ? value : current,
    );
    final bool dense = values.length > 12;
    return SizedBox(
      height: 132,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List<Widget>.generate(values.length, (int index) {
          final int seconds = values[index];
          final double barHeight = seconds == 0
              ? 2
              : 6 + 86 * seconds / maxValue;
          return Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: dense ? 1 : 4),
              child: Tooltip(
                message: tooltip(index, seconds),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: <Widget>[
                    Container(
                      height: barHeight,
                      decoration: BoxDecoration(
                        color: seconds == 0
                            ? scheme.surfaceContainerHighest
                            : scheme.primary,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 18,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          labels[index],
                          style: labelStyle?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _Heatmap extends StatelessWidget {
  const _Heatmap({required this.days});

  final List<DailyListeningStats> days;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final int maxSeconds = days.fold<int>(
      0,
      (int current, DailyListeningStats day) =>
          day.seconds > current ? day.seconds : current,
    );
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        const double gap = 4;
        double cell = (constraints.maxWidth - gap * 11) / 12;
        if (cell < 12) cell = 12;
        if (cell > 22) cell = 22;
        final double gridWidth = cell * 12 + gap * 11;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: Align(
              child: SizedBox(
                width: gridWidth,
                height: cell * 7 + gap * 6,
                child: Row(
                  children: List<Widget>.generate(12, (int week) {
                    return Padding(
                      padding: EdgeInsets.only(right: week == 11 ? 0 : gap),
                      child: Column(
                        children: List<Widget>.generate(7, (int weekday) {
                          final DailyListeningStats day =
                              days[week * 7 + weekday];
                          final double opacity = day.seconds == 0
                              ? 0
                              : 0.2 + 0.72 * day.seconds / maxSeconds;
                          return Padding(
                            padding: EdgeInsets.only(
                              bottom: weekday == 6 ? 0 : gap,
                            ),
                            child: Tooltip(
                              message:
                                  '${day.date.month}月${day.date.day}日 · ${_formatDuration(day.seconds)}',
                              child: Container(
                                width: cell,
                                height: cell,
                                decoration: BoxDecoration(
                                  color: day.seconds == 0
                                      ? scheme.surfaceContainerHighest
                                            .withValues(alpha: 0.55)
                                      : scheme.primary.withValues(
                                          alpha: opacity,
                                        ),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    );
                  }),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

String _formatDuration(int seconds) {
  if (seconds <= 0) return '0 秒';
  if (seconds < 60) return '$seconds 秒';
  final int hours = seconds ~/ 3600;
  final int minutes = (seconds % 3600) ~/ 60;
  if (hours == 0) return '$minutes 分钟';
  if (minutes == 0) return '$hours 小时';
  return '$hours 小时 $minutes 分';
}
