import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../ebook/ebook_store.dart';
import '../ebook/tts_service.dart';
import '../models.dart';
import '../sources/custom_radio_source.dart';
import '../sources/dynamic/dynamic_source.dart';
import '../sources/dynamic/source_rule.dart';
import '../sources/multi_local_source.dart';
import '../sources/multi_webdav_source.dart';
import '../sources/plugins/flutter_js_engine.dart';
import '../sources/registry.dart';
import '../sources/smb_source.dart';
import '../sources/source.dart';
import 'app_mcp_service.dart';
import 'audio_cache.dart';
import 'builtin_rules.dart';
import 'cloud_sync_manager.dart';
import 'custom_source_store.dart';
import 'http_client.dart';
import 'library_store.dart';
import 'listening_stats_store.dart';
import 'local_folder_store.dart';
import 'login_store.dart';
import 'player_service.dart';
import 'plugin_source_manager.dart';
import 'plugin_store.dart';
import 'radio_store.dart';
import 'settings_store.dart';
import 'smb_account_store.dart';
import 'storage_account_store.dart';
import 'transcript_service.dart';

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

/// 计算完成一集后的章节下标；null 表示停止。
@visibleForTesting
int? nextChapterIndex({
  required int currentIndex,
  required int chapterCount,
  required PlaybackMode mode,
  bool autoPlayNext = true,
}) {
  if (currentIndex < 0 || currentIndex >= chapterCount || chapterCount <= 0) {
    return null;
  }
  if (!autoPlayNext) return null;
  switch (mode) {
    case PlaybackMode.single:
      return currentIndex;
    case PlaybackMode.list:
      return (currentIndex + 1) % chapterCount;
    case PlaybackMode.sequential:
      if (currentIndex + 1 >= chapterCount) return null;
      return currentIndex + 1;
  }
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
    required this.listeningStats,
    required this.transcripts,
    required this.ebooks,
    required this.tts,
    required this.radioStations,
    required this.localFolders,
    required this.storageAccounts,
    required this.multiWebDav,
    required this.smbAccounts,
    required this.smbSource,
    required this.plugins,
    required this.pluginSources,
    required this.cloudSync,
    required this.mcp,
  }) {
    settings.addListener(_onSettingsChanged);
    logins.addListener(_onLoginsChanged);
    library.addListener(_onLibraryChanged);
    radioStations.addListener(_onContentDirectoriesChanged);
    localFolders.addListener(_onContentDirectoriesChanged);
    storageAccounts.addListener(_onContentDirectoriesChanged);
    smbAccounts.addListener(_onContentDirectoriesChanged);
    pluginSources.addListener(_onPluginSourcesChanged);
    player.addListener(_onPlayerChanged);
    player.onCompleted = _handleCompleted;
    final double initialSpeed = player.book == null
        ? settings.speed
        : settings.speedFor(player.book!.id);
    if ((player.speed - initialSpeed).abs() > 0.001) {
      // 没有播放内容时用全局默认值，已有书籍则保留其独立倍速。
      player.setSpeed(initialSpeed);
    }
    if (player.audioEffect != settings.audioEffect) {
      unawaited(player.setAudioEffect(settings.audioEffect));
    }
    player.setNotificationLayout(
      settings.notificationLayout,
      seekStepSeconds: settings.seekStepSeconds,
    );
    player.setLockScreenCover(settings.lockScreenCover);
    player.setSleepStopService(settings.sleepStopService);
    AppHttpClient.customUserAgent = settings.customUserAgent;
    _wasPlaying = player.isPlaying;
    _syncWakelock();
  }

  bool _wakelockEnabled = false;

  /// 播放中且用户允许时保持 CPU 唤醒；插件缺失（如桌面/测试环境）时静默忽略。
  void _syncWakelock() {
    final bool enable =
        settings.keepAwakeWhilePlaying &&
        player.isPlaying &&
        !player.isExternal;
    if (_wakelockEnabled == enable) return;
    _wakelockEnabled = enable;
    try {
      unawaited(WakelockPlus.toggle(enable: enable).catchError((Object _) {}));
    } catch (_) {
      // 平台未实现唤醒锁时不影响播放。
    }
  }

  static Future<AppController> create() async {
    final prefs = await SharedPreferences.getInstance();
    final settings = SettingsStore(prefs);
    final library = LibraryStore(prefs);
    final player = PlayerService(
      initialSpeed: settings.speed,
      initialAudioEffect: settings.audioEffect,
      initialNotificationLayout: settings.notificationLayout,
      initialNotificationSeekStepSeconds: settings.seekStepSeconds,
    );
    final logins = LoginStore(prefs);
    final registry = SourceRegistry();
    final AudioCache cache = await AudioCache.create(
      maxBytes: settings.cacheLimitMb * 1024 * 1024,
    );
    final CustomSourceStore customSources = CustomSourceStore(prefs);
    final listeningStats = ListeningStatsStore(prefs);
    final transcripts = TranscriptStore(prefs);
    final ebooks = EbookStore();
    final tts = TtsService();
    final radioStations = CustomRadioStore(prefs);
    final localFolders = LocalFolderStore(prefs);
    final storageAccounts = StorageAccountStore(prefs);
    final smbAccounts = SmbAccountStore(prefs);
    final multiWebDav = MultiWebDavSource(store: storageAccounts);
    final smbSource = SmbSource(store: smbAccounts);
    final plugins = await PluginStore.open();
    final pluginSources = PluginSourceManager(
      store: plugins,
      registry: registry,
      engineFactory: () => FlutterJsEngine(),
    );

    // presets/ 里的规则随应用编译进来，注册成 builtin_ 前缀的内置源；
    // 加载失败不影响启动（load 内部已逐份兜底）。
    final List<SourceRule> builtinRules = await BuiltinRules.load();

    registry
      ..replaceByPrefix(
        'builtin_',
        builtinRules
            .map((SourceRule rule) => DynamicSource(rule, idPrefix: 'builtin_'))
            .toList(),
      )
      ..replaceByPrefix(
        'custom_',
        customSources.rules
            .map((SourceRule rule) => DynamicSource(rule))
            .toList(),
      )
      ..register(CustomRadioSource(radioStations))
      ..register(MultiLocalSource(localFolders))
      ..register(multiWebDav)
      ..register(smbSource)
      ..configure(settings.context.withLogins(logins.snapshot()));

    try {
      await ebooks.initialize();
    } catch (error) {
      debugPrint('电子书书架初始化失败：$error');
    }
    await pluginSources.initialize();

    late final AppController controller;
    final cloudSync = CloudSyncManager(
      preferences: prefs,
      libraryStore: library,
      customSourceStore: customSources,
      exportPlaybackSettings: settings.exportPlaybackSettings,
      applyPlaybackSettings: (Map<String, dynamic> value) =>
          controller._applySyncedPlaybackSettings(value),
      onCustomSourcesChanged: () => controller._reloadCustomSources(),
    );
    final mcp = await AppMcpService.create(
      preferences: prefs,
      dependencies: AppMcpDependencies(
        search: (String keyword, {String? sourceId}) async {
          final SourceQueryResult result = await controller.search(
            keyword,
            sourceId: sourceId,
          );
          return AppMcpQueryResult(
            books: result.books,
            failedSources: result.failedSources,
          );
        },
        catalog: ({String? sourceId, String? category}) async {
          final SourceQueryResult result = await controller.catalog(
            sourceId: sourceId,
            category: category ?? '',
          );
          return AppMcpQueryResult(
            books: result.books,
            failedSources: result.failedSources,
          );
        },
        favorites: () => library.favorites,
        history: () => library.history,
        sources: () => registry.sources,
        enabledSourceIds: () => registry.sources
            .where((ContentSource source) => settings.isEnabled(source.id))
            .map((ContentSource source) => source.id)
            .toSet(),
        openBook: (Book book) => controller.openBook(book),
        playChapter: (Book book, Chapter chapter, {required bool restart}) =>
            controller.play(book, chapter, restart: restart),
        pause: player.pause,
        resume: player.playPause,
        stop: player.stop,
        playback: () => AppMcpPlaybackSnapshot(
          book: player.book,
          chapter: player.chapter,
          hasPlayable: player.playable != null,
          isPlaying: player.isPlaying,
          isBuffering: player.isBuffering,
          isExternal: player.isExternal,
          isLive: player.isLive,
          position: player.position,
          duration: player.duration,
          error: player.error,
        ),
        findBook: (String id) => controller.findBookById(id),
      ),
    );
    controller = AppController._(
      settings: settings,
      library: library,
      player: player,
      registry: registry,
      cache: cache,
      customSources: customSources,
      logins: logins,
      listeningStats: listeningStats,
      transcripts: transcripts,
      ebooks: ebooks,
      tts: tts,
      radioStations: radioStations,
      localFolders: localFolders,
      storageAccounts: storageAccounts,
      multiWebDav: multiWebDav,
      smbAccounts: smbAccounts,
      smbSource: smbSource,
      plugins: plugins,
      pluginSources: pluginSources,
      cloudSync: cloudSync,
      mcp: mcp,
    );
    return controller;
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
    ListeningStatsStore? listeningStats,
    TranscriptStore? transcripts,
    EbookStore? ebooks,
    TtsService? tts,
    CustomRadioStore? radioStations,
    LocalFolderStore? localFolders,
    StorageAccountStore? storageAccounts,
    SmbAccountStore? smbAccounts,
    PluginStore? plugins,
    CloudSyncManager? cloudSync,
    AppMcpService? mcp,
  }) {
    final CustomRadioStore radios = radioStations ?? CustomRadioStore();
    final LocalFolderStore folders = localFolders ?? LocalFolderStore();
    final StorageAccountStore accounts =
        storageAccounts ?? StorageAccountStore();
    final SmbAccountStore smb = smbAccounts ?? SmbAccountStore();
    final MultiWebDavSource webdav = MultiWebDavSource(store: accounts);
    final SmbSource smbContent = SmbSource(store: smb);
    final PluginStore pluginStore = plugins ?? PluginStore.inMemory();
    registry
      ..register(CustomRadioSource(radios))
      ..register(MultiLocalSource(folders))
      ..register(webdav)
      ..register(smbContent);
    return AppController._(
      settings: settings,
      library: library,
      player: player,
      registry: registry,
      cache: cache ?? AudioCache.inMemory(),
      customSources: customSources ?? CustomSourceStore(),
      logins: logins ?? LoginStore(),
      listeningStats: listeningStats ?? ListeningStatsStore(),
      transcripts: transcripts ?? TranscriptStore(),
      ebooks: ebooks ?? EbookStore(),
      tts: tts ?? TtsService(),
      radioStations: radios,
      localFolders: folders,
      storageAccounts: accounts,
      multiWebDav: webdav,
      smbAccounts: smb,
      smbSource: smbContent,
      plugins: pluginStore,
      pluginSources: PluginSourceManager(
        store: pluginStore,
        registry: registry,
        engineFactory: () => FlutterJsEngine(),
      ),
      cloudSync: cloudSync,
      mcp: mcp,
    );
  }

  final SettingsStore settings;
  final LibraryStore library;
  final PlayerService player;
  final SourceRegistry registry;
  final AudioCache cache;
  final CustomSourceStore customSources;
  final LoginStore logins;
  final ListeningStatsStore listeningStats;
  final TranscriptStore transcripts;
  final EbookStore ebooks;
  final TtsService tts;
  final CustomRadioStore radioStations;
  final LocalFolderStore localFolders;
  final StorageAccountStore storageAccounts;
  final MultiWebDavSource multiWebDav;
  final SmbAccountStore smbAccounts;
  final SmbSource smbSource;
  final PluginStore plugins;
  final PluginSourceManager pluginSources;
  final CloudSyncManager? cloudSync;
  final AppMcpService? mcp;

  /// 当前待处理的登录请求，UI 层监听并打开应用内 WebView。
  final ValueNotifier<LoginRequest?> loginRequest =
      ValueNotifier<LoginRequest?>(null);

  /// 并发的查询可能同时撞上同一个源的登录失效；共享一个 Completer 去重。
  Completer<bool>? _activeLogin;

  bool _wasPlaying = false;
  DateTime? _statsTickAt;
  String? _statsBookId;
  String? _statsChapterId;
  int _statsPendingMilliseconds = 0;

  /// 播放请求序号：快速连点 / 自动连播与手动点击重叠时，只认最后一次。
  int _playRequestId = 0;

  /// 自动缓存批次号：切书 / 切集会作废上一批预取，避免后台任务互相打架。
  int _warmToken = 0;
  Timer? _autoCacheTimer;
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
    AppHttpClient.customUserAgent = settings.customUserAgent;
    player.setLockScreenCover(settings.lockScreenCover);
    player.setSleepStopService(settings.sleepStopService);
    _syncWakelock();
    if (player.audioEffect != settings.audioEffect) {
      unawaited(player.setAudioEffect(settings.audioEffect));
    }
    player.setNotificationLayout(
      settings.notificationLayout,
      seekStepSeconds: settings.seekStepSeconds,
    );
    if (_cacheLimitMb != settings.cacheLimitMb) {
      _cacheLimitMb = settings.cacheLimitMb;
      unawaited(cache.setLimit(settings.cacheLimitMb * 1024 * 1024));
    }
    if (!settings.autoCache) _cancelAutoCache();
    notifyListeners();
  }

  /// 收藏 / 删除历史走 library 的通知，UI（例如播放页的心形按钮）需要跟着刷新。
  void _onLibraryChanged() => notifyListeners();

  void _onContentDirectoriesChanged() => notifyListeners();

  void _onPluginSourcesChanged() => notifyListeners();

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
    _recordListeningTick();
    if (_wasPlaying && !playing) {
      // 暂停 / 播完 / 切集时强制落盘，避免杀进程丢进度。
      library.flush();
    }
    _wasPlaying = playing;
    _syncWakelock();
  }

  void _recordListeningTick() {
    final Book? book = player.book;
    final Chapter? chapter = player.chapter;
    final bool playing = player.isPlaying && !player.isExternal;
    final DateTime now = DateTime.now();
    final String? bookId = book?.id;
    final String? chapterId = chapter?.id;
    if (_statsBookId != bookId || _statsChapterId != chapterId) {
      _statsBookId = bookId;
      _statsChapterId = chapterId;
      _statsPendingMilliseconds = 0;
      _statsTickAt = playing ? now : null;
      return;
    }
    if (!playing || book == null || chapter == null) {
      _statsTickAt = null;
      return;
    }
    final DateTime? previous = _statsTickAt;
    if (_wasPlaying && previous != null) {
      final int elapsed = now.difference(previous).inMilliseconds;
      if (elapsed > 0) {
        _statsPendingMilliseconds += math.min(elapsed, 15000);
      }
    }
    _statsTickAt = now;
    if (_statsPendingMilliseconds < 1000) return;
    final int seconds = _statsPendingMilliseconds ~/ 1000;
    _statsPendingMilliseconds %= 1000;
    listeningStats.recordListening(
      book: book,
      chapterId: chapter.id,
      elapsed: Duration(seconds: seconds),
      at: now,
    );
  }

  /// 一集播完：按每书循环模式决定重播、下一集或停止。
  void _handleCompleted() {
    final Book? book = player.book;
    final Chapter? chapter = player.chapter;
    if (book == null || chapter == null) return;
    library.flush();
    if (player.handleChapterCompleted()) return;
    if (player.isExternal) return;
    final int index = book.chapters.indexWhere(
      (Chapter item) => item.id == chapter.id,
    );
    final int? nextIndex = nextChapterIndex(
      currentIndex: index,
      chapterCount: book.chapters.length,
      mode: settings.playbackModeFor(book.id),
      autoPlayNext: settings.autoPlayNext,
    );
    if (nextIndex == null) return;
    unawaited(_playNext(book, book.chapters[nextIndex]));
  }

  Future<void> _playNext(Book book, Chapter chapter) async {
    try {
      final String? externalUrl = await play(book, chapter, restart: true);
      if (externalUrl != null) {
        player.reportError('下一集需要到官方页面播放：$externalUrl');
      }
    } catch (error) {
      player.reportError('自动连播失败：$error');
    }
  }

  /// 通知栏/耳机按键切上一集；当前已是第一集时原地不动。
  Future<bool> skipToPreviousChapter() => _skipChapter(-1, label: '已是第一集');

  /// 通知栏/耳机按键切下一集；当前已是最后一集时原地不动。
  Future<bool> skipToNextChapter() => _skipChapter(1, label: '已是最后一集');

  Future<bool> _skipChapter(int delta, {required String label}) async {
    final Book? book = player.book;
    final Chapter? chapter = player.chapter;
    if (book == null || chapter == null || book.chapters.isEmpty) {
      return false;
    }
    final int current = book.chapters.indexWhere(
      (Chapter item) => item.id == chapter.id,
    );
    final int target = current + delta;
    if (current < 0 || target < 0 || target >= book.chapters.length) {
      player.reportError(label);
      return false;
    }
    await _playNext(book, book.chapters[target]);
    return true;
  }

  List<ContentSource> _targetSources(String? sourceId) {
    if (sourceId != null && sourceId.isNotEmpty) {
      final ContentSource? source = registry.get(sourceId);
      return source == null ? <ContentSource>[] : <ContentSource>[source];
    }
    return enabledSources;
  }

  Future<SourceQueryResult> search(
    String keyword, {
    String? sourceId,
    int page = 1,
  }) async {
    final int safePage = page < 1 ? 1 : page;
    List<ContentSource> targets = _targetSources(sourceId);
    if (sourceId == null && !settings.aggregateSearch && targets.isNotEmpty) {
      targets = <ContentSource>[targets.first];
    }
    final SourceQueryResult result = await _query(
      targets,
      (ContentSource source) => source.search(keyword, page: safePage),
      keyword: keyword,
    );
    if (!settings.exactSearch) return result;
    return SourceQueryResult(
      books: filterExactSearch(result.books, keyword),
      failedSources: result.failedSources,
    );
  }

  /// 精确搜索：标题或作者必须完整包含关键词（不区分大小写）。
  @visibleForTesting
  static List<Book> filterExactSearch(List<Book> books, String keyword) {
    final String needle = keyword.trim().toLowerCase();
    if (needle.isEmpty) return books;
    return books
        .where(
          (Book book) =>
              book.title.toLowerCase().contains(needle) ||
              book.author.toLowerCase().contains(needle),
        )
        .toList();
  }

  Future<SourceQueryResult> catalog({
    String? sourceId,
    String category = '',
    int page = 1,
  }) {
    final int safePage = page < 1 ? 1 : page;
    return _query(
      _targetSources(sourceId),
      (ContentSource source) =>
          source.catalog(category: category, page: safePage),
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

  Future<Book?> findBookById(String id) async {
    if (player.book?.id == id) return player.book;
    for (final Book book in library.favorites) {
      if (book.id == id) return book;
    }
    for (final LibraryEntry entry in library.history) {
      if (entry.book.id == id) return entry.book;
    }
    return null;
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

  Future<void> playRadio(RadioStation station) async {
    final ContentSource? source = registry.get('custom_radio');
    if (source == null) throw StateError('电台数据源不可用');
    final Chapter chapter = Chapter(
      id: station.url,
      title: '直播',
      url: station.url,
      extra: const <String, dynamic>{'live': true},
    );
    final Book book = Book.create(
      sourceId: source.id,
      rawId: station.id,
      title: station.name,
      author: '网络直播',
      coverUrl: station.coverUrl,
      sourceUrl: station.url,
      category: station.category,
      chapters: <Chapter>[chapter],
      extra: const <String, dynamic>{'live': true},
    );
    final String? external = await play(book, chapter);
    if (external != null) throw StateError('这个电台需要外部页面播放：$external');
  }

  /// 播放一集。返回非空字符串表示这一集只能到外部页面播放。
  Future<String?> play(
    Book book,
    Chapter chapter, {
    bool restart = false,
  }) async {
    final ContentSource? source = registry.get(book.sourceId);
    if (source == null) {
      throw Exception('数据源 ${book.sourceId} 不可用，请到设置里检查');
    }
    // 快速连点或自动连播与手动点击重叠时，只让最后一次请求生效。
    final int requestId = ++_playRequestId;
    _cancelAutoCache();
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
    final StreamingContentSource? streamingSource =
        cachedPath == null && source is StreamingContentSource
        ? source as StreamingContentSource
        : null;
    final LibraryEntry? existing = library.entryFor(book.id);
    Duration startAt = Duration.zero;
    if (!restart &&
        existing != null &&
        existing.chapterId == chapter.id &&
        existing.position < (chapter.duration ?? Duration.zero)) {
      startAt = existing.position;
      final int rewindMs = settings.resumeRewindSeconds * 1000;
      if (rewindMs > 0 && startAt > Duration.zero) {
        final int remaining = startAt.inMilliseconds - rewindMs;
        startAt = Duration(milliseconds: remaining < 0 ? 0 : remaining);
      }
    }
    final bool played = await player.play(
      book,
      chapter,
      playable,
      startAt: startAt,
      speed: settings.speedFor(book.id),
      volume: settings.volumeFor(book.id),
      skipSilenceEnabled: settings.skipSilence,
      skipIntroSeconds: settings.skipIntroFor(book.id),
      skipOutroSeconds: settings.skipOutroFor(book.id),
      audioEffect: settings.audioEffect,
      notificationLayout: settings.notificationLayout,
      notificationSeekStepSeconds: settings.seekStepSeconds,
      audioSourceBuilder: streamingSource == null
          ? null
          : (Object? tag) =>
                streamingSource.createAudioSource(book, chapter, tag: tag),
    );
    if (!played && playable.kind == PlayableKind.external) {
      return playable.url;
    }
    if (played && requestId == _playRequestId) {
      _maybeAutoCache(book, chapter);
    }
    return null;
  }

  Future<void> setBookSpeed(String bookId, double value) async {
    await settings.setBookSpeed(bookId, value);
    if (player.book?.id == bookId) {
      await player.setSpeed(settings.speedFor(bookId));
    }
  }

  Future<void> setBookVolume(String bookId, double value) async {
    await settings.setBookVolume(bookId, value);
    if (player.book?.id == bookId) {
      await player.setVolume(settings.volumeFor(bookId));
    }
  }

  Future<void> setBookSkip(
    String bookId, {
    int? introSeconds,
    int? outroSeconds,
  }) async {
    await settings.setBookSkip(
      bookId,
      introSeconds: introSeconds,
      outroSeconds: outroSeconds,
    );
    if (player.book?.id == bookId) {
      player.setSkipTimes(
        introSeconds: settings.skipIntroFor(bookId),
        outroSeconds: settings.skipOutroFor(bookId),
      );
    }
  }

  Future<void> _applySyncedPlaybackSettings(Map<String, dynamic> value) async {
    await settings.applyPlaybackSettings(value);
    final Book? current = player.book;
    if (current == null) return;
    await player.setSpeed(settings.speedFor(current.id));
    await player.setVolume(settings.volumeFor(current.id));
    player.setSkipTimes(
      introSeconds: settings.skipIntroFor(current.id),
      outroSeconds: settings.skipOutroFor(current.id),
    );
  }

  Future<void> setSkipSilence(bool value) async {
    await settings.setSkipSilence(value);
    await player.setSkipSilenceEnabled(value);
  }

  Future<void> setAudioEffect(String value) async {
    await settings.setAudioEffect(value);
    await player.setAudioEffect(settings.audioEffect);
  }

  Future<void> setPlayerAppearance(String value) =>
      settings.setPlayerAppearance(value);

  Future<void> setNotificationLayout(String value) async {
    await settings.setNotificationLayout(value);
    player.setNotificationLayout(
      settings.notificationLayout,
      seekStepSeconds: settings.seekStepSeconds,
    );
  }

  void _cancelAutoCache() {
    _autoCacheTimer?.cancel();
    _autoCacheTimer = null;
    _warmToken += 1;
  }

  /// 播放时按「当前集 + 之后 N 集」延迟预取。
  ///
  /// 每次播放都重新计算窗口：已经在缓存里的直接跳过，所以切到下一集时
  /// 只会补上窗口里还缺的那几集，不会重复下载。
  void _maybeAutoCache(Book book, Chapter chapter) {
    if (!settings.autoCache ||
        player.isLive ||
        registry.get(book.sourceId) is StreamingContentSource) {
      return;
    }
    final List<Chapter> window = autoCacheWindow(book, chapter);
    if (window.isEmpty) return;
    final int token = ++_warmToken;

    void start() {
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

    final int delay = settings.autoCacheDelaySeconds;
    if (delay == 0) {
      start();
    } else {
      _autoCacheTimer = Timer(Duration(seconds: delay), () {
        if (token != _warmToken) return;
        _autoCacheTimer = null;
        start();
      });
    }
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
    if (playable.kind == PlayableKind.external ||
        playable.kind == PlayableKind.stream) {
      return false;
    }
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
    _cancelAutoCache();
    if (_wakelockEnabled) {
      _wakelockEnabled = false;
      try {
        unawaited(WakelockPlus.disable().catchError((Object _) {}));
      } catch (_) {
        // 忽略平台缺失。
      }
    }
    library.flush();
    listeningStats.flush();
    settings.removeListener(_onSettingsChanged);
    logins.removeListener(_onLoginsChanged);
    radioStations.removeListener(_onContentDirectoriesChanged);
    localFolders.removeListener(_onContentDirectoriesChanged);
    storageAccounts.removeListener(_onContentDirectoriesChanged);
    smbAccounts.removeListener(_onContentDirectoriesChanged);
    pluginSources.removeListener(_onPluginSourcesChanged);
    loginRequest.dispose();
    library.removeListener(_onLibraryChanged);
    player.removeListener(_onPlayerChanged);
    player.dispose();
    cloudSync?.dispose();
    if (mcp != null) unawaited(mcp!.dispose());
    pluginSources.dispose();
    plugins.dispose();
    unawaited(smbSource.dispose());
    smbAccounts.dispose();
    multiWebDav.close();
    storageAccounts.dispose();
    localFolders.dispose();
    radioStations.dispose();
    tts.dispose();
    ebooks.dispose();
    transcripts.dispose();
    listeningStats.dispose();
    cache.dispose();
    super.dispose();
  }
}
