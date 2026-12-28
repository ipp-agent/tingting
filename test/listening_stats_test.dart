import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/listening_stats_store.dart';
import 'package:tingshu_app/ui/stats_page.dart';
import 'package:tingshu_app/ui/theme.dart';

Book _book(String id, {String? title, String coverUrl = ''}) => Book.create(
  sourceId: 'test',
  rawId: id,
  title: title ?? '书籍 $id',
  coverUrl: coverUrl,
);

DateTime _dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ListeningStatsStore', () {
    test('累计真实秒数，只接受能形成整秒的正数', () {
      final ListeningStatsStore store = ListeningStatsStore();
      addTearDown(store.dispose);
      final Book book = _book('a');
      final DateTime at = DateTime(2026, 1, 5, 8, 30);

      store.recordListening(
        book: book,
        chapterId: 'chapter-1',
        elapsed: const Duration(seconds: 5),
        at: at,
      );
      store.recordListening(
        book: book,
        chapterId: 'chapter-2',
        elapsed: const Duration(seconds: 7),
        at: at,
      );
      for (final Duration ignored in <Duration>[
        Duration.zero,
        const Duration(seconds: -3),
        const Duration(milliseconds: 500),
      ]) {
        store.recordListening(
          book: book,
          chapterId: 'chapter-1',
          elapsed: ignored,
          at: at,
        );
      }

      expect(store.totalSeconds, 12);
      expect(store.totalDuration, const Duration(seconds: 12));
      expect(store.hourlyDistribution[8], 12);
    });

    test('单次记录最多计入 15 秒', () {
      final ListeningStatsStore store = ListeningStatsStore();
      addTearDown(store.dispose);
      final Book book = _book('a');

      store.recordListening(
        book: book,
        chapterId: 'c',
        elapsed: const Duration(minutes: 3),
        at: DateTime(2026, 1, 5, 8),
      );
      store.recordListening(
        book: book,
        chapterId: 'c',
        elapsed: const Duration(seconds: 16),
        at: DateTime(2026, 1, 5, 8),
      );
      store.recordListening(
        book: book,
        chapterId: 'c',
        elapsed: const Duration(seconds: 15),
        at: DateTime(2026, 1, 5, 8),
      );

      expect(store.totalSeconds, 45);
    });

    test('按书排行并汇总 24 小时和周一至周日分布', () {
      final ListeningStatsStore store = ListeningStatsStore();
      addTearDown(store.dispose);
      final Book a = _book('a', title: '甲书', coverUrl: 'cover-a');
      final Book b = _book('b', title: '乙书');

      store.recordListening(
        book: a,
        chapterId: 'c',
        elapsed: const Duration(seconds: 10),
        at: DateTime(2026, 1, 5, 8), // 星期一
      );
      store.recordListening(
        book: b,
        chapterId: 'c',
        elapsed: const Duration(seconds: 15),
        at: DateTime(2026, 1, 6, 9), // 星期二，先截断为 15 秒
      );
      store.recordListening(
        book: b,
        chapterId: 'c',
        elapsed: const Duration(seconds: 5),
        at: DateTime(2026, 1, 6, 9),
      );
      store.recordListening(
        book: a,
        chapterId: 'c',
        elapsed: const Duration(seconds: 15),
        at: DateTime(2026, 1, 7, 10), // 星期三
      );

      final List<BookListeningStats> ranking = store.bookRanking;
      expect(ranking.map((BookListeningStats item) => item.bookId), <String>[
        'test:a',
        'test:b',
      ]);
      expect(ranking[0].seconds, 25);
      expect(ranking[0].title, '甲书');
      expect(ranking[0].coverUrl, 'cover-a');
      expect(ranking[1].seconds, 20);

      final List<int> hours = store.hourlyDistribution;
      expect(hours.length, 24);
      expect(hours[8], 10);
      expect(hours[9], 20);
      expect(hours[10], 15);
      expect(hours.fold<int>(0, (int sum, int value) => sum + value), 45);

      final List<int> weekdays = store.weekdayDistribution;
      expect(weekdays.length, 7);
      expect(weekdays.take(3), <int>[10, 20, 15]);
      expect(weekdays.skip(3), everyElement(0));
    });

    test('连续打卡只累计没有间断的自然日', () {
      final ListeningStatsStore store = ListeningStatsStore();
      addTearDown(store.dispose);
      final Book book = _book('a');
      final DateTime today = _dateOnly(DateTime.now());

      for (final int daysAgo in <int>[0, 1, 2, 4]) {
        final DateTime day = DateTime(
          today.year,
          today.month,
          today.day - daysAgo,
          12,
        );
        store.recordListening(
          book: book,
          chapterId: 'c',
          elapsed: const Duration(seconds: 3),
          at: day,
        );
      }

      expect(store.consecutiveDays, 3);
    });

    test('最近 12 周为本周一至周日对齐的 84 天', () {
      final ListeningStatsStore store = ListeningStatsStore();
      addTearDown(store.dispose);
      final DateTime now = DateTime.now();
      final DateTime today = _dateOnly(now);
      store.recordListening(
        book: _book('a'),
        chapterId: 'c',
        elapsed: const Duration(seconds: 9),
        at: DateTime(today.year, today.month, today.day, 12),
      );

      final List<DailyListeningStats> days = store.recent12Weeks;
      final DateTime thisMonday = DateTime(
        today.year,
        today.month,
        today.day + 1 - today.weekday,
      );
      final DateTime expectedFirst = DateTime(
        thisMonday.year,
        thisMonday.month,
        thisMonday.day - 77,
      );
      final DateTime expectedLast = DateTime(
        thisMonday.year,
        thisMonday.month,
        thisMonday.day + 6,
      );

      expect(days.length, 84);
      expect(days.first.date, expectedFirst);
      expect(days.last.date, expectedLast);
      expect(days.first.date.weekday, DateTime.monday);
      expect(days.last.date.weekday, DateTime.sunday);
      expect(
        days
            .singleWhere((DailyListeningStats day) => day.date == today)
            .seconds,
        9,
      );
    });

    test('只保留最新的 400 个自然日', () {
      final ListeningStatsStore store = ListeningStatsStore();
      addTearDown(store.dispose);
      final Book book = _book('a');
      final DateTime first = DateTime(2020, 1, 1, 8);
      for (var index = 0; index < 401; index += 1) {
        store.recordListening(
          book: book,
          chapterId: 'c',
          elapsed: const Duration(seconds: 1),
          at: DateTime(first.year, first.month, first.day + index, 8),
        );
      }

      expect(store.totalSeconds, 400);
      final Map<String, dynamic> exported =
          jsonDecode(store.exportJson()) as Map<String, dynamic>;
      final List<dynamic> records = exported['records'] as List<dynamic>;
      expect(records, hasLength(400));
      expect((records.first as Map<String, dynamic>)['date'], '2020-01-02');
    });

    test('首次短记录立即持久化，flush 保存后续节流数据', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final ListeningStatsStore store = ListeningStatsStore(prefs);
      addTearDown(store.dispose);
      final Book book = _book('a', title: '持久化书籍', coverUrl: 'cover');
      final DateTime at = DateTime(2026, 1, 5, 8);

      store.recordListening(
        book: book,
        chapterId: 'c',
        elapsed: const Duration(seconds: 3),
        at: at,
      );
      final ListeningStatsStore immediate = ListeningStatsStore(prefs);
      addTearDown(immediate.dispose);
      expect(immediate.totalSeconds, 3);
      expect(immediate.bookRanking.single.title, '持久化书籍');
      expect(immediate.bookRanking.single.coverUrl, 'cover');

      store.recordListening(
        book: book,
        chapterId: 'c',
        elapsed: const Duration(seconds: 4),
        at: at,
      );
      store.flush();
      final ListeningStatsStore restored = ListeningStatsStore(prefs);
      addTearDown(restored.dispose);
      expect(restored.totalSeconds, 7);
      expect(restored.hourlyDistribution[8], 7);
    });

    test('损坏的持久化 JSON 安全回退为空，之后仍可记录', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        ListeningStatsStore.storageKey: '{not-json',
      });
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final ListeningStatsStore store = ListeningStatsStore(prefs);
      addTearDown(store.dispose);
      expect(store.totalSeconds, 0);

      store.recordListening(
        book: _book('a'),
        chapterId: 'c',
        elapsed: const Duration(seconds: 2),
        at: DateTime(2026, 1, 5, 8),
      );
      final ListeningStatsStore restored = ListeningStatsStore(prefs);
      addTearDown(restored.dispose);
      expect(restored.totalSeconds, 2);
    });

    test('JSON 导入按日、书和小时累加合并，坏输入不改数据', () {
      final ListeningStatsStore source = ListeningStatsStore();
      addTearDown(source.dispose);
      final ListeningStatsStore destination = ListeningStatsStore();
      addTearDown(destination.dispose);
      final Book a = _book('a');
      final DateTime at = DateTime(2026, 1, 5, 8);

      destination.recordListening(
        book: a,
        chapterId: 'c',
        elapsed: const Duration(seconds: 4),
        at: at,
      );
      source.recordListening(
        book: a,
        chapterId: 'c',
        elapsed: const Duration(seconds: 10),
        at: at,
      );
      source.recordListening(
        book: _book('b'),
        chapterId: 'c',
        elapsed: const Duration(seconds: 5),
        at: DateTime(2026, 1, 5, 9),
      );

      expect(destination.importJson(source.exportJson()), isTrue);
      expect(destination.totalSeconds, 19);
      expect(destination.hourlyDistribution[8], 14);
      expect(destination.hourlyDistribution[9], 5);
      expect(destination.bookRanking, hasLength(2));

      expect(destination.importJson('{broken'), isFalse);
      expect(destination.totalSeconds, 19);
    });
  });

  testWidgets('StatsPage 空态和窄屏完整统计均无布局异常', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final ListeningStatsStore store = ListeningStatsStore();
    addTearDown(store.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: StatsPage(store: store),
      ),
    );
    expect(find.text('还没有听书记录'), findsOneWidget);
    expect(tester.takeException(), isNull);

    store.recordListening(
      book: _book('a'),
      chapterId: 'c',
      elapsed: const Duration(seconds: 8),
      at: DateTime.now(),
    );
    await tester.pump();

    expect(find.text('总收听时长'), findsOneWidget);
    expect(find.text('按书排行'), findsOneWidget);
    expect(find.text('24 小时分布'), findsOneWidget);
    expect(find.text('星期分布'), findsOneWidget);
    expect(find.text('最近 12 周'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
