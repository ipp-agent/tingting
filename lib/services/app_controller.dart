import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';
import '../sources/dynamic/dynamic_source.dart';
import '../sources/dynamic/source_rule.dart';
import '../sources/registry.dart';
import '../sources/source.dart';
import 'audio_cache.dart';
import 'custom_source_store.dart';
import 'library_store.dart';
import 'login_store.dart';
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
    required this.customSources,
    required this.logins,
  }) : _appliedSpeed = settings.speed {
    settings.addListener(_onSettingsChanged);
    logins.addListener(_onLoginsChanged);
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
    final logins = LoginStore(prefs);
    final registry = SourceRegistry();
    registry.configure(settings.context.withLogins(logins.snapshot()));
    final AudioCache cache = await AudioCache.create(
      maxBytes: settings.cacheLimitMb * 1024 * 1024,
    );
    final CustomSourceStore customSources = CustomSourceStore(prefs);
    registry.replaceByPrefix(
      'custom_',
      customSources.rules
          .map((SourceRule rule) => DynamicSource(rule))
          .toList(),
    );
    registry.configure(settings.context.withLogins(logins.snapshot()));
    return AppController._(
      settings: settings,
      library: library,
      player: player,
      registry: registry,
      cache: cache,
      customSources: customSources,
      logins: logins,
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
    CustomSourceStore? customSources,
    LoginStore? logins,
  }) {
    return AppController._(
      settings: settings,
      library: library,
      player: player,
      registry: registry,
      cache: cache ?? AudioCache.inMemory(),
      customSources: customSources ?? CustomSourceStore(),
      logins: logins ?? LoginStore(),
    );
  }

  final SettingsStore settings;
  final LibraryStore library;
  final PlayerService player;
  final SourceRegistry registry;
  final AudioCache cache;
  final CustomSourceStore customSources;
  final LoginStore logins;

  /// 当前待处理的登录请求，UI 层监听并打开应用内 WebView。
  final ValueNotifier<LoginRequest?> loginRequest =
      ValueNotifier<LoginRequest?>(null);

  /// 并发的查询可能同时撞上同一个源的登录失效；共享一个 Completer 去重。
  Completer<bool>? _activeLogin;

  double _appliedSpeed;
  bool _wasPlaying = false;

  /// 播放请求序号：快速连点 / 自动连播与手动点击重叠时，只认最后一次。
  int _playRequestId = 0;

  /// 自动缓存批次号：切书 / 切集会作废上一批预取，避免后台任务互相打架。
  int _warmToken = 0;
  int _cacheLimitMb = -1;

  List<ContentSource> get sources => registry.sources;

  List<ContentSource> get enabledSources => registry.sources
      .where((ContentSource source) => settings.isEnabled(source.id))
      .toList();

  ContentSource? sourceOf(String id) => registry.get(id);

  void _configureSources() {
    registry.configure(settings.context.withLogins(logins.snapshot()));
  }

  /// 登录态变化后重新配置所有源（它们从 SourceContext 读取 Cookie）。
  void _onLoginsChanged() {
    _configureSources();
    notifyListeners();
  }

  void _onSettingsChanged() {
    _configureSources();
    if (_cacheLimitMb != settings.cacheLimitMb) {
      _cacheLimitMb = settings.cacheLimitMb;
      unawaited(cache.setLimit(settings.cacheLimitMb * 1024 * 1024));
    }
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
          return await _withLoginFor(source, () => run(source));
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
      return await _withLoginFor(source, () => source.detail(book));
    } catch (_) {
      return book;
    }
  }

  Future<Book?> importLink(String input) async {
    final List<ContentSource> candidates = enabledSources
        .where((ContentSource source) => source.supportsImport)
        .toList();
    if (candidates.isEmpty) return null;
    if (candidates.length == 1) {
      try {
        return await _withLoginFor(
          candidates.first,
          () => candidates.first.importLink(input),
        );
      } catch (_) {
        return null;
      }
    }
    // 各源并行探测，谁先认出链接就用谁，不用排队等慢源。
    final Completer<Book?> completer = Completer<Book?>();
    int pending = candidates.length;
    for (final ContentSource source in candidates) {
      unawaited(() async {
        Book? found;
        try {
          found = await _withLoginFor(source, () => source.importLink(input));
        } catch (_) {
          found = null;
        }
        if (found != null && !completer.isCompleted) {
          completer.complete(found);
        }
        pending -= 1;
        if (pending == 0 && !completer.isCompleted) {
          completer.complete(null);
        }
      }());
    }
    return completer.future;
  }

  /// 播放一集。返回非空字符串表示这一集只能到外部页面播放。
  Future<String?> play(Book book, Chapter chapter) async {
    final ContentSource? source = registry.get(book.sourceId);
    if (source == null) {
      throw Exception('数据源 ${book.sourceId} 不可用，请到设置里检查');
    }
    // 快速连点或自动连播与手动点击重叠时，只让最后一次请求生效。
    final int requestId = ++_playRequestId;
    final String? cachedPath = cache.pathOf(book.id, chapter.id);
    final Playable playable = cachedPath != null
        ? Playable(
            kind: PlayableKind.audio,
            url: Uri.file(cachedPath).toString(),
            mimeType: 'audio/mpeg',
            cached: true,
          )
        : await _withLoginFor(source, () => source.resolve(book, chapter));
    if (requestId != _playRequestId) return null;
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
    if (played) _maybeAutoCache(book, chapter);
    return null;
  }

  /// 播放时按「当前集 + 之后 N 集」预取。
  ///
  /// 每次播放都重新计算窗口：已经在缓存里的直接跳过，所以切到下一集时
  /// 只会补上窗口里还缺的那几集，不会重复下载。
  void _maybeAutoCache(Book book, Chapter chapter) {
    if (!settings.autoCache || player.isLive) return;
    final List<Chapter> window = autoCacheWindow(book, chapter);
    if (window.isEmpty) return;
    final int token = ++_warmToken;
    unawaited(() async {
      for (final Chapter item in window) {
        if (token != _warmToken) return;
        if (cache.has(book.id, item.id)) continue;
        try {
          await cacheChapter(book, item);
        } catch (_) {
          // 某集失败不影响后面的预取。
        }
      }
    }());
  }

  /// 自动缓存的窗口：当前集 + 之后 N-1 集（N 为设置里的预取集数）。
  @visibleForTesting
  List<Chapter> autoCacheWindow(Book book, Chapter chapter) {
    final int index = book.chapters.indexWhere(
      (Chapter item) => item.id == chapter.id,
    );
    if (index < 0) return const <Chapter>[];
    final int end = math.min(
      book.chapters.length,
      index + settings.autoCacheCount,
    );
    return book.chapters.sublist(index, end);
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
    final Playable playable = await _withLoginFor(
      source,
      () => source.resolve(book, chapter),
    );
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

  /// 保存 / 覆盖一份自定义书源，返回校验错误（null 表示成功）。
  Future<String?> saveCustomSource(SourceRule rule) async {
    final String? error = await customSources.save(rule);
    if (error == null) _reloadCustomSources();
    return error;
  }

  Future<void> deleteCustomSource(String id) async {
    await customSources.delete(id);
    _reloadCustomSources();
  }

  void _reloadCustomSources() {
    registry.replaceByPrefix(
      'custom_',
      customSources.rules
          .map((SourceRule rule) => DynamicSource(rule))
          .toList(),
    );
    _configureSources();
    notifyListeners();
  }

  /// 执行一次源操作；若源报告需要登录，打开登录页并在成功后自动重试。
  Future<T> _withLoginFor<T>(
    ContentSource source,
    Future<T> Function() action,
  ) async {
    for (int attempt = 0; attempt < 2; attempt++) {
      try {
        return await action();
      } on LoginRequiredException catch (error) {
        if (attempt == 1) rethrow;
        final bool ok = await _requestLogin(error);
        if (!ok) rethrow;
      }
    }
    throw StateError('unreachable');
  }

  Future<bool> _requestLogin(LoginRequiredException error) async {
    final Completer<bool>? pending = _activeLogin;
    if (pending != null) return pending.future;
    final ContentSource? source = registry.get(error.sourceId);
    if (source == null || source.loginUrl.isEmpty) return false;
    final Completer<bool> completer = Completer<bool>();
    _activeLogin = completer;
    loginRequest.value = LoginRequest(
      sourceId: source.id,
      sourceName: source.name,
      url: source.loginUrl,
      reason: error.message,
    );
    return completer.future;
  }

  /// 从设置/源仓库主动打开登录页（不依附于某次失败的查询）。
  Future<void> openLogin(String sourceId) async {
    final ContentSource? source = registry.get(sourceId);
    if (source == null || source.loginUrl.isEmpty) return;
    if (_activeLogin != null) return;
    final Completer<bool> completer = Completer<bool>();
    _activeLogin = completer;
    loginRequest.value = LoginRequest(
      sourceId: source.id,
      sourceName: source.name,
      url: source.loginUrl,
      reason: '登录后可读取账号内容',
    );
    await completer.future;
  }

  /// 清除某个源的登录态（退出登录）。
  Future<void> logout(String sourceId) => logins.clear(sourceId);

  /// 登录页完成：保存登录态、重配源、放行等待中的操作（由调用方重试）。
  Future<void> completeLogin(
    String sourceId,
    String cookies, {
    Map<String, String> headers = const <String, String>{},
  }) async {
    await logins.save(sourceId, cookies: cookies, headers: headers);
    _settleLogin(true);
  }

  void cancelLogin() => _settleLogin(false);

  void _settleLogin(bool success) {
    final Completer<bool>? completer = _activeLogin;
    _activeLogin = null;
    loginRequest.value = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete(success);
    }
  }

  void toggleFavorite(Book book) => library.toggleFavorite(book);

  @override
  void dispose() {
    library.flush();
    settings.removeListener(_onSettingsChanged);
    logins.removeListener(_onLoginsChanged);
    loginRequest.dispose();
    library.removeListener(_onLibraryChanged);
    player.removeListener(_onPlayerChanged);
    player.dispose();
    cache.dispose();
    super.dispose();
  }
}
