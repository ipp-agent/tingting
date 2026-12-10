import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models.dart';
import 'http_client.dart';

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
/// 只缓存普通音频（mp3 / m4a / aac / flac 等）；HLS 切片与直播流跳过。
///
/// 并发与存储上的约束：
/// * 同一集并发调用 [save] 只真正下载一次（in-flight 去重）；
/// * 索引写入串行化，并且是「写临时文件 + rename」的原子替换；
/// * 文件名带内容哈希，中文 / 特殊字符 ID 清洗后也不会撞名；
/// * 超过 [maxBytes] 时按最旧的书整本回收，避免写满磁盘。
class AudioCache extends ChangeNotifier {
  AudioCache._(this._root, this._indexFile, this._http, this._maxBytes);

  static const int defaultMaxBytes = 2 * 1024 * 1024 * 1024;

  final Directory _root;
  final File _indexFile;
  final AppHttpClient _http;

  int _maxBytes;
  int get maxBytes => _maxBytes;

  final Map<String, CachedChapter> _entries = <String, CachedChapter>{};
  final Map<String, String> _bookTitles = <String, String>{};
  final Map<String, String> _bookCovers = <String, String>{};

  /// 索引里存在、且启动 / 写入时确认过文件还在的条目，播放热路径不再 stat。
  final Set<String> _present = <String>{};

  /// 同一集的并发下载只保留一个 Future。
  final Map<String, Future<bool>> _inflight = <String, Future<bool>>{};

  /// 索引写入串行队列，避免并发落盘互相覆盖。
  Future<void> _writeChain = Future<void>.value();

  bool _loaded = false;
  bool _disposed = false;

  /// 测试与界面预览用：临时目录 + 不读磁盘索引。
  static AudioCache inMemory({int maxBytes = defaultMaxBytes}) {
    final Directory dir = Directory.systemTemp.createTempSync('tingshu_cache_');
    final AudioCache cache = AudioCache._(
      dir,
      File('${dir.path}/index.json'),
      AppHttpClient(),
      maxBytes,
    );
    cache._loaded = true;
    return cache;
  }

  static Future<AudioCache> create({
    Directory? root,
    AppHttpClient? httpClient,
    int maxBytes = defaultMaxBytes,
  }) async {
    final Directory base = root ?? await getApplicationSupportDirectory();
    final Directory dir = Directory('${base.path}/audio_cache');
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    final AudioCache cache = AudioCache._(
      dir,
      File('${dir.path}/index.json'),
      httpClient ?? AppHttpClient(),
      maxBytes,
    );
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

  /// 播放热路径：只查内存索引，不做文件系统调用。
  String? pathOf(String bookId, String chapterId) {
    final String key = _key(bookId, chapterId);
    final CachedChapter? entry = _entries[key];
    if (entry == null || !_present.contains(key)) return null;
    return '${_root.path}/${_dirOf(entry.bookId)}/${entry.fileName}';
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
    _present.clear();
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
        // 只有启动这一遍会 stat，文件被系统清掉时顺手剔除索引。
        final File file = File(
          '${_root.path}/${_dirOf(entry.bookId)}/${entry.fileName}',
        );
        if (!file.existsSync()) continue;
        final String key = _key(entry.bookId, entry.chapterId);
        _entries[key] = entry;
        _present.add(key);
      }
    } catch (error) {
      debugPrint('读取缓存索引失败：$error');
      _entries.clear();
      _present.clear();
    }
    _loaded = true;
  }

  /// 下载一集。已缓存或正在缓存则直接返回对应结果；直播 / HLS 返回 false。
  Future<bool> save(
    Book book,
    Chapter chapter,
    Playable playable, {
    void Function(double progress)? onProgress,
  }) {
    final String key = _key(book.id, chapter.id);
    if (has(book.id, chapter.id)) return Future<bool>.value(true);
    final Future<bool>? running = _inflight[key];
    if (running != null) return running;
    final Future<bool> task =
        _download(book, chapter, playable, key, onProgress).whenComplete(() {
          // 注意用块体：箭头函数会把 remove 的返回值当作 Future 等待，造成自锁。
          _inflight.remove(key);
        });
    _inflight[key] = task;
    return task;
  }

  Future<bool> _download(
    Book book,
    Chapter chapter,
    Playable playable,
    String key,
    void Function(double progress)? onProgress,
  ) async {
    if (playable.live) return false;
    final String url = playable.url;
    if (!url.startsWith('http')) return false;
    if (url.toLowerCase().contains('.m3u8')) return false;

    final String dirPath = '${_root.path}/${_dirOf(book.id)}';
    final Directory bookDir = Directory(dirPath);
    if (!bookDir.existsSync()) await bookDir.create(recursive: true);

    final String fileName =
        '${_safeBase(chapter.id)}-${_hash(book.id, chapter.id)}'
        '.${_extensionOf(url)}';
    final File target = File('$dirPath/$fileName');
    final File temp = File('$dirPath/$fileName.part');

    IOSink? sink;
    try {
      final response = await _http.stream(
        Uri.parse(url),
        extraHeaders: playable.headers,
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('HTTP ${response.statusCode}');
      }
      final int total = response.contentLength ?? 0;
      int received = 0;
      sink = temp.openWrite();
      // 块与块之间的空闲超时：流卡住时不会一直挂着。
      await for (final List<int> chunk in response.stream.timeout(
        const Duration(seconds: 30),
      )) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) onProgress?.call(received / total);
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (target.existsSync()) await target.delete();
      await temp.rename(target.path);

      _entries[key] = CachedChapter(
        bookId: book.id,
        chapterId: chapter.id,
        title: chapter.title,
        fileName: fileName,
        bytes: await target.length(),
        savedAt: DateTime.now(),
      );
      _present.add(key);
      _bookTitles[book.id] = book.title;
      _bookCovers[book.id] = book.coverUrl;
      await _pruneToQuota();
      await _persist();
      _notify();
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
    }
  }

  Future<void> removeChapter(String bookId, String chapterId) async {
    final String key = _key(bookId, chapterId);
    final CachedChapter? entry = _entries.remove(key);
    _present.remove(key);
    if (entry != null) {
      final File file = File(
        '${_root.path}/${_dirOf(entry.bookId)}/${entry.fileName}',
      );
      if (file.existsSync()) await file.delete();
    }
    await _persist();
    _notify();
  }

  Future<void> removeBook(String bookId) async {
    final List<String> removed = <String>[
      for (final MapEntry<String, CachedChapter> item in _entries.entries)
        if (item.value.bookId == bookId) item.key,
    ];
    for (final String key in removed) {
      _entries.remove(key);
      _present.remove(key);
    }
    _bookTitles.remove(bookId);
    _bookCovers.remove(bookId);
    final Directory dir = Directory('${_root.path}/${_dirOf(bookId)}');
    if (dir.existsSync()) {
      try {
        await dir.delete(recursive: true);
      } catch (error) {
        debugPrint('删除缓存目录失败：$error');
      }
    }
    await _persist();
    _notify();
  }

  Future<void> clear() async {
    _entries.clear();
    _present.clear();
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
    _notify();
  }

  /// 调整上限（单位 byte，0 表示不限），立即按新额度清理一次。
  Future<void> setLimit(int bytes) async {
    _maxBytes = bytes < 0 ? 0 : bytes;
    await _pruneToQuota();
    await _persist();
    _notify();
  }

  /// 超出配额时按「最久没缓存的那一集」逐条回收，直到降到 80% 以下。
  Future<void> _pruneToQuota() async {
    if (_maxBytes <= 0 || totalBytes <= _maxBytes) return;
    final int target = (_maxBytes * 0.8).round();
    final List<CachedChapter> oldest = _entries.values.toList()
      ..sort(
        (CachedChapter a, CachedChapter b) => a.savedAt.compareTo(b.savedAt),
      );
    for (final CachedChapter chapter in oldest) {
      if (totalBytes <= target) break;
      final String key = _key(chapter.bookId, chapter.chapterId);
      _entries.remove(key);
      _present.remove(key);
      final File file = File(
        '${_root.path}/${_dirOf(chapter.bookId)}/${chapter.fileName}',
      );
      try {
        if (file.existsSync()) await file.delete();
      } catch (_) {}
      // 这本书已经没有任何缓存时，把空目录也一起收掉。
      final bool bookHasLeft = _entries.values.any(
        (CachedChapter item) => item.bookId == chapter.bookId,
      );
      if (!bookHasLeft) {
        _bookTitles.remove(chapter.bookId);
        _bookCovers.remove(chapter.bookId);
        final Directory dir = Directory(
          '${_root.path}/${_dirOf(chapter.bookId)}',
        );
        try {
          if (dir.existsSync()) await dir.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  /// 已缓存的章节 id 集合，供「手动缓存」列表打勾用。
  Set<String> cachedChapterIds(String bookId) => <String>{
    for (final CachedChapter item in _entries.values)
      if (item.bookId == bookId) item.chapterId,
  };

  /// 串行 + 原子写索引：先写 `.tmp` 再 rename，避免写到一半被读到。
  Future<void> _persist() {
    if (!_loaded) return Future<void>.value();
    final Map<String, dynamic> data = <String, dynamic>{
      'chapters': _entries.values
          .map((CachedChapter item) => item.toJson())
          .toList(),
      'titles': _bookTitles,
      'covers': _bookCovers,
    };
    _writeChain = _writeChain.then((_) async {
      final File temp = File('${_indexFile.path}.tmp');
      try {
        await temp.writeAsString(jsonEncode(data), flush: true);
        if (_indexFile.existsSync()) await _indexFile.delete();
        await temp.rename(_indexFile.path);
      } catch (error) {
        debugPrint('写入缓存索引失败：$error');
      }
    });
    return _writeChain;
  }

  /// 控制器可能在异步任务（例如调整上限后的清理）跑完前就被释放。
  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _http.close();
    super.dispose();
  }

  static String _key(String bookId, String chapterId) => '$bookId::$chapterId';

  /// 目录名：可读前缀 + 哈希后缀，纯中文 / 特殊字符也不会撞在一起。
  static String _dirOf(String bookId) =>
      '${_safeBase(bookId)}-${_hash(bookId, '')}';

  static String _safeBase(String value) {
    final String cleaned = value
        .replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    final String trimmed = cleaned.replaceAll(RegExp(r'^_+|_+$'), '');
    if (trimmed.isEmpty) return 'item';
    return trimmed.length > 40 ? trimmed.substring(0, 40) : trimmed;
  }

  static String _hash(String a, String b) {
    final String digest = sha1.convert(utf8.encode('$a::$b')).toString();
    return digest.substring(0, 10);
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
