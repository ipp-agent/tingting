import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';

/// 一条收听记录。
///
/// 只保留续播真正需要的信息（章节 id / 标题 / 时长 + 播放位置）。书本快照会
/// 剥掉章节目录——原来一个几百集的专辑，每次进度写入都要把整份章节目录重新
/// 序列化进 SharedPreferences，既慢又占空间。
class LibraryEntry {
  const LibraryEntry({
    required this.book,
    required this.chapterId,
    required this.position,
    required this.updatedAt,
    this.chapterTitle = '',
    this.chapterDuration = Duration.zero,
  });

  /// 精简过的书本快照：`chapters` 恒为空，其余字段与 [Book] 一致。
  final Book book;
  final String chapterId;
  final String chapterTitle;

  /// 当前章节总时长；未知时为 [Duration.zero]。
  final Duration chapterDuration;
  final Duration position;
  final DateTime updatedAt;

  /// 当前章节的收听进度（0~1）；时长未知时返回 null。
  double? get progress {
    final int total = chapterDuration.inMilliseconds;
    if (total <= 0) return null;
    return (position.inMilliseconds / total).clamp(0.0, 1.0);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'book': book.toJson(),
    'chapterId': chapterId,
    'chapterTitle': chapterTitle,
    'chapterDurationMs': chapterDuration.inMilliseconds,
    'positionMs': position.inMilliseconds,
    'updatedAt': updatedAt.millisecondsSinceEpoch,
  };

  factory LibraryEntry.fromJson(Map<String, dynamic> json) {
    final Book book = Book.fromJson(json['book'] as Map<String, dynamic>);
    final String chapterId = json['chapterId'] as String? ?? '';
    // 兼容 1.0.x 的历史数据：老格式把整本书（含章节）存了进来，没有标题
    // 和时长字段，这里从快照里补回来。
    Chapter? legacyChapter;
    for (final Chapter chapter in book.chapters) {
      if (chapter.id == chapterId) {
        legacyChapter = chapter;
        break;
      }
    }
    final dynamic rawDuration = json['chapterDurationMs'];
    final Duration duration = rawDuration is num
        ? Duration(milliseconds: rawDuration.toInt())
        : (legacyChapter?.duration ?? Duration.zero);
    return LibraryEntry(
      book: book,
      chapterId: chapterId,
      chapterTitle:
          json['chapterTitle'] as String? ?? legacyChapter?.title ?? '',
      chapterDuration: duration,
      position: Duration(
        milliseconds: (json['positionMs'] as num?)?.toInt() ?? 0,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        (json['updatedAt'] as num?)?.toInt() ?? 0,
      ),
    );
  }
}

class LibraryStore extends ChangeNotifier {
  LibraryStore(this._prefs) {
    _load();
  }

  final SharedPreferences _prefs;
  static const String _kFavorites = 'favorites_v1';
  static const String _kHistory = 'history_v1';

  /// 进度写盘的最小间隔：播放中大约每 200ms 会通知一次位置，如果每次都
  /// 序列化整份历史写进 SharedPreferences，UI 线程会被拖慢。
  static const Duration persistInterval = Duration(seconds: 10);

  /// 位置变化通知 UI 的最小间隔。
  static const Duration notifyInterval = Duration(seconds: 2);

  /// 历史记录上限，超出的按最后收听时间淘汰。
  static const int maxHistory = 80;

  List<Book> _favorites = <Book>[];
  Map<String, LibraryEntry> _history = <String, LibraryEntry>{};

  DateTime? _lastPersistAt;
  DateTime? _lastNotifyAt;
  bool _dirty = false;

  List<Book> get favorites => List<Book>.unmodifiable(_favorites);

  List<LibraryEntry> get history {
    final List<LibraryEntry> items = _history.values.toList()
      ..sort(
        (LibraryEntry a, LibraryEntry b) => b.updatedAt.compareTo(a.updatedAt),
      );
    return List<LibraryEntry>.unmodifiable(items);
  }

  void _load() {
    _favorites = Book.decodeList(_prefs.getString(_kFavorites) ?? '');
    final raw = _prefs.getString(_kHistory) ?? '';
    _history = <String, LibraryEntry>{};
    if (raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        decoded.forEach((String key, dynamic value) {
          // 单条坏掉只丢这一条，不要把全部历史清空。
          try {
            _history[key] = LibraryEntry.fromJson(
              value as Map<String, dynamic>,
            );
          } catch (error) {
            debugPrint('跳过损坏的历史记录 $key：$error');
          }
        });
      } catch (error) {
        debugPrint('读取历史记录失败：$error');
        _history = <String, LibraryEntry>{};
      }
    }
  }

  bool isFavorite(String bookId) =>
      _favorites.any((Book book) => book.id == bookId);

  void toggleFavorite(Book book) {
    if (isFavorite(book.id)) {
      _favorites = _favorites.where((Book b) => b.id != book.id).toList();
    } else {
      // 收藏只需要展示信息；目录可能上千集，整本序列化会拖慢主线程。
      _favorites = <Book>[..._favorites, _snapshot(book)];
    }
    _prefs.setString(_kFavorites, Book.encodeList(_favorites));
    notifyListeners();
  }

  LibraryEntry? entryFor(String bookId) => _history[bookId];

  /// 记录进度。内存里立即更新，落盘与 UI 通知都做了节流；调用 [flush]
  /// 可以强制落盘（暂停、切章、退出前）。
  void saveProgress(
    Book book,
    Chapter chapter,
    Duration position, {
    bool notify = true,
  }) {
    if (book.id.isEmpty || chapter.id.isEmpty) return;
    final existing = _history[book.id];
    final bool sameChapter =
        existing != null && existing.chapterId == chapter.id;
    if (sameChapter &&
        (existing.position - position).inMilliseconds.abs() < 1000) {
      return;
    }

    _history[book.id] = LibraryEntry(
      book: _snapshot(book),
      chapterId: chapter.id,
      chapterTitle: chapter.title,
      chapterDuration: chapter.duration ?? Duration.zero,
      position: position,
      updatedAt: DateTime.now(),
    );
    _prune();

    final DateTime now = DateTime.now();
    final bool forcePersist = !sameChapter || _lastPersistAt == null;
    if (forcePersist || now.difference(_lastPersistAt!) >= persistInterval) {
      _persist();
    } else {
      _dirty = true;
    }

    if (notify) {
      if (_lastNotifyAt == null ||
          now.difference(_lastNotifyAt!) >= notifyInterval) {
        _lastNotifyAt = now;
        notifyListeners();
      }
    }
  }

  /// 立即把内存中的历史写入 SharedPreferences。
  void flush() {
    if (_dirty) _persist();
  }

  void removeHistory(String bookId) {
    _history.remove(bookId);
    _persist();
    notifyListeners();
  }

  /// 清空全部收听记录（收藏不受影响）。
  void clearHistory() {
    if (_history.isEmpty) return;
    _history = <String, LibraryEntry>{};
    _persist();
    notifyListeners();
  }

  /// 收藏 / 历史里只留展示需要的字段，但把集数记在 extra 里，
  /// 列表仍能显示「共 N 集」，不用把整份目录落盘。
  Book _snapshot(Book book) => book.copyWith(
    chapters: const <Chapter>[],
    extra: <String, dynamic>{
      ...book.extra,
      if (book.chapters.isNotEmpty) 'chapterCount': book.chapters.length,
    },
  );

  void _prune() {
    if (_history.length <= maxHistory) return;
    final List<String> keys = _history.keys.toList()
      ..sort(
        (String a, String b) =>
            _history[a]!.updatedAt.compareTo(_history[b]!.updatedAt),
      );
    for (final String key in keys.take(_history.length - maxHistory)) {
      _history.remove(key);
    }
  }

  void _persist() {
    _prefs.setString(
      _kHistory,
      jsonEncode(<String, dynamic>{
        for (final MapEntry<String, LibraryEntry> entry in _history.entries)
          entry.key: entry.value.toJson(),
      }),
    );
    _lastPersistAt = DateTime.now();
    _dirty = false;
  }
}
