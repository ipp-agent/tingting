import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';
import '../sources/registry.dart';
import '../sources/source.dart';
import 'audio_cache.dart';
import 'library_store.dart';
import 'player_service.dart';
import 'settings_store.dart';

/// 一次跨源查询的结果。
///
/// [failedSources] 记录本次失败的数据源名字：以前聚合层用 `catchError` 把
/// 异常吞成空列表，用户只看到"没有结果"，完全不知道是哪个源挂了。
class SourceQueryResult {
  const SourceQueryResult({
    required this.books,
    this.failedSources = const <String>[],
  });

  final List<Book> books;
  final List<String> failedSources;

  bool get hasFailures => failedSources.isNotEmpty;
}

class AppController extends ChangeNotifier {
  AppController._({
    required this.settings,
    required this.library,
    required this.player,
    required this.registry,
    required this.cache,
  }) : _appliedSpeed = settings.speed {
    settings.addListener(_onSettingsChanged);
    library.addListener(_onLibraryChanged);
    player.addListener(_onPlayerChanged);
    player.onCompleted = _handleCompleted;
    if ((player.speed - settings.speed).abs() > 0.001) {
      // 用上次退出前的倍速启动，而不是每次都回到 1.0x。
      player.setSpeed(settings.speed);
    }
    _wasPlaying = player.isPlaying;
  }

  static Future<AppController> create() async {
    final prefs = await SharedPreferences.getInstance();
    final settings = SettingsStore(prefs);
    final library = LibraryStore(prefs);
    final player = PlayerService(initialSpeed: settings.speed);
    final registry = SourceRegistry();
    registry.configure(settings.context);
    final AudioCache cache = await AudioCache.create();
    return AppController._(
      settings: settings,
      library: library,
      player: player,
      registry: registry,
      cache: cache,
    );
  }

  /// 设计预览 / 演示用：注入离线数据源与已就绪的存储，不访问真实接口。
  ///
  /// 正式运行走 [AppController.create]；这里只是把 registry 换成示例源，
  /// 让界面可以在没有网络、没有账号的情况下被完整地看一遍（截图、走查）。
  factory AppController.preview({
    required SettingsStore settings,
    required LibraryStore library,
    required PlayerService player,
    required SourceRegistry registry,
    AudioCache? cache,
  }) {
    return AppController._(
      settings: settings,
      library: library,
      player: player,
      registry: registry,
      cache: cache ?? AudioCache.inMemory(),
    );
  }

  final SettingsStore settings;
  final LibraryStore library;
  final PlayerService player;
  final SourceRegistry registry;
  final AudioCache cache;

  double _appliedSpeed;
  bool _wasPlaying = false;

  List<ContentSource> get sources => registry.sources;

  List<ContentSource> get enabledSources => registry.sources
      .where((ContentSource source) => settings.isEnabled(source.id))
      .toList();

  ContentSource? sourceOf(String id) => registry.get(id);

  void _onSettingsChanged() {
    registry.configure(settings.context);
    if ((settings.speed - _appliedSpeed).abs() > 0.001) {
      _appliedSpeed = settings.speed;
      player.setSpeed(settings.speed);
    }
    notifyListeners();
  }

  /// 收藏 / 删除历史走 library 的通知，UI（例如播放页的心形按钮）需要跟着刷新。
  void _onLibraryChanged() => notifyListeners();

  void _onPlayerChanged() {
    final Book? book = player.book;
    final Chapter? chapter = player.chapter;
    if (book != null &&
        chapter != null &&
        !player.isExternal &&
        !player.isLive &&
        player.position.inMilliseconds > 500) {
      // 内存立即更新，落盘由 LibraryStore 节流。
      library.saveProgress(book, chapter, player.position, notify: false);
    }
    final bool playing = player.isPlaying;
    if (_wasPlaying && !playing) {
      // 暂停 / 播完 / 切集时强制落盘，避免杀进程丢进度。
      library.flush();
    }
    _wasPlaying = playing;
  }

  /// 一集播完：按设置自动播放下一集。
  void _handleCompleted() {
    final Book? book = player.book;
    final Chapter? chapter = player.chapter;
    if (book == null || chapter == null) return;
    library.flush();
    if (!settings.autoPlayNext) return;
    if (player.isExternal) return;
    final int index = book.chapters.indexWhere(
      (Chapter item) => item.id == chapter.id,
    );
    if (index < 0 || index + 1 >= book.chapters.length) {
      // 已经是最后一集：保持现状，由界面提示"全部播完"。
      return;
    }
    final Chapter next = book.chapters[index + 1];
    unawaited(_playNext(book, next));
  }

  Future<void> _playNext(Book book, Chapter chapter) async {
    try {
      final String? externalUrl = await play(book, chapter);
      if (externalUrl != null) {
        player.reportError('下一集需要到官方页面播放：$externalUrl');
      }
    } catch (error) {
      player.reportError('自动播放下一集失败：$error');
    }
  }

  List<ContentSource> _targetSources(String? sourceId) {
    if (sourceId != null && sourceId.isNotEmpty) {
      final ContentSource? source = registry.get(sourceId);
      return source == null ? <ContentSource>[] : <ContentSource>[source];
    }
    return enabledSources;
  }

  Future<SourceQueryResult> search(String keyword, {String? sourceId}) {
    return _query(
      _targetSources(sourceId),
      (ContentSource source) => source.search(keyword),
      keyword: keyword,
    );
  }

  Future<SourceQueryResult> catalog({String? sourceId, String category = ''}) {
    return _query(
      _targetSources(sourceId),
      (ContentSource source) => source.catalog(category: category),
    );
  }

  Future<SourceQueryResult> _query(
    List<ContentSource> sources,
    Future<List<Book>> Function(ContentSource source) run, {
    String keyword = '',
  }) async {
    final List<String> failed = <String>[];
    final List<List<Book>> groups = await Future.wait(
      sources.map((ContentSource source) async {
        try {
          return await run(source);
        } catch (_) {
          failed.add(source.name);
          return <Book>[];
        }
      }),
    );
    return SourceQueryResult(
      books: _merge(groups, keyword: keyword),
      failedSources: failed,
    );
  }

  /// 多源结果合并：先按 id 去重（同源重复内容），搜索时再按相关度排序。
  static List<Book> _merge(List<List<Book>> groups, {String keyword = ''}) {
    final Map<String, Book> byId = <String, Book>{};
    final Map<String, int> order = <String, int>{};
    for (final List<Book> group in groups) {
      for (final Book book in group) {
        if (book.id.isEmpty || byId.containsKey(book.id)) continue;
        order[book.id] = order.length;
        byId[book.id] = book;
      }
    }
    final List<Book> books = byId.values.toList();
    final String needle = keyword.trim().toLowerCase();
    if (needle.isEmpty) return books;
    books.sort((Book a, Book b) {
      final int diff = _relevance(b, needle).compareTo(_relevance(a, needle));
      if (diff != 0) return diff;
      return (order[a.id] ?? 0).compareTo(order[b.id] ?? 0);
    });
    return books;
  }

  static int _relevance(Book book, String needle) {
    final String title = book.title.toLowerCase();
    final String author = book.author.toLowerCase();
    int score = 0;
    if (title == needle) {
      score += 100;
    } else if (title.startsWith(needle)) {
      score += 80;
    } else if (title.contains(needle)) {
      score += 60;
    }
    if (author.isNotEmpty && author == needle) {
      score += 50;
    } else if (author.isNotEmpty && author.contains(needle)) {
      score += 30;
    }
    if (book.description.toLowerCase().contains(needle)) score += 10;
    return score;
  }

  Future<Book> openBook(Book book) async {
    final ContentSource? source = registry.get(book.sourceId);
    if (source == null) return book;
    try {
      return await source.detail(book);
    } catch (_) {
      return book;
    }
  }

  Future<Book?> importLink(String input) async {
    for (final ContentSource source in enabledSources.where(
      (ContentSource source) => source.supportsImport,
    )) {
      try {
        final Book? book = await source.importLink(input);
        if (book != null) return book;
      } catch (_) {
        // 换下一个能解析该链接的数据源。
      }
    }
    return null;
  }

  Future<String?> play(Book book, Chapter chapter) async {
    final ContentSource? source = registry.get(book.sourceId);
    if (source == null) {
      throw Exception('数据源 ${book.sourceId} 不可用，请到设置里检查');
    }
    final String? cachedPath = cache.pathOf(book.id, chapter.id);
    final Playable playable = cachedPath != null
        ? Playable(
            kind: PlayableKind.audio,
            url: Uri.file(cachedPath).toString(),
            mimeType: 'audio/mpeg',
          )
        : await source.resolve(book, chapter);
    final LibraryEntry? existing = library.entryFor(book.id);
    final Duration startAt =
        existing != null &&
            existing.chapterId == chapter.id &&
            existing.position < (chapter.duration ?? Duration.zero)
        ? existing.position
        : Duration.zero;
    final bool played = await player.play(
      book,
      chapter,
      playable,
      startAt: startAt,
    );
    if (!played && playable.kind == PlayableKind.external) {
      return playable.url;
    }
    return null;
  }

  /// 缓存一集。已缓存直接返回 true；直播 / HLS 返回 false。
  Future<bool> cacheChapter(
    Book book,
    Chapter chapter, {
    void Function(double progress)? onProgress,
  }) async {
    if (cache.has(book.id, chapter.id)) return true;
    final ContentSource? source = registry.get(book.sourceId);
    if (source == null) return false;
    final Playable playable = await source.resolve(book, chapter);
    return cache.save(book, chapter, playable, onProgress: onProgress);
  }

  /// 缓存整本里还没缓存过的章节，返回成功缓存的集数。
  Future<int> cacheBook(
    Book book, {
    void Function(int done, int total)? onProgress,
  }) async {
    final List<Chapter> missing = book.chapters
        .where((Chapter chapter) => !cache.has(book.id, chapter.id))
        .toList();
    if (missing.isEmpty) return 0;
    int done = 0;
    int ok = 0;
    for (final Chapter chapter in missing) {
      if (await cacheChapter(book, chapter)) ok++;
      done++;
      onProgress?.call(done, missing.length);
    }
    return ok;
  }

  void toggleFavorite(Book book) => library.toggleFavorite(book);

  @override
  void dispose() {
    library.flush();
    settings.removeListener(_onSettingsChanged);
    library.removeListener(_onLibraryChanged);
    player.removeListener(_onPlayerChanged);
    player.dispose();
    cache.dispose();
    super.dispose();
  }
}
