import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';

/// 一本书的累计收听统计。
class BookListeningStats {
  const BookListeningStats({
    required this.bookId,
    required this.title,
    required this.coverUrl,
    required this.seconds,
  });

  final String bookId;
  final String title;
  final String coverUrl;
  final int seconds;

  Duration get duration => Duration(seconds: seconds);
}

/// 热力图中的一天；无收听的日期也会保留，seconds 为 0。
class DailyListeningStats {
  const DailyListeningStats({required this.date, required this.seconds});

  final DateTime date;
  final int seconds;

  Duration get duration => Duration(seconds: seconds);
}

/// 按本地自然日、书籍和小时聚合的听书统计。
class ListeningStatsStore extends ChangeNotifier {
  ListeningStatsStore([this._prefs]) {
    _load();
  }

  final SharedPreferences? _prefs;

  static const String storageKey = 'listening_stats_v1';
  static const int maxRecordSeconds = 15;
  static const int maxDays = 400;
  static const Duration persistInterval = Duration(seconds: 5);

  final Map<String, _ListeningBucket> _buckets = <String, _ListeningBucket>{};

  DateTime? _lastPersistAt;
  Timer? _persistTimer;
  bool _dirty = false;

  int get totalSeconds => _buckets.values.fold<int>(
    0,
    (int total, _ListeningBucket bucket) => total + bucket.seconds,
  );

  Duration get totalDuration => Duration(seconds: totalSeconds);

  /// 按累计时长降序排列；时长相同时按书名和 id 保证顺序稳定。
  List<BookListeningStats> get bookRanking {
    final Map<String, List<_ListeningBucket>> byBook =
        <String, List<_ListeningBucket>>{};
    for (final _ListeningBucket bucket in _buckets.values) {
      byBook.putIfAbsent(bucket.bookId, () => <_ListeningBucket>[]).add(bucket);
    }

    final List<BookListeningStats> result = <BookListeningStats>[];
    for (final MapEntry<String, List<_ListeningBucket>> entry
        in byBook.entries) {
      final List<_ListeningBucket> buckets = entry.value
        ..sort(_ListeningBucket.compareChronologically);
      String title = '';
      String coverUrl = '';
      for (final _ListeningBucket bucket in buckets) {
        if (bucket.title.isNotEmpty) title = bucket.title;
        if (bucket.coverUrl.isNotEmpty) coverUrl = bucket.coverUrl;
      }
      result.add(
        BookListeningStats(
          bookId: entry.key,
          title: title,
          coverUrl: coverUrl,
          seconds: buckets.fold<int>(
            0,
            (int total, _ListeningBucket bucket) => total + bucket.seconds,
          ),
        ),
      );
    }
    result.sort((BookListeningStats a, BookListeningStats b) {
      final int bySeconds = b.seconds.compareTo(a.seconds);
      if (bySeconds != 0) return bySeconds;
      final int byTitle = a.title.compareTo(b.title);
      return byTitle != 0 ? byTitle : a.bookId.compareTo(b.bookId);
    });
    return List<BookListeningStats>.unmodifiable(result);
  }

  /// 索引 0～23 分别表示当地时间的 0～23 点。
  List<int> get hourlyDistribution {
    final List<int> result = List<int>.filled(24, 0);
    for (final _ListeningBucket bucket in _buckets.values) {
      result[bucket.hour] += bucket.seconds;
    }
    return List<int>.unmodifiable(result);
  }

  /// 索引 0～6 分别表示星期一至星期日。
  List<int> get weekdayDistribution {
    final List<int> result = List<int>.filled(7, 0);
    for (final _ListeningBucket bucket in _buckets.values) {
      final DateTime date = _parseDateKey(bucket.day)!;
      result[date.weekday - 1] += bucket.seconds;
    }
    return List<int>.unmodifiable(result);
  }

  /// 到今天（或今天尚未收听时到昨天）为止连续收听的自然日数。
  int get consecutiveDays {
    final Set<String> activeDays = _secondsByDay().entries
        .where((MapEntry<String, int> entry) => entry.value > 0)
        .map((MapEntry<String, int> entry) => entry.key)
        .toSet();
    if (activeDays.isEmpty) return 0;

    DateTime cursor = _dayOnly(DateTime.now());
    if (!activeDays.contains(_dateKey(cursor))) {
      cursor = _addDays(cursor, -1);
    }
    var days = 0;
    while (activeDays.contains(_dateKey(cursor))) {
      days += 1;
      cursor = _addDays(cursor, -1);
    }
    return days;
  }

  /// 最近 12 个完整自然周，共 84 天，按时间升序排列。
  ///
  /// 第一列从 11 周前的周一开始，最后一列在本周日结束，便于直接画成
  /// 7 行 12 列的热力图；尚未到来的日期 seconds 为 0。
  List<DailyListeningStats> get recent12Weeks {
    final Map<String, int> byDay = _secondsByDay();
    final DateTime today = _dayOnly(DateTime.now());
    final DateTime thisMonday = _addDays(today, 1 - today.weekday);
    final DateTime firstDay = _addDays(thisMonday, -11 * 7);
    return List<DailyListeningStats>.unmodifiable(
      List<DailyListeningStats>.generate(84, (int index) {
        final DateTime date = _addDays(firstDay, index);
        return DailyListeningStats(
          date: date,
          seconds: byDay[_dateKey(date)] ?? 0,
        );
      }),
    );
  }

  /// 记录真实收听时长，而不是播放进度差。
  ///
  /// 每次最多接受 15 秒，避免播放器 UI 的重复通知造成跳变。小于 1 秒的
  /// 正数无法形成整秒统计，会和零、负数一样被忽略。
  void recordListening({
    required Book book,
    required String chapterId,
    required Duration elapsed,
    DateTime? at,
  }) {
    if (elapsed <= Duration.zero) return;
    final int elapsedSeconds = elapsed.inSeconds;
    if (elapsedSeconds <= 0) return;
    final int seconds = elapsedSeconds > maxRecordSeconds
        ? maxRecordSeconds
        : elapsedSeconds;
    final DateTime localTime = (at ?? DateTime.now()).toLocal();
    final DateTime date = _dayOnly(localTime);
    final String day = _dateKey(date);
    final _ListeningBucket incoming = _ListeningBucket(
      day: day,
      bookId: book.id,
      hour: localTime.hour,
      seconds: seconds,
      title: book.title,
      coverUrl: book.coverUrl,
    );
    _merge(incoming);
    _prune();
    _persistThrottled();
    notifyListeners();
  }

  /// 导出可再次导入并合并的 JSON 快照。
  String exportJson() {
    final List<_ListeningBucket> buckets = _buckets.values.toList()
      ..sort((_ListeningBucket a, _ListeningBucket b) {
        final int byDay = a.day.compareTo(b.day);
        if (byDay != 0) return byDay;
        final int byBook = a.bookId.compareTo(b.bookId);
        return byBook != 0 ? byBook : a.hour.compareTo(b.hour);
      });
    return jsonEncode(<String, dynamic>{
      'version': 1,
      'records': buckets
          .map((_ListeningBucket bucket) => bucket.toJson())
          .toList(),
    });
  }

  /// 导入并累加统计；同一天的同一本书、同一小时会合并。
  ///
  /// 非法 JSON 或结构不符时返回 false，已有数据保持不变。单条坏记录会被
  /// 跳过，不影响同文件中的其他有效记录。
  bool importJson(String raw) {
    final List<_ListeningBucket>? imported = _decode(raw);
    if (imported == null) return false;
    if (imported.isNotEmpty) {
      for (final _ListeningBucket bucket in imported) {
        _merge(bucket);
      }
      _prune();
      _persistNow();
      notifyListeners();
    }
    return true;
  }

  /// 立即写入待保存数据，并取消尚未触发的补写任务。
  void flush() {
    _persistTimer?.cancel();
    _persistTimer = null;
    if (_dirty) _persistNow();
  }

  @override
  void dispose() {
    flush();
    super.dispose();
  }

  void _load() {
    final String? raw = _prefs?.getString(storageKey);
    if (raw == null || raw.isEmpty) return;
    final List<_ListeningBucket>? stored = _decode(raw);
    if (stored == null) return;
    for (final _ListeningBucket bucket in stored) {
      _merge(bucket);
    }
    _prune();
  }

  List<_ListeningBucket>? _decode(String raw) {
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final dynamic records = decoded['records'];
      if (records is! List<dynamic>) return null;
      final List<_ListeningBucket> result = <_ListeningBucket>[];
      for (final dynamic record in records) {
        final _ListeningBucket? bucket = _ListeningBucket.tryFromJson(record);
        if (bucket != null) result.add(bucket);
      }
      return result;
    } catch (error) {
      debugPrint('读取听书统计失败，已安全忽略：$error');
      return null;
    }
  }

  void _merge(_ListeningBucket incoming) {
    final String key = _bucketKey(incoming.day, incoming.bookId, incoming.hour);
    final _ListeningBucket? current = _buckets[key];
    if (current == null) {
      _buckets[key] = incoming;
      return;
    }
    current.seconds += incoming.seconds;
    if (incoming.title.isNotEmpty) current.title = incoming.title;
    if (incoming.coverUrl.isNotEmpty) current.coverUrl = incoming.coverUrl;
  }

  Map<String, int> _secondsByDay() {
    final Map<String, int> result = <String, int>{};
    for (final _ListeningBucket bucket in _buckets.values) {
      result.update(
        bucket.day,
        (int seconds) => seconds + bucket.seconds,
        ifAbsent: () => bucket.seconds,
      );
    }
    return result;
  }

  void _prune() {
    final List<String> days = _buckets.values
        .map((_ListeningBucket bucket) => bucket.day)
        .toSet()
        .toList();
    if (days.length <= maxDays) return;
    days.sort();
    final Set<String> expired = days.take(days.length - maxDays).toSet();
    _buckets.removeWhere(
      (String key, _ListeningBucket bucket) => expired.contains(bucket.day),
    );
  }

  void _persistThrottled() {
    if (_prefs == null) return;
    _dirty = true;
    final DateTime now = DateTime.now();
    final Duration sinceLast = _lastPersistAt == null
        ? persistInterval
        : now.difference(_lastPersistAt!);
    // 新 Store 的第一次记录立即落盘，短暂收听不要求调用者额外 flush。
    if (_lastPersistAt == null || sinceLast >= persistInterval) {
      _persistNow();
      return;
    }
    if (_persistTimer?.isActive ?? false) return;
    _persistTimer = Timer(persistInterval - sinceLast, () {
      _persistTimer = null;
      if (_dirty) _persistNow();
    });
  }

  void _persistNow() {
    _persistTimer?.cancel();
    _persistTimer = null;
    final SharedPreferences? prefs = _prefs;
    if (prefs == null) return;
    unawaited(prefs.setString(storageKey, exportJson()));
    _lastPersistAt = DateTime.now();
    _dirty = false;
  }

  static String _bucketKey(String day, String bookId, int hour) =>
      '$day\u0000$bookId\u0000$hour';

  static DateTime _dayOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  static DateTime _addDays(DateTime value, int days) =>
      DateTime(value.year, value.month, value.day + days);

  static String _dateKey(DateTime value) {
    final String month = value.month.toString().padLeft(2, '0');
    final String day = value.day.toString().padLeft(2, '0');
    return '${value.year.toString().padLeft(4, '0')}-$month-$day';
  }

  static DateTime? _parseDateKey(String value) {
    final DateTime? parsed = DateTime.tryParse(value);
    if (parsed == null || _dateKey(parsed) != value) return null;
    return DateTime(parsed.year, parsed.month, parsed.day);
  }
}

class _ListeningBucket {
  _ListeningBucket({
    required this.day,
    required this.bookId,
    required this.hour,
    required this.seconds,
    required this.title,
    required this.coverUrl,
  });

  final String day;
  final String bookId;
  final int hour;
  int seconds;
  String title;
  String coverUrl;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'date': day,
    'bookId': bookId,
    'hour': hour,
    'seconds': seconds,
    'title': title,
    'coverUrl': coverUrl,
  };

  static _ListeningBucket? tryFromJson(dynamic value) {
    if (value is! Map<String, dynamic>) return null;
    try {
      final dynamic rawDate = value['date'];
      final dynamic rawBookId = value['bookId'];
      final dynamic rawHour = value['hour'];
      final dynamic rawSeconds = value['seconds'];
      if (rawDate is! String ||
          rawBookId is! String ||
          rawHour is! num ||
          rawSeconds is! num) {
        return null;
      }
      final DateTime? date = ListeningStatsStore._parseDateKey(rawDate);
      final int hour = rawHour.toInt();
      final int seconds = rawSeconds.toInt();
      if (date == null ||
          hour < 0 ||
          hour > 23 ||
          rawHour != hour ||
          seconds <= 0 ||
          rawSeconds != seconds) {
        return null;
      }
      return _ListeningBucket(
        day: rawDate,
        bookId: rawBookId,
        hour: hour,
        seconds: seconds,
        title: value['title'] is String ? value['title'] as String : '',
        coverUrl: value['coverUrl'] is String
            ? value['coverUrl'] as String
            : '',
      );
    } catch (_) {
      return null;
    }
  }

  static int compareChronologically(_ListeningBucket a, _ListeningBucket b) {
    final int byDay = a.day.compareTo(b.day);
    return byDay != 0 ? byDay : a.hour.compareTo(b.hour);
  }
}
