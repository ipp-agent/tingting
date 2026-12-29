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
      updatedAt: _dateTimeValue(json['updatedAt']) ?? _epoch,
    );
  }
}

/// 一本书中某一集自己的收听位置，与“最近收听”记录相互独立。
class ChapterProgress {
  const ChapterProgress({
    required this.bookId,
    required this.chapterId,
    required this.position,
    required this.updatedAt,
    this.chapterTitle = '',
    this.chapterDuration = Duration.zero,
  });

  final String bookId;
  final String chapterId;
  final String chapterTitle;
  final Duration chapterDuration;
  final Duration position;
  final DateTime updatedAt;

  double? get progress {
    final int total = chapterDuration.inMilliseconds;
    if (total <= 0) return null;
    return (position.inMilliseconds / total).clamp(0.0, 1.0);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'bookId': bookId,
    'chapterId': chapterId,
    'chapterTitle': chapterTitle,
    'chapterDurationMs': chapterDuration.inMilliseconds,
    'positionMs': position.inMilliseconds,
    'updatedAt': updatedAt.millisecondsSinceEpoch,
  };

  factory ChapterProgress.fromJson(
    Map<String, dynamic> json, {
    String bookId = '',
    String chapterId = '',
  }) {
    return ChapterProgress(
      bookId: json['bookId'] as String? ?? bookId,
      chapterId: json['chapterId'] as String? ?? chapterId,
      chapterTitle: json['chapterTitle'] as String? ?? '',
      chapterDuration: Duration(
        milliseconds: (json['chapterDurationMs'] as num?)?.toInt() ?? 0,
      ),
      position: Duration(
        milliseconds: (json['positionMs'] as num?)?.toInt() ?? 0,
      ),
      updatedAt: _dateTimeValue(json['updatedAt']) ?? _epoch,
    );
  }
}

/// 用户为某一集的某个位置添加的书签。
class Bookmark {
  const Bookmark({
    required this.id,
    required this.bookId,
    required this.chapterId,
    required this.chapterTitle,
    required this.position,
    required this.note,
    required this.createdAt,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? createdAt;

  final String id;
  final String bookId;
  final String chapterId;
  final String chapterTitle;
  final Duration position;
  final String note;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'bookId': bookId,
    'chapterId': chapterId,
    'chapterTitle': chapterTitle,
    'positionMs': position.inMilliseconds,
    'note': note,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'updatedAt': updatedAt.millisecondsSinceEpoch,
  };

  factory Bookmark.fromJson(Map<String, dynamic> json) {
    final DateTime createdAt = _dateTimeValue(json['createdAt']) ?? _epoch;
    return Bookmark(
      id: json['id'] as String? ?? '',
      bookId: json['bookId'] as String? ?? '',
      chapterId: json['chapterId'] as String? ?? '',
      chapterTitle: json['chapterTitle'] as String? ?? '',
      position: Duration(
        milliseconds: (json['positionMs'] as num?)?.toInt() ?? 0,
      ),
      note: json['note'] as String? ?? '',
      createdAt: createdAt,
      updatedAt: _dateTimeValue(json['updatedAt']) ?? createdAt,
    );
  }
}

final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

DateTime? _dateTimeValue(Object? value) {
  if (value is DateTime) return value.toUtc();
  if (value is String) {
    final String text = value.trim();
    final num? numeric = num.tryParse(text);
    if (numeric == null) return DateTime.tryParse(text)?.toUtc();
    value = numeric;
  }
  if (value is! num || !value.isFinite) return null;
  return DateTime.fromMillisecondsSinceEpoch(value.toInt(), isUtc: true);
}

Map<String, dynamic>? _jsonObject(Object? value) {
  if (value is! Map) return null;
  final Map<String, dynamic> result = <String, dynamic>{};
  for (final MapEntry<dynamic, dynamic> entry in value.entries) {
    if (entry.key is! String) return null;
    result[entry.key as String] = entry.value;
  }
  return result;
}

class _LibraryDeletion {
  const _LibraryDeletion({
    required this.collection,
    required this.targetId,
    required this.deletedAt,
  });

  static const Set<String> collections = <String>{
    'favorites',
    'history',
    'chapterPositions',
    'bookmarks',
  };

  final String? collection;
  final String targetId;
  final DateTime deletedAt;

  String get key => '${collection ?? '*'}:$targetId';
  String get exportKey =>
      collection == null ? targetId : '$collection:$targetId';

  Map<String, dynamic> toJson() => <String, dynamic>{
    'deletedAt': deletedAt.toUtc().toIso8601String(),
    'targetId': targetId,
    if (collection != null) 'collection': collection,
  };

  static _LibraryDeletion? parse(String sourceKey, Object? rawValue) {
    final Map<String, dynamic>? value = _jsonObject(rawValue);
    final DateTime? deletedAt = _dateTimeValue(value?['deletedAt']);
    if (value == null || deletedAt == null) return null;

    String? collection = value['collection'] is String
        ? value['collection'] as String
        : null;
    if (collection != null && !collections.contains(collection)) return null;
    String? targetId;
    for (final String key in const <String>['targetId', 'recordId', 'id']) {
      if (value[key] is String && (value[key] as String).isNotEmpty) {
        targetId = value[key] as String;
        break;
      }
    }

    String keyId = sourceKey;
    final int colon = sourceKey.indexOf(':');
    final int slash = sourceKey.indexOf('/');
    final int split = colon < 0
        ? slash
        : slash < 0
        ? colon
        : colon < slash
        ? colon
        : slash;
    if (split > 0 && collections.contains(sourceKey.substring(0, split))) {
      final String prefix = sourceKey.substring(0, split);
      if (collection == null || collection == prefix) {
        collection ??= prefix;
        keyId = sourceKey.substring(split + 1);
      }
    }
    targetId ??= keyId;
    if (targetId.isEmpty) return null;
    return _LibraryDeletion(
      collection: collection,
      targetId: targetId,
      deletedAt: deletedAt,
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
  static const String _kChapterProgress = 'chapter_progress_v1';
  static const String _kBookmarks = 'bookmarks_v1';
  static const String _kMetadata = 'book_metadata_v1';
  static const String _kDeletions = 'library_sync_deletions_v1';

  /// 进度写盘的最小间隔：播放中大约每 200ms 会通知一次位置，如果每次都
  /// 序列化整份历史写进 SharedPreferences，UI 线程会被拖慢。
  static const Duration persistInterval = Duration(seconds: 10);

  /// 位置变化通知 UI 的最小间隔。
  static const Duration notifyInterval = Duration(seconds: 2);

  /// 历史记录上限，超出的按最后收听时间淘汰。
  static const int maxHistory = 80;

  List<Book> _favorites = <Book>[];
  Map<String, DateTime> _favoriteUpdatedAt = <String, DateTime>{};
  Map<String, LibraryEntry> _history = <String, LibraryEntry>{};
  Map<String, Map<String, ChapterProgress>> _chapterProgress =
      <String, Map<String, ChapterProgress>>{};
  List<Bookmark> _bookmarks = <Bookmark>[];
  Map<String, Book> _metadata = <String, Book>{};
  Map<String, _LibraryDeletion> _deletions = <String, _LibraryDeletion>{};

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

  /// 全部书签，按添加时间倒序排列。
  List<Bookmark> get bookmarks {
    final List<Bookmark> items = List<Bookmark>.of(_bookmarks)
      ..sort((Bookmark a, Bookmark b) => b.createdAt.compareTo(a.createdAt));
    return List<Bookmark>.unmodifiable(items);
  }

  void _load() {
    _loadDeletions();
    _loadHistory();
    _loadMetadata();
    _loadChapterProgress();
    _loadBookmarks();
    _loadFavorites();
  }

  void _loadFavorites() {
    _favorites = <Book>[];
    _favoriteUpdatedAt = <String, DateTime>{};
    final String raw = _prefs.getString(_kFavorites) ?? '';
    if (raw.isEmpty) return;
    var migrated = false;
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! List) return;
      for (final dynamic value in decoded) {
        try {
          final Map<String, dynamic>? json = _jsonObject(value);
          if (json == null) continue;
          final Map<String, dynamic> bookJson =
              _jsonObject(json['book']) ?? json;
          final Book book = Book.fromJson(bookJson);
          if (book.id.isEmpty || isFavorite(book.id)) continue;
          final DateTime? savedTime = _dateTimeValue(json['updatedAt']);
          final DateTime updatedAt =
              savedTime ?? _history[book.id]?.updatedAt ?? _epoch;
          if (savedTime == null) migrated = true;
          if (!_isDeleted('favorites', book.id, updatedAt)) {
            _favorites.add(book);
            _favoriteUpdatedAt[book.id] = updatedAt;
          }
        } catch (error) {
          debugPrint('跳过损坏的收藏记录：$error');
        }
      }
      if (migrated) _persistFavorites();
    } catch (error) {
      debugPrint('读取收藏失败：$error');
      _favorites = <Book>[];
      _favoriteUpdatedAt = <String, DateTime>{};
    }
  }

  void _loadDeletions() {
    _deletions = <String, _LibraryDeletion>{};
    final String raw = _prefs.getString(_kDeletions) ?? '';
    if (raw.isEmpty) return;
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      decoded.forEach((dynamic key, dynamic value) {
        if (key is! String) return;
        final _LibraryDeletion? deletion = _LibraryDeletion.parse(key, value);
        if (deletion != null) _mergeDeletion(deletion);
      });
    } catch (error) {
      debugPrint('读取本地同步墓碑失败：$error');
      _deletions = <String, _LibraryDeletion>{};
    }
  }

  void _loadHistory() {
    final String raw = _prefs.getString(_kHistory) ?? '';
    _history = <String, LibraryEntry>{};
    if (raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      decoded.forEach((String key, dynamic value) {
        // 单条坏掉只丢这一条，不要把全部历史清空。
        try {
          _history[key] = LibraryEntry.fromJson(value as Map<String, dynamic>);
        } catch (error) {
          debugPrint('跳过损坏的历史记录 $key：$error');
        }
      });
      _history.removeWhere(
        (String key, LibraryEntry entry) =>
            _isDeleted('history', key, entry.updatedAt),
      );
    } catch (error) {
      debugPrint('读取历史记录失败：$error');
      _history = <String, LibraryEntry>{};
    }
  }

  void _loadMetadata() {
    final String raw = _prefs.getString(_kMetadata) ?? '';
    _metadata = <String, Book>{};
    if (raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      decoded.forEach((String key, dynamic value) {
        try {
          _metadata[key] = Book.fromJson(value as Map<String, dynamic>);
        } catch (error) {
          debugPrint('跳过损坏的书籍元数据 $key：$error');
        }
      });
    } catch (error) {
      debugPrint('读取书籍元数据失败：$error');
      _metadata = <String, Book>{};
    }
  }

  void _loadChapterProgress() {
    final String raw = _prefs.getString(_kChapterProgress) ?? '';
    _chapterProgress = <String, Map<String, ChapterProgress>>{};
    if (raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        decoded.forEach((String bookId, dynamic chapters) {
          if (chapters is! Map) return;
          final Map<String, ChapterProgress> items =
              <String, ChapterProgress>{};
          chapters.forEach((dynamic chapterId, dynamic value) {
            try {
              final ChapterProgress progress = ChapterProgress.fromJson(
                value as Map<String, dynamic>,
                bookId: bookId,
                chapterId: '$chapterId',
              );
              if (progress.bookId.isNotEmpty && progress.chapterId.isNotEmpty) {
                items[progress.chapterId] = progress;
              }
            } catch (error) {
              debugPrint('跳过损坏的章节进度 $bookId/$chapterId：$error');
            }
          });
          if (items.isNotEmpty) _chapterProgress[bookId] = items;
        });
      } catch (error) {
        debugPrint('读取章节进度失败：$error');
        _chapterProgress = <String, Map<String, ChapterProgress>>{};
      }
    }

    // 旧版本只有最近收听记录。把其中的位置迁移为逐集进度，升级后不会丢失
    // 上次收听位置；新存储一旦存在则优先使用新值。
    for (final MapEntry<String, LibraryEntry> entry in _history.entries) {
      final LibraryEntry recent = entry.value;
      if (recent.chapterId.isEmpty) continue;
      final Map<String, ChapterProgress> items = _chapterProgress.putIfAbsent(
        entry.key,
        () => <String, ChapterProgress>{},
      );
      items.putIfAbsent(
        recent.chapterId,
        () => ChapterProgress(
          bookId: entry.key,
          chapterId: recent.chapterId,
          chapterTitle: recent.chapterTitle,
          chapterDuration: recent.chapterDuration,
          position: recent.position,
          updatedAt: recent.updatedAt,
        ),
      );
    }
    for (final MapEntry<String, Map<String, ChapterProgress>> book
        in _chapterProgress.entries) {
      book.value.removeWhere(
        (String chapterId, ChapterProgress progress) => _isDeleted(
          'chapterPositions',
          _chapterPositionKey(book.key, chapterId),
          progress.updatedAt,
        ),
      );
    }
    _chapterProgress.removeWhere(
      (String bookId, Map<String, ChapterProgress> items) => items.isEmpty,
    );
  }

  void _loadBookmarks() {
    final String raw = _prefs.getString(_kBookmarks) ?? '';
    _bookmarks = <Bookmark>[];
    if (raw.isEmpty) return;
    try {
      final List<dynamic> decoded = jsonDecode(raw) as List<dynamic>;
      for (final dynamic value in decoded) {
        try {
          final Bookmark bookmark = Bookmark.fromJson(
            value as Map<String, dynamic>,
          );
          if (bookmark.id.isNotEmpty &&
              !_bookmarks.any((Bookmark item) => item.id == bookmark.id) &&
              !_isDeleted('bookmarks', bookmark.id, bookmark.updatedAt)) {
            _bookmarks.add(bookmark);
          }
        } catch (error) {
          debugPrint('跳过损坏的书签：$error');
        }
      }
    } catch (error) {
      debugPrint('读取书签失败：$error');
      _bookmarks = <Bookmark>[];
    }
  }

  bool isFavorite(String bookId) =>
      _favorites.any((Book book) => book.id == bookId);

  void toggleFavorite(Book book) {
    if (book.id.isEmpty) return;
    final DateTime now = _newRecordTime('favorites', book.id);
    if (isFavorite(book.id)) {
      _favorites = _favorites.where((Book b) => b.id != book.id).toList();
      _favoriteUpdatedAt.remove(book.id);
      _recordDeletion('favorites', book.id, now);
      _persistDeletions();
    } else {
      // 收藏只需要展示信息；目录可能上千集，整本序列化会拖慢主线程。
      _favorites = <Book>[..._favorites, _snapshot(applyMetadata(book))];
      _favoriteUpdatedAt[book.id] = now;
    }
    _persistFavorites();
    notifyListeners();
  }

  LibraryEntry? entryFor(String bookId) => _history[bookId];

  /// 某一集最后保存的位置；没有记录时返回 [Duration.zero]。
  Duration positionFor(String bookId, String chapterId) {
    return _chapterProgress[bookId]?[chapterId]?.position ?? Duration.zero;
  }

  /// 某一集完整的进度信息；没有记录时返回 null。
  ChapterProgress? chapterProgress(String bookId, String chapterId) {
    return _chapterProgress[bookId]?[chapterId];
  }

  /// 记录进度。内存里立即更新，落盘与 UI 通知都做了节流；调用 [flush]
  /// 可以强制落盘（暂停、切章、退出前）。
  void saveProgress(
    Book book,
    Chapter chapter,
    Duration position, {
    bool notify = true,
  }) {
    if (book.id.isEmpty || chapter.id.isEmpty) return;
    final LibraryEntry? existing = _history[book.id];
    final ChapterProgress? existingChapter = chapterProgress(
      book.id,
      chapter.id,
    );
    final bool sameChapter =
        existing != null && existing.chapterId == chapter.id;
    if (sameChapter &&
        existingChapter != null &&
        (existing.position - position).inMilliseconds.abs() < 1000 &&
        (existingChapter.position - position).inMilliseconds.abs() < 1000) {
      return;
    }

    DateTime now = _newRecordTime('history', book.id);
    final DateTime chapterTime = _newRecordTime(
      'chapterPositions',
      _chapterPositionKey(book.id, chapter.id),
    );
    if (chapterTime.isAfter(now)) now = chapterTime;
    final Book snapshot = _snapshot(applyMetadata(book));
    _history[book.id] = LibraryEntry(
      book: snapshot,
      chapterId: chapter.id,
      chapterTitle: chapter.title,
      chapterDuration: chapter.duration ?? Duration.zero,
      position: position,
      updatedAt: now,
    );
    final Map<String, ChapterProgress> items = _chapterProgress.putIfAbsent(
      book.id,
      () => <String, ChapterProgress>{},
    );
    items[chapter.id] = ChapterProgress(
      bookId: book.id,
      chapterId: chapter.id,
      chapterTitle: chapter.title,
      chapterDuration: chapter.duration ?? Duration.zero,
      position: position,
      updatedAt: now,
    );
    _prune();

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

  /// 立即把内存中的历史与逐集进度写入 SharedPreferences。
  void flush() {
    if (_dirty) _persist();
  }

  void removeHistory(String bookId) {
    if (bookId.isEmpty) return;
    final DateTime now = DateTime.now().toUtc();
    _recordDeletion('history', bookId, now);
    for (final String chapterId
        in _chapterProgress[bookId]?.keys ?? const <String>[]) {
      _recordDeletion(
        'chapterPositions',
        _chapterPositionKey(bookId, chapterId),
        now,
      );
    }
    _history.remove(bookId);
    _chapterProgress.remove(bookId);
    _persist();
    notifyListeners();
  }

  /// 清空全部收听记录及逐集位置（收藏、书签和编辑过的元数据不受影响）。
  void clearHistory() {
    if (_history.isEmpty && _chapterProgress.isEmpty) return;
    final DateTime now = DateTime.now().toUtc();
    final Set<String> bookIds = <String>{
      ..._history.keys,
      ..._chapterProgress.keys,
    };
    for (final String bookId in bookIds) {
      _recordDeletion('history', bookId, now);
      for (final String chapterId
          in _chapterProgress[bookId]?.keys ?? const <String>[]) {
        _recordDeletion(
          'chapterPositions',
          _chapterPositionKey(bookId, chapterId),
          now,
        );
      }
    }
    _history = <String, LibraryEntry>{};
    _chapterProgress = <String, Map<String, ChapterProgress>>{};
    _persist();
    notifyListeners();
  }

  /// 添加当前位置书签并立即持久化，返回新书签以便调用方继续使用其 id。
  Bookmark addBookmark(
    Book book,
    Chapter chapter,
    Duration position, {
    String note = '',
  }) {
    final DateTime now = DateTime.now();
    String id = 'bookmark-${now.microsecondsSinceEpoch}';
    int suffix = 0;
    while (_bookmarks.any((Bookmark bookmark) => bookmark.id == id)) {
      suffix += 1;
      id = 'bookmark-${now.microsecondsSinceEpoch}-$suffix';
    }
    final Bookmark bookmark = Bookmark(
      id: id,
      bookId: book.id,
      chapterId: chapter.id,
      chapterTitle: chapter.title,
      position: position,
      note: note,
      createdAt: now,
    );
    _bookmarks = <Bookmark>[bookmark, ..._bookmarks];
    _persistBookmarks();
    notifyListeners();
    return bookmark;
  }

  void removeBookmark(String id) {
    final int oldLength = _bookmarks.length;
    _bookmarks = _bookmarks
        .where((Bookmark bookmark) => bookmark.id != id)
        .toList();
    if (_bookmarks.length == oldLength) return;
    _recordDeletion('bookmarks', id, DateTime.now().toUtc());
    _persistBookmarks();
    _persistDeletions();
    notifyListeners();
  }

  /// 查询一本书的全部书签，按添加时间倒序排列。
  List<Bookmark> bookmarksFor(String bookId) {
    final List<Bookmark> items =
        _bookmarks
            .where((Bookmark bookmark) => bookmark.bookId == bookId)
            .toList()
          ..sort(
            (Bookmark a, Bookmark b) => b.createdAt.compareTo(a.createdAt),
          );
    return List<Bookmark>.unmodifiable(items);
  }

  /// 把收藏中属于 [from] 分类的书统一改名为 [to]。返回受影响的书籍数量。
  int renameFavoriteCategory(String from, String to) {
    final String source = from.trim();
    final String target = to.trim();
    if (target.isEmpty || source == target) return 0;
    int changed = 0;
    _favorites = _favorites.map((Book book) {
      final String category = book.category.trim();
      final String effective = category.isEmpty ? '未分类' : category;
      if (effective != source) return book;
      changed += 1;
      final Book updated = book.copyWith(category: target);
      _metadata[book.id] = _snapshot(updated);
      _favoriteUpdatedAt[book.id] = _newRecordTime('favorites', book.id);
      return _snapshot(updated);
    }).toList();
    if (changed == 0) return 0;
    _persistFavorites();
    _persistMetadata();
    notifyListeners();
    return changed;
  }

  /// 合并导入的收藏（按书籍 id 去重），返回新增数量。
  int importFavorites(List<Book> books) {
    final Set<String> existing = _favorites.map((Book book) => book.id).toSet();
    final List<Book> incoming = <Book>[];
    for (final Book book in books) {
      if (book.id.isEmpty || existing.contains(book.id)) continue;
      existing.add(book.id);
      incoming.add(_snapshot(applyMetadata(book)));
      _favoriteUpdatedAt[book.id] = _newRecordTime('favorites', book.id);
    }
    if (incoming.isEmpty) return 0;
    _favorites = <Book>[...incoming, ..._favorites];
    _persistFavorites();
    notifyListeners();
    return incoming.length;
  }

  /// 保存用户在详情页编辑的书籍信息，同时更新收藏和历史中的书本快照。
  ///
  /// 可直接传入已经 [Book.copyWith] 过的 [book]，也可用命名参数只覆盖少数字段。
  /// 演播放在 `extra['narrator']`，完本状态放在 `extra['completed']`。
  Book updateBookMetadata(
    Book book, {
    String? title,
    String? author,
    String? narrator,
    String? category,
    bool? completed,
    String? coverUrl,
  }) {
    final Book updated = book.copyWith(
      title: title?.trim(),
      author: author?.trim(),
      category: category?.trim(),
      coverUrl: coverUrl?.trim(),
      extra: <String, dynamic>{
        ...book.extra,
        if (narrator != null) 'narrator': narrator.trim(),
        'completed': ?completed,
      },
    );
    if (updated.id.isEmpty) return updated;

    final Book snapshot = _snapshot(updated);
    _metadata[updated.id] = snapshot;
    _favorites = _favorites
        .map((Book item) => item.id == updated.id ? snapshot : item)
        .toList();
    if (isFavorite(updated.id)) {
      _favoriteUpdatedAt[updated.id] = _newRecordTime('favorites', updated.id);
    }
    for (final MapEntry<String, LibraryEntry> item
        in _history.entries.toList()) {
      if (item.key != updated.id) continue;
      final LibraryEntry entry = item.value;
      _history[item.key] = LibraryEntry(
        book: snapshot,
        chapterId: entry.chapterId,
        chapterTitle: entry.chapterTitle,
        chapterDuration: entry.chapterDuration,
        position: entry.position,
        updatedAt: entry.updatedAt,
      );
    }
    _persistFavorites();
    _persistMetadata();
    _persist();
    notifyListeners();
    return updated;
  }

  /// 把本地编辑过的元数据套到书源返回的新目录上，不覆盖新章节目录。
  Book applyMetadata(Book book) {
    final Book? saved = _metadata[book.id];
    if (saved == null) return book;
    return book.copyWith(
      title: saved.title,
      author: saved.author,
      coverUrl: saved.coverUrl,
      category: saved.category,
      extra: <String, dynamic>{...book.extra, ...saved.extra},
    );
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
    final DateTime now = DateTime.now().toUtc();
    for (final String key in keys.take(_history.length - maxHistory)) {
      _recordDeletion('history', key, now);
      for (final String chapterId
          in _chapterProgress[key]?.keys ?? const <String>[]) {
        _recordDeletion(
          'chapterPositions',
          _chapterPositionKey(key, chapterId),
          now,
        );
      }
      _history.remove(key);
      _chapterProgress.remove(key);
    }
  }

  /// 导出完整的记录级同步快照；所有时间均为记录自身时间，而非导出时间。
  Map<String, dynamic> exportSyncSnapshot() => <String, dynamic>{
    'favorites': <dynamic>[
      for (final Book book in _favorites)
        <String, dynamic>{
          ...book.toJson(),
          'updatedAt':
              (_favoriteUpdatedAt[book.id] ?? _epoch).millisecondsSinceEpoch,
        },
    ],
    'history': <String, dynamic>{
      for (final MapEntry<String, LibraryEntry> entry in _history.entries)
        entry.key: entry.value.toJson(),
    },
    'chapterPositions': <String, dynamic>{
      for (final MapEntry<String, Map<String, ChapterProgress>> book
          in _chapterProgress.entries)
        for (final MapEntry<String, ChapterProgress> chapter
            in book.value.entries)
          _chapterPositionKey(book.key, chapter.key): chapter.value.toJson(),
    },
    'bookmarks': <dynamic>[
      for (final Bookmark bookmark in _bookmarks) bookmark.toJson(),
    ],
    'deletions': _deletionsToJson(),
  };

  /// 将合并结果按记录应用到本地。未出现在结果中的本地记录和墓碑都会保留。
  void applySyncSnapshot({
    List<dynamic>? favorites,
    Map<String, dynamic>? history,
    Map<String, dynamic>? chapterPositions,
    List<dynamic>? bookmarks,
    Map<String, dynamic>? deletions,
  }) {
    _mergeDeletions(deletions);

    final Map<String, Book> mergedFavorites = <String, Book>{
      for (final Book book in _favorites) book.id: book,
    };
    final Map<String, DateTime> favoriteTimes = Map<String, DateTime>.of(
      _favoriteUpdatedAt,
    );
    for (final dynamic value in favorites ?? const <dynamic>[]) {
      try {
        final Map<String, dynamic>? json = _jsonObject(value);
        if (json == null) continue;
        final Book book = Book.fromJson(_jsonObject(json['book']) ?? json);
        if (book.id.isEmpty) continue;
        final DateTime updatedAt =
            _dateTimeValue(json['updatedAt']) ??
            _dateTimeValue(json['createdAt']) ??
            _epoch;
        final DateTime? current = favoriteTimes[book.id];
        if (!mergedFavorites.containsKey(book.id) ||
            current == null ||
            !updatedAt.isBefore(current)) {
          mergedFavorites[book.id] = _snapshot(book);
          favoriteTimes[book.id] = updatedAt;
        }
      } catch (error) {
        debugPrint('跳过损坏的同步收藏：$error');
      }
    }
    _favorites = <Book>[];
    _favoriteUpdatedAt = <String, DateTime>{};
    for (final MapEntry<String, Book> entry in mergedFavorites.entries) {
      final DateTime updatedAt = favoriteTimes[entry.key] ?? _epoch;
      if (_isDeleted('favorites', entry.key, updatedAt)) continue;
      _favorites.add(entry.value);
      _favoriteUpdatedAt[entry.key] = updatedAt;
    }

    final Map<String, LibraryEntry> mergedHistory =
        Map<String, LibraryEntry>.of(_history);
    for (final MapEntry<String, dynamic> item
        in history?.entries ?? const <MapEntry<String, dynamic>>[]) {
      try {
        final Map<String, dynamic>? json = _jsonObject(item.value);
        if (json == null) continue;
        final LibraryEntry entry = LibraryEntry.fromJson(json);
        final String bookId = entry.book.id.isNotEmpty
            ? entry.book.id
            : item.key;
        if (bookId.isEmpty) continue;
        final LibraryEntry? current = mergedHistory[bookId];
        if (current == null || !entry.updatedAt.isBefore(current.updatedAt)) {
          mergedHistory[bookId] = entry;
        }
      } catch (error) {
        debugPrint('跳过损坏的同步历史 ${item.key}：$error');
      }
    }
    mergedHistory.removeWhere(
      (String bookId, LibraryEntry entry) =>
          _isDeleted('history', bookId, entry.updatedAt),
    );
    _history = mergedHistory;

    final Map<String, ChapterProgress> mergedPositions =
        <String, ChapterProgress>{
          for (final MapEntry<String, Map<String, ChapterProgress>> book
              in _chapterProgress.entries)
            for (final MapEntry<String, ChapterProgress> chapter
                in book.value.entries)
              _chapterPositionKey(book.key, chapter.key): chapter.value,
        };
    for (final MapEntry<String, dynamic> item
        in chapterPositions?.entries ?? const <MapEntry<String, dynamic>>[]) {
      try {
        final Map<String, dynamic>? json = _jsonObject(item.value);
        if (json == null) continue;
        String bookId = json['bookId'] as String? ?? '';
        String chapterId = json['chapterId'] as String? ?? '';
        if (bookId.isEmpty || chapterId.isEmpty) {
          final int split = item.key.lastIndexOf('/');
          if (split > 0 && split < item.key.length - 1) {
            bookId = item.key.substring(0, split);
            chapterId = item.key.substring(split + 1);
          }
        }
        final ChapterProgress progress = ChapterProgress.fromJson(
          json,
          bookId: bookId,
          chapterId: chapterId,
        );
        if (progress.bookId.isEmpty || progress.chapterId.isEmpty) continue;
        final String key = _chapterPositionKey(
          progress.bookId,
          progress.chapterId,
        );
        final ChapterProgress? current = mergedPositions[key];
        if (current == null ||
            !progress.updatedAt.isBefore(current.updatedAt)) {
          mergedPositions[key] = progress;
        }
      } catch (error) {
        debugPrint('跳过损坏的同步章节进度 ${item.key}：$error');
      }
    }
    mergedPositions.removeWhere(
      (String key, ChapterProgress progress) =>
          _isDeleted('chapterPositions', key, progress.updatedAt),
    );
    _chapterProgress = <String, Map<String, ChapterProgress>>{};
    for (final MapEntry<String, ChapterProgress> entry
        in mergedPositions.entries) {
      _chapterProgress.putIfAbsent(
        entry.value.bookId,
        () => <String, ChapterProgress>{},
      )[entry.value.chapterId] = entry.value;
    }

    final Map<String, Bookmark> mergedBookmarks = <String, Bookmark>{
      for (final Bookmark bookmark in _bookmarks) bookmark.id: bookmark,
    };
    for (final dynamic value in bookmarks ?? const <dynamic>[]) {
      try {
        final Map<String, dynamic>? json = _jsonObject(value);
        if (json == null) continue;
        final Bookmark bookmark = Bookmark.fromJson(json);
        if (bookmark.id.isEmpty) continue;
        final Bookmark? current = mergedBookmarks[bookmark.id];
        if (current == null ||
            !bookmark.updatedAt.isBefore(current.updatedAt)) {
          mergedBookmarks[bookmark.id] = bookmark;
        }
      } catch (error) {
        debugPrint('跳过损坏的同步书签：$error');
      }
    }
    mergedBookmarks.removeWhere(
      (String id, Bookmark bookmark) =>
          _isDeleted('bookmarks', id, bookmark.updatedAt),
    );
    _bookmarks = mergedBookmarks.values.toList();

    _persistFavorites();
    _persist();
    _persistBookmarks();
    notifyListeners();
  }

  DateTime? favoriteUpdatedAt(String bookId) => _favoriteUpdatedAt[bookId];

  static String _chapterPositionKey(String bookId, String chapterId) =>
      '$bookId/$chapterId';

  DateTime _newRecordTime(String collection, String targetId) {
    DateTime now = DateTime.now().toUtc();
    for (final String key in <String>['$collection:$targetId', '*:$targetId']) {
      final _LibraryDeletion? deletion = _deletions[key];
      if (deletion != null && !now.isAfter(deletion.deletedAt)) {
        now = deletion.deletedAt.add(const Duration(milliseconds: 1));
      }
    }
    return now;
  }

  bool _isDeleted(String collection, String targetId, DateTime updatedAt) {
    for (final String key in <String>['$collection:$targetId', '*:$targetId']) {
      final _LibraryDeletion? deletion = _deletions[key];
      if (deletion != null && !updatedAt.isAfter(deletion.deletedAt)) {
        return true;
      }
    }
    return false;
  }

  void _recordDeletion(String collection, String targetId, DateTime deletedAt) {
    if (targetId.isEmpty) return;
    _mergeDeletion(
      _LibraryDeletion(
        collection: collection,
        targetId: targetId,
        deletedAt: deletedAt.toUtc(),
      ),
    );
  }

  void _mergeDeletions(Map<String, dynamic>? values) {
    for (final MapEntry<String, dynamic> entry
        in values?.entries ?? const <MapEntry<String, dynamic>>[]) {
      final _LibraryDeletion? deletion = _LibraryDeletion.parse(
        entry.key,
        entry.value,
      );
      if (deletion != null) _mergeDeletion(deletion);
    }
  }

  void _mergeDeletion(_LibraryDeletion deletion) {
    final _LibraryDeletion? current = _deletions[deletion.key];
    if (current == null || deletion.deletedAt.isAfter(current.deletedAt)) {
      _deletions[deletion.key] = deletion;
    }
  }

  Map<String, dynamic> _deletionsToJson() => <String, dynamic>{
    for (final _LibraryDeletion deletion in _deletions.values)
      deletion.exportKey: deletion.toJson(),
  };

  void _persistFavorites() {
    _prefs.setString(
      _kFavorites,
      jsonEncode(<dynamic>[
        for (final Book book in _favorites)
          <String, dynamic>{
            ...book.toJson(),
            'updatedAt':
                (_favoriteUpdatedAt[book.id] ?? _epoch).millisecondsSinceEpoch,
          },
      ]),
    );
  }

  void _persistDeletions() {
    _prefs.setString(_kDeletions, jsonEncode(_deletionsToJson()));
  }

  void _persist() {
    _prefs.setString(
      _kHistory,
      jsonEncode(<String, dynamic>{
        for (final MapEntry<String, LibraryEntry> entry in _history.entries)
          entry.key: entry.value.toJson(),
      }),
    );
    _prefs.setString(
      _kChapterProgress,
      jsonEncode(<String, dynamic>{
        for (final MapEntry<String, Map<String, ChapterProgress>> book
            in _chapterProgress.entries)
          book.key: <String, dynamic>{
            for (final MapEntry<String, ChapterProgress> chapter
                in book.value.entries)
              chapter.key: chapter.value.toJson(),
          },
      }),
    );
    _persistDeletions();
    _lastPersistAt = DateTime.now();
    _dirty = false;
  }

  void _persistBookmarks() {
    _prefs.setString(
      _kBookmarks,
      jsonEncode(
        _bookmarks.map((Bookmark bookmark) => bookmark.toJson()).toList(),
      ),
    );
  }

  void _persistMetadata() {
    _prefs.setString(
      _kMetadata,
      jsonEncode(<String, dynamic>{
        for (final MapEntry<String, Book> item in _metadata.entries)
          item.key: item.value.toJson(),
      }),
    );
  }
}
