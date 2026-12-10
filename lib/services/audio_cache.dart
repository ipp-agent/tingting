import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models.dart';

/// 一集已缓存的音频。
class CachedChapter {
  const CachedChapter({
    required this.bookId,
    required this.chapterId,
    required this.title,
    required this.fileName,
    required this.bytes,
    required this.savedAt,
  });

  final String bookId;
  final String chapterId;
  final String title;
  final String fileName;
  final int bytes;
  final DateTime savedAt;

  CachedChapter copyWith({String? title, int? bytes, DateTime? savedAt}) {
    return CachedChapter(
      bookId: bookId,
      chapterId: chapterId,
      title: title ?? this.title,
      fileName: fileName,
      bytes: bytes ?? this.bytes,
      savedAt: savedAt ?? this.savedAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'bookId': bookId,
    'chapterId': chapterId,
    'title': title,
    'fileName': fileName,
    'bytes': bytes,
    'savedAt': savedAt.millisecondsSinceEpoch,
  };

  factory CachedChapter.fromJson(Map<String, dynamic> json) => CachedChapter(
    bookId: json['bookId'] as String? ?? '',
    chapterId: json['chapterId'] as String? ?? '',
    title: json['title'] as String? ?? '',
    fileName: json['fileName'] as String? ?? '',
    bytes: (json['bytes'] as num?)?.toInt() ?? 0,
    savedAt: DateTime.fromMillisecondsSinceEpoch(
      (json['savedAt'] as num?)?.toInt() ?? 0,
    ),
  );
}

/// 一本书的缓存分组。
class CachedBook {
  const CachedBook({
    required this.bookId,
    required this.title,
    required this.coverUrl,
    required this.chapters,
  });

  final String bookId;
  final String title;
  final String coverUrl;
  final List<CachedChapter> chapters;

  int get bytes =>
      chapters.fold<int>(0, (int sum, CachedChapter item) => sum + item.bytes);

  DateTime get updatedAt => chapters.isEmpty
      ? DateTime.fromMillisecondsSinceEpoch(0)
      : chapters
            .map((CachedChapter item) => item.savedAt)
            .reduce((DateTime a, DateTime b) => a.isAfter(b) ? a : b);
}

/// 音频缓存：把整集下载到应用私有目录，播放时优先用本地文件。
///
/// 只缓存普通的音频文件（mp3 / m4a / aac / flac 等）；HLS 切片与直播流跳过，
/// 切片做离线缓存需要额外的合并逻辑，收益也不大。
class AudioCache extends ChangeNotifier {
  AudioCache._(this._root, this._indexFile);

  final Directory _root;
  final File _indexFile;

  final Map<String, CachedChapter> _entries = <String, CachedChapter>{};
  final Map<String, String> _bookTitles = <String, String>{};
  final Map<String, String> _bookCovers = <String, String>{};

  bool _loaded = false;

  /// 测试与界面预览用：临时目录 + 不读磁盘索引。
  static AudioCache inMemory() {
    final Directory dir = Directory.systemTemp.createTempSync('tingshu_cache_');
    final AudioCache cache = AudioCache._(dir, File('${dir.path}/index.json'));
    cache._loaded = true;
    return cache;
  }

  static Future<AudioCache> create({Directory? root}) async {
    final Directory base = root ?? await getApplicationSupportDirectory();
    final Directory dir = Directory('${base.path}/audio_cache');
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    final AudioCache cache = AudioCache._(dir, File('${dir.path}/index.json'));
    await cache.load();
    return cache;
  }

  bool get isEmpty => _entries.isEmpty;

  int get totalBytes => _entries.values.fold<int>(
    0,
    (int sum, CachedChapter item) => sum + item.bytes,
  );

  bool has(String bookId, String chapterId) =>
      _entries.containsKey(_key(bookId, chapterId));

  String? pathOf(String bookId, String chapterId) {
    final CachedChapter? entry = _entries[_key(bookId, chapterId)];
    if (entry == null) return null;
    final File file = File(
      '${_root.path}/${_safe(entry.bookId)}/${entry.fileName}',
    );
    return file.existsSync() ? file.path : null;
  }

  List<CachedBook> get books {
    final Map<String, List<CachedChapter>> grouped =
        <String, List<CachedChapter>>{};
    for (final CachedChapter entry in _entries.values) {
      grouped.putIfAbsent(entry.bookId, () => <CachedChapter>[]).add(entry);
    }
    final List<CachedBook> result = <CachedBook>[
      for (final MapEntry<String, List<CachedChapter>> item in grouped.entries)
        CachedBook(
          bookId: item.key,
          title: _bookTitles[item.key] ?? _fallbackTitle(item.key),
          coverUrl: _bookCovers[item.key] ?? '',
          chapters: item.value
            ..sort(
              (CachedChapter a, CachedChapter b) =>
                  a.savedAt.compareTo(b.savedAt),
            ),
        ),
    ]..sort((CachedBook a, CachedBook b) => b.updatedAt.compareTo(a.updatedAt));
    return result;
  }

  Future<void> load() async {
    _entries.clear();
    if (!_indexFile.existsSync()) {
      _loaded = true;
      return;
    }
    try {
      final Map<String, dynamic> data =
          jsonDecode(await _indexFile.readAsString()) as Map<String, dynamic>;
      _bookTitles
        ..clear()
        ..addAll(
          (data['titles'] as Map? ?? <String, dynamic>{}).map(
            (dynamic key, dynamic value) =>
                MapEntry<String, String>('$key', '$value'),
          ),
        );
      _bookCovers
        ..clear()
        ..addAll(
          (data['covers'] as Map? ?? <String, dynamic>{}).map(
            (dynamic key, dynamic value) =>
                MapEntry<String, String>('$key', '$value'),
          ),
        );
      for (final dynamic raw in data['chapters'] as List? ?? <dynamic>[]) {
        final CachedChapter entry = CachedChapter.fromJson(
          raw as Map<String, dynamic>,
        );
        // 文件被系统清掉时顺手剔除索引。
        final File file = File(
          '${_root.path}/${_safe(entry.bookId)}/${entry.fileName}',
        );
        if (!file.existsSync()) continue;
        _entries[_key(entry.bookId, entry.chapterId)] = entry;
      }
    } catch (error) {
      debugPrint('读取缓存索引失败：$error');
      _entries.clear();
    }
    _loaded = true;
  }

  /// 下载一集。已缓存则直接返回 true；直播 / HLS 返回 false。
  Future<bool> save(
    Book book,
    Chapter chapter,
    Playable playable, {
    void Function(double progress)? onProgress,
  }) async {
    if (playable.live) return false;
    final String url = playable.url;
    if (!url.startsWith('http')) return false;
    final String lower = url.toLowerCase();
    if (lower.contains('.m3u8')) return false;
    if (has(book.id, chapter.id)) return true;

    final String dirPath = '${_root.path}/${_safe(book.id)}';
    final Directory bookDir = Directory(dirPath);
    if (!bookDir.existsSync()) await bookDir.create(recursive: true);

    final String ext = _extensionOf(url);
    final String fileName = '${_safe(chapter.id)}.$ext';
    final File target = File('$dirPath/$fileName');
    final File temp = File('$dirPath/$fileName.part');

    final http.Client client = http.Client();
    IOSink? sink;
    try {
      final http.StreamedResponse response = await client.send(
        http.Request('GET', Uri.parse(url))..headers.addAll(playable.headers),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('HTTP ${response.statusCode}');
      }
      final int total = response.contentLength ?? 0;
      int received = 0;
      sink = temp.openWrite();
      await for (final List<int> chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) onProgress?.call(received / total);
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (target.existsSync()) await target.delete();
      await temp.rename(target.path);
      final int bytes = await target.length();

      _entries[_key(book.id, chapter.id)] = CachedChapter(
        bookId: book.id,
        chapterId: chapter.id,
        title: chapter.title,
        fileName: fileName,
        bytes: bytes,
        savedAt: DateTime.now(),
      );
      _bookTitles[book.id] = book.title;
      _bookCovers[book.id] = book.coverUrl;
      await _persist();
      notifyListeners();
      return true;
    } catch (error) {
      debugPrint('缓存失败 ${chapter.title}：$error');
      try {
        await sink?.close();
      } catch (_) {}
      if (temp.existsSync()) {
        try {
          await temp.delete();
        } catch (_) {}
      }
      return false;
    } finally {
      client.close();
    }
  }

  Future<void> removeChapter(String bookId, String chapterId) async {
    final CachedChapter? entry = _entries.remove(_key(bookId, chapterId));
    if (entry != null) {
      final File file = File(
        '${_root.path}/${_safe(entry.bookId)}/${entry.fileName}',
      );
      if (file.existsSync()) await file.delete();
    }
    await _persist();
    notifyListeners();
  }

  Future<void> removeBook(String bookId) async {
    _entries.removeWhere(
      (String _, CachedChapter item) => item.bookId == bookId,
    );
    _bookTitles.remove(bookId);
    _bookCovers.remove(bookId);
    final Directory dir = Directory('${_root.path}/${_safe(bookId)}');
    if (dir.existsSync()) {
      try {
        await dir.delete(recursive: true);
      } catch (error) {
        debugPrint('删除缓存目录失败：$error');
      }
    }
    await _persist();
    notifyListeners();
  }

  Future<void> clear() async {
    _entries.clear();
    _bookTitles.clear();
    _bookCovers.clear();
    if (_root.existsSync()) {
      for (final FileSystemEntity entity in _root.listSync()) {
        try {
          await entity.delete(recursive: true);
        } catch (error) {
          debugPrint('清空缓存失败：$error');
        }
      }
    }
    await _persist();
    notifyListeners();
  }

  Future<void> _persist() async {
    if (!_loaded) return;
    final Map<String, dynamic> data = <String, dynamic>{
      'chapters': _entries.values
          .map((CachedChapter item) => item.toJson())
          .toList(),
      'titles': _bookTitles,
      'covers': _bookCovers,
    };
    try {
      await _indexFile.writeAsString(jsonEncode(data));
    } catch (error) {
      debugPrint('写入缓存索引失败：$error');
    }
  }

  static String _key(String bookId, String chapterId) => '$bookId::$chapterId';

  static String _safe(String value) {
    final String cleaned = value.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
    return cleaned.length > 80 ? cleaned.substring(0, 80) : cleaned;
  }

  static String _extensionOf(String url) {
    final String path = Uri.tryParse(url)?.path ?? '';
    final int dot = path.lastIndexOf('.');
    if (dot < 0) return 'audio';
    final String ext = path.substring(dot + 1).toLowerCase();
    const Set<String> allowed = <String>{
      'mp3',
      'm4a',
      'aac',
      'flac',
      'ogg',
      'wav',
      'opus',
      'mp4',
    };
    return allowed.contains(ext) ? ext : 'audio';
  }

  static String _fallbackTitle(String bookId) {
    final int index = bookId.indexOf(':');
    return index >= 0 ? bookId.substring(index + 1) : bookId;
  }
}
