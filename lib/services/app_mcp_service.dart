import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';
import '../sources/source.dart';
import 'library_store.dart';
import 'mcp_server.dart';

class AppMcpConfig {
  const AppMcpConfig({
    this.port = AppMcpConfigStore.defaultPort,
    this.token = '',
  });

  final int port;
  final String token;
}

/// MCP 的独立配置存储。保存配置不会启动服务。
class AppMcpConfigStore {
  AppMcpConfigStore(this._prefs)
    : _port = _validStoredPort(_prefs.getInt(_kPort)),
      _token = _prefs.getString(_kToken) ?? '';

  static const int defaultPort = 8765;
  static const String _kPort = 'app_mcp_port_v1';
  static const String _kToken = 'app_mcp_token_v1';

  final SharedPreferences _prefs;
  int _port;
  String _token;

  AppMcpConfig get value => AppMcpConfig(port: _port, token: _token);

  static int _validStoredPort(int? value) {
    return value != null && value >= 0 && value <= 65535 ? value : defaultPort;
  }

  static void validatePort(int port) {
    if (port < 0 || port > 65535) {
      throw ArgumentError.value(port, 'port', '端口必须在 0–65535 之间');
    }
  }

  static String validateToken(String token) {
    final String value = token.trim();
    if (value.length > 256) {
      throw ArgumentError('令牌不能超过 256 个字符');
    }
    for (final int rune in value.runes) {
      if (rune < 33 || rune > 126) {
        throw ArgumentError('令牌只能包含不含空格的可见 ASCII 字符');
      }
    }
    return value;
  }

  Future<void> save({required int port, required String token}) async {
    validatePort(port);
    final String normalizedToken = validateToken(token);
    await _prefs.setInt(_kPort, port);
    await _prefs.setString(_kToken, normalizedToken);
    _port = port;
    _token = normalizedToken;
  }
}

enum AppMcpServiceStatus { stopped, starting, running, stopping }

@immutable
class AppMcpState {
  const AppMcpState({required this.status, this.port = 0, this.error});

  const AppMcpState.stopped() : this(status: AppMcpServiceStatus.stopped);

  final AppMcpServiceStatus status;
  final int port;
  final String? error;

  bool get running => status == AppMcpServiceStatus.running;
  bool get busy =>
      status == AppMcpServiceStatus.starting ||
      status == AppMcpServiceStatus.stopping;

  String? get address => running ? 'http://127.0.0.1:$port' : null;
  String? get endpoint => running ? '$address/mcp' : null;
}

/// 聚合搜索/目录的真实结果；failedSources 不使用空列表掩盖源失败。
class AppMcpQueryResult {
  const AppMcpQueryResult({
    this.books = const <Book>[],
    this.failedSources = const <String>[],
  });

  final List<Book> books;
  final List<String> failedSources;
}

/// 播放引擎的可序列化快照，由主控制器适配层提供。
class AppMcpPlaybackSnapshot {
  const AppMcpPlaybackSnapshot({
    this.book,
    this.chapter,
    this.hasPlayable = false,
    this.isPlaying = false,
    this.isBuffering = false,
    this.isExternal = false,
    this.isLive = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.error,
  });

  final Book? book;
  final Chapter? chapter;
  final bool hasPlayable;
  final bool isPlaying;
  final bool isBuffering;
  final bool isExternal;
  final bool isLive;
  final Duration position;
  final Duration duration;
  final String? error;
}

typedef AppMcpSearchCallback =
    Future<AppMcpQueryResult> Function(String keyword, {String? sourceId});
typedef AppMcpCatalogCallback =
    Future<AppMcpQueryResult> Function({String? sourceId, String? category});
typedef AppMcpFindBookCallback = Future<Book?> Function(String bookId);
typedef AppMcpOpenBookCallback = Future<Book> Function(Book book);
typedef AppMcpPlayChapterCallback =
    Future<String?> Function(
      Book book,
      Chapter chapter, {
      required bool restart,
    });
typedef AppMcpPlaybackAction = Future<void> Function();

/// 主控制器只需适配这一组依赖，AppMcpService 不反向持有 AppController。
class AppMcpDependencies {
  const AppMcpDependencies({
    required this.search,
    required this.catalog,
    required this.favorites,
    required this.history,
    required this.sources,
    required this.enabledSourceIds,
    required this.openBook,
    required this.playChapter,
    required this.pause,
    required this.resume,
    required this.stop,
    required this.playback,
    this.findBook,
  });

  final AppMcpSearchCallback search;
  final AppMcpCatalogCallback catalog;
  final List<Book> Function() favorites;
  final List<LibraryEntry> Function() history;
  final List<ContentSource> Function() sources;
  final Set<String> Function() enabledSourceIds;
  final AppMcpOpenBookCallback openBook;
  final AppMcpPlayChapterCallback playChapter;
  final AppMcpPlaybackAction pause;
  final AppMcpPlaybackAction resume;
  final AppMcpPlaybackAction stop;
  final AppMcpPlaybackSnapshot Function() playback;

  /// 可从未知 bookId 找回书籍；为空时仍可使用搜索缓存、收藏、历史和当前书。
  final AppMcpFindBookCallback? findBook;
}

/// 真实应用能力到 HTTP JSON-RPC MCP 的独立适配层。
class AppMcpService {
  AppMcpService._({required this._dependencies, required this.settings});

  static const String loopbackAddress = '127.0.0.1';
  static const int maxCachedBooks = 200;
  static const int maxPageSize = 100;

  final AppMcpDependencies _dependencies;
  final AppMcpConfigStore settings;
  final ValueNotifier<AppMcpState> state = ValueNotifier<AppMcpState>(
    const AppMcpState.stopped(),
  );
  final Map<String, Book> _bookCache = <String, Book>{};

  McpServer? _server;
  bool _disposed = false;

  AppMcpState get value => state.value;
  bool get running => value.running;
  int get port => value.port;
  String? get address => value.address;
  String? get endpoint => value.endpoint;
  String? get lastError => value.error;

  /// 创建及读取配置均不自动启动服务。
  static Future<AppMcpService> create({
    required AppMcpDependencies dependencies,
    SharedPreferences? preferences,
  }) async {
    return AppMcpService._(
      dependencies: dependencies,
      settings: AppMcpConfigStore(
        preferences ?? await SharedPreferences.getInstance(),
      ),
    );
  }

  Future<void> start() async {
    _ensureNotDisposed();
    if (running) return;
    if (value.status != AppMcpServiceStatus.stopped) {
      throw StateError('MCP 服务正在变更状态，请稍后重试');
    }
    final AppMcpConfig config = settings.value;
    AppMcpConfigStore.validatePort(config.port);
    AppMcpConfigStore.validateToken(config.token);
    _setState(const AppMcpState(status: AppMcpServiceStatus.starting));
    final McpServer server = McpServer(token: config.token);
    for (final McpTool tool in _buildTools()) {
      server.registerTool(tool);
    }
    try {
      await server.start(port: config.port);
      _server = server;
      _setState(
        AppMcpState(status: AppMcpServiceStatus.running, port: server.port),
      );
    } catch (error) {
      await server.stop();
      _server = null;
      _setState(
        AppMcpState(
          status: AppMcpServiceStatus.stopped,
          error: _errorText(error),
        ),
      );
      rethrow;
    }
  }

  Future<void> stop() async {
    if (value.status == AppMcpServiceStatus.stopped) return;
    if (value.status != AppMcpServiceStatus.running) {
      throw StateError('MCP 服务正在变更状态，请稍后重试');
    }
    _setState(
      AppMcpState(status: AppMcpServiceStatus.stopping, port: value.port),
    );
    try {
      await _server?.stop();
      _setState(const AppMcpState.stopped());
    } catch (error) {
      _setState(
        AppMcpState(
          status: AppMcpServiceStatus.stopped,
          error: _errorText(error),
        ),
      );
      rethrow;
    } finally {
      _server = null;
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    if (value.status != AppMcpServiceStatus.stopped) await stop();
    _disposed = true;
    _bookCache.clear();
    state.dispose();
  }

  void _ensureNotDisposed() {
    if (_disposed) throw StateError('AppMcpService 已释放');
  }

  void _setState(AppMcpState next) {
    state.value = next;
  }

  static String _errorText(Object error) {
    final String value = error.toString();
    return value.startsWith('Exception: ') ? value.substring(11) : value;
  }

  List<McpTool> _buildTools() {
    return <McpTool>[
      McpTool(
        name: 'search_books',
        description: '通过应用已启用或指定的真实书源搜索书籍，默认返回前 50 条。',
        inputSchema: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'keyword': <String, dynamic>{
              'type': 'string',
              'minLength': 1,
              'maxLength': 200,
            },
            'sourceId': <String, dynamic>{
              'type': 'string',
              'minLength': 1,
              'maxLength': 128,
            },
            'limit': _limitSchema(),
          },
          'required': <String>['keyword'],
          'additionalProperties': false,
        },
        handler: _searchBooks,
      ),
      McpTool(
        name: 'list_favorites',
        description: '分页读取应用真实收藏列表。',
        inputSchema: _pageSchema(),
        handler: _listFavorites,
      ),
      McpTool(
        name: 'list_history',
        description: '按最近收听顺序分页读取真实历史与续播位置。',
        inputSchema: _pageSchema(),
        handler: _listHistory,
      ),
      McpTool(
        name: 'play_chapter',
        description:
            '按 bookId 和章节 id 或从 1 开始的 chapterIndex 播放。书籍须来自搜索缓存、书库、当前播放或 findBook。',
        inputSchema: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'bookId': <String, dynamic>{
              'type': 'string',
              'minLength': 1,
              'maxLength': 512,
            },
            'chapterId': <String, dynamic>{
              'type': 'string',
              'minLength': 1,
              'maxLength': 512,
            },
            'chapterIndex': <String, dynamic>{
              'type': 'integer',
              'minimum': 1,
              'maximum': 1000000,
            },
            'restart': <String, dynamic>{'type': 'boolean'},
          },
          'required': <String>['bookId'],
          'oneOf': <Map<String, dynamic>>[
            <String, dynamic>{
              'required': <String>['chapterId'],
            },
            <String, dynamic>{
              'required': <String>['chapterIndex'],
            },
          ],
          'additionalProperties': false,
        },
        handler: _playChapter,
      ),
      McpTool(
        name: 'pause_playback',
        description: '暂停当前应用内音频；重复暂停为幂等操作。',
        inputSchema: _emptySchema(),
        handler: _pausePlayback,
      ),
      McpTool(
        name: 'resume_playback',
        description: '继续当前应用内音频；不会把外部页面播放伪报为成功。',
        inputSchema: _emptySchema(),
        handler: _resumePlayback,
      ),
      McpTool(
        name: 'stop_playback',
        description: '停止当前播放并将播放位置交由真实播放服务处理。',
        inputSchema: _emptySchema(),
        handler: _stopPlayback,
      ),
      McpTool(
        name: 'list_sources',
        description: '列出已注册书源、能力和启用状态。',
        inputSchema: _emptySchema(),
        handler: _listSources,
      ),
      McpTool(
        name: 'source_catalog',
        description: '读取指定书源或全部已启用书源的真实目录首页。',
        inputSchema: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'sourceId': <String, dynamic>{
              'type': 'string',
              'minLength': 1,
              'maxLength': 128,
            },
            'category': <String, dynamic>{'type': 'string', 'maxLength': 200},
            'limit': _limitSchema(),
          },
          'additionalProperties': false,
        },
        handler: _sourceCatalog,
      ),
      McpTool(
        name: 'test_source_search',
        description: '直接调用一个已注册书源的搜索接口进行测试，可指定页码。',
        inputSchema: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'sourceId': <String, dynamic>{
              'type': 'string',
              'minLength': 1,
              'maxLength': 128,
            },
            'keyword': <String, dynamic>{
              'type': 'string',
              'minLength': 1,
              'maxLength': 200,
            },
            'page': <String, dynamic>{
              'type': 'integer',
              'minimum': 1,
              'maximum': 10000,
            },
            'limit': _limitSchema(),
          },
          'required': <String>['sourceId', 'keyword'],
          'additionalProperties': false,
        },
        handler: _testSourceSearch,
      ),
    ];
  }

  static Map<String, dynamic> _limitSchema() => <String, dynamic>{
    'type': 'integer',
    'minimum': 1,
    'maximum': maxPageSize,
    'default': 50,
  };

  static Map<String, dynamic> _pageSchema() => <String, dynamic>{
    'type': 'object',
    'properties': <String, dynamic>{
      'offset': <String, dynamic>{
        'type': 'integer',
        'minimum': 0,
        'maximum': 1000000,
      },
      'limit': _limitSchema(),
    },
    'additionalProperties': false,
  };

  static Map<String, dynamic> _emptySchema() => <String, dynamic>{
    'type': 'object',
    'additionalProperties': false,
  };

  Future<Map<String, dynamic>> _searchBooks(
    Map<String, dynamic> arguments,
  ) async {
    _checkKeys(arguments, const <String>{'keyword', 'sourceId', 'limit'});
    final String keyword = _requiredString(arguments, 'keyword', 200);
    final String? sourceId = _optionalString(arguments, 'sourceId', 128);
    final int limit = _optionalInt(arguments, 'limit', 1, maxPageSize) ?? 50;
    if (sourceId != null) {
      final ContentSource source = _source(sourceId);
      if (!source.supportsSearch) {
        throw McpToolException('书源 ${source.name} 不支持搜索');
      }
    }
    final AppMcpQueryResult result = await _dependencies.search(
      keyword,
      sourceId: sourceId,
    );
    final List<Book> books = _take(result.books, limit);
    _remember(books);
    return <String, dynamic>{
      'keyword': keyword,
      'sourceId': sourceId,
      'count': books.length,
      'books': books.map(_bookJson).toList(),
      'failedSources': List<String>.of(result.failedSources),
    };
  }

  Future<Map<String, dynamic>> _listFavorites(
    Map<String, dynamic> arguments,
  ) async {
    _checkKeys(arguments, const <String>{'offset', 'limit'});
    final int offset = _optionalInt(arguments, 'offset', 0, 1000000) ?? 0;
    final int limit = _optionalInt(arguments, 'limit', 1, maxPageSize) ?? 50;
    final List<Book> all = _dependencies.favorites();
    final List<Book> books = _slice(all, offset, limit);
    _remember(books);
    return <String, dynamic>{
      'total': all.length,
      'offset': offset,
      'count': books.length,
      'books': books.map(_bookJson).toList(),
    };
  }

  Future<Map<String, dynamic>> _listHistory(
    Map<String, dynamic> arguments,
  ) async {
    _checkKeys(arguments, const <String>{'offset', 'limit'});
    final int offset = _optionalInt(arguments, 'offset', 0, 1000000) ?? 0;
    final int limit = _optionalInt(arguments, 'limit', 1, maxPageSize) ?? 50;
    final List<LibraryEntry> all = _dependencies.history();
    final List<LibraryEntry> entries = _slice(all, offset, limit);
    _remember(entries.map((LibraryEntry entry) => entry.book));
    return <String, dynamic>{
      'total': all.length,
      'offset': offset,
      'count': entries.length,
      'items': entries.map(_historyJson).toList(),
    };
  }

  Future<Map<String, dynamic>> _playChapter(
    Map<String, dynamic> arguments,
  ) async {
    _checkKeys(arguments, const <String>{
      'bookId',
      'chapterId',
      'chapterIndex',
      'restart',
    });
    final String bookId = _requiredString(arguments, 'bookId', 512);
    final String? chapterId = _optionalString(arguments, 'chapterId', 512);
    final int? chapterIndex = _optionalInt(
      arguments,
      'chapterIndex',
      1,
      1000000,
    );
    if ((chapterId == null) == (chapterIndex == null)) {
      throw const McpToolException('chapterId 与 chapterIndex 必须且只能提供一个');
    }
    final bool restart = _optionalBool(arguments, 'restart') ?? false;
    final Book original = await _findBook(bookId);
    final Book book = await _dependencies.openBook(original);
    if (book.id != bookId) {
      throw const McpToolException('书源详情返回了不匹配的 bookId');
    }
    _remember(<Book>[book]);
    if (book.chapters.isEmpty) {
      throw const McpToolException('书籍详情没有可播放章节');
    }
    Chapter chapter;
    if (chapterId != null) {
      final int index = book.chapters.indexWhere(
        (Chapter item) => item.id == chapterId,
      );
      if (index < 0) throw const McpToolException('chapterId 不在书籍目录中');
      chapter = book.chapters[index];
    } else {
      if (chapterIndex! > book.chapters.length) {
        throw McpToolException(
          'chapterIndex 超出目录范围（共 ${book.chapters.length} 集）',
        );
      }
      chapter = book.chapters[chapterIndex - 1];
    }

    final String? externalUrl = await _dependencies.playChapter(
      book,
      chapter,
      restart: restart,
    );
    final AppMcpPlaybackSnapshot playback = _dependencies.playback();
    final bool matches =
        playback.book?.id == book.id && playback.chapter?.id == chapter.id;
    if (externalUrl != null || playback.isExternal) {
      return <String, dynamic>{
        'status': 'external_required',
        'played': false,
        'book': _bookJson(book),
        'chapter': _chapterJson(chapter),
        'externalUrl': externalUrl,
        'playback': _playbackJson(playback),
      };
    }
    final String? playbackError = playback.error?.trim();
    if (matches &&
        playbackError != null &&
        playbackError.isNotEmpty &&
        !playback.isPlaying &&
        !playback.isBuffering) {
      throw McpToolException('播放失败：$playbackError');
    }
    final String status;
    if (!matches) {
      status = 'not_current';
    } else if (playback.isPlaying) {
      status = 'playing';
    } else if (playback.isBuffering) {
      status = 'buffering';
    } else {
      status = 'loaded';
    }
    return <String, dynamic>{
      'status': status,
      'played': matches && (playback.isPlaying || playback.isBuffering),
      'book': _bookJson(book),
      'chapter': _chapterJson(chapter),
      'externalUrl': null,
      'playback': _playbackJson(playback),
    };
  }

  Future<Map<String, dynamic>> _pausePlayback(
    Map<String, dynamic> arguments,
  ) async {
    _checkKeys(arguments, const <String>{});
    final AppMcpPlaybackSnapshot before = _dependencies.playback();
    _requireAppAudio(before);
    if (before.isPlaying) await _dependencies.pause();
    return <String, dynamic>{
      'action': 'pause',
      'changed': before.isPlaying,
      'playback': _playbackJson(_dependencies.playback()),
    };
  }

  Future<Map<String, dynamic>> _resumePlayback(
    Map<String, dynamic> arguments,
  ) async {
    _checkKeys(arguments, const <String>{});
    final AppMcpPlaybackSnapshot before = _dependencies.playback();
    _requireAppAudio(before);
    if (!before.isPlaying) await _dependencies.resume();
    return <String, dynamic>{
      'action': 'resume',
      'changed': !before.isPlaying,
      'playback': _playbackJson(_dependencies.playback()),
    };
  }

  Future<Map<String, dynamic>> _stopPlayback(
    Map<String, dynamic> arguments,
  ) async {
    _checkKeys(arguments, const <String>{});
    final AppMcpPlaybackSnapshot before = _dependencies.playback();
    if (before.hasPlayable) await _dependencies.stop();
    return <String, dynamic>{
      'action': 'stop',
      'changed': before.hasPlayable,
      'playback': _playbackJson(_dependencies.playback()),
    };
  }

  Future<Map<String, dynamic>> _listSources(
    Map<String, dynamic> arguments,
  ) async {
    _checkKeys(arguments, const <String>{});
    final Set<String> enabled = _dependencies.enabledSourceIds();
    final List<ContentSource> sources = _dependencies.sources();
    return <String, dynamic>{
      'count': sources.length,
      'sources': sources
          .map(
            (ContentSource source) => <String, dynamic>{
              'id': source.id,
              'name': source.name,
              'description': source.description,
              'group': source.group,
              'enabled': enabled.contains(source.id),
              'supportsSearch': source.supportsSearch,
              'supportsCatalog': source.supportsCatalog,
              'supportsImport': source.supportsImport,
              'needsLogin': source.needsLogin,
              'categories': List<String>.of(source.categories),
            },
          )
          .toList(),
    };
  }

  Future<Map<String, dynamic>> _sourceCatalog(
    Map<String, dynamic> arguments,
  ) async {
    _checkKeys(arguments, const <String>{'sourceId', 'category', 'limit'});
    final String? sourceId = _optionalString(arguments, 'sourceId', 128);
    final String category =
        _optionalString(arguments, 'category', 200, allowEmpty: true) ?? '';
    final int limit = _optionalInt(arguments, 'limit', 1, maxPageSize) ?? 50;
    if (sourceId != null) {
      final ContentSource source = _source(sourceId);
      if (!source.supportsCatalog) {
        throw McpToolException('书源 ${source.name} 不支持目录');
      }
    }
    final AppMcpQueryResult result = await _dependencies.catalog(
      sourceId: sourceId,
      category: category,
    );
    final List<Book> books = _take(result.books, limit);
    _remember(books);
    return <String, dynamic>{
      'sourceId': sourceId,
      'category': category,
      'count': books.length,
      'books': books.map(_bookJson).toList(),
      'failedSources': List<String>.of(result.failedSources),
    };
  }

  Future<Map<String, dynamic>> _testSourceSearch(
    Map<String, dynamic> arguments,
  ) async {
    _checkKeys(arguments, const <String>{
      'sourceId',
      'keyword',
      'page',
      'limit',
    });
    final String sourceId = _requiredString(arguments, 'sourceId', 128);
    final String keyword = _requiredString(arguments, 'keyword', 200);
    final int page = _optionalInt(arguments, 'page', 1, 10000) ?? 1;
    final int limit = _optionalInt(arguments, 'limit', 1, maxPageSize) ?? 50;
    final ContentSource source = _source(sourceId);
    if (!source.supportsSearch) {
      throw McpToolException('书源 ${source.name} 不支持搜索');
    }
    List<Book> found;
    try {
      found = await source.search(keyword, page: page);
    } on LoginRequiredException catch (error) {
      throw McpToolException('书源 ${source.name}：${error.message}');
    }
    final List<Book> books = _take(found, limit);
    _remember(books);
    return <String, dynamic>{
      'sourceId': source.id,
      'keyword': keyword,
      'page': page,
      'count': books.length,
      'books': books.map(_bookJson).toList(),
    };
  }

  ContentSource _source(String id) {
    for (final ContentSource source in _dependencies.sources()) {
      if (source.id == id) return source;
    }
    throw const McpToolException('指定书源不存在或尚未注册');
  }

  Future<Book> _findBook(String id) async {
    final Book? current = _dependencies.playback().book;
    if (current?.id == id) return current!;
    final Book? cached = _bookCache[id];
    if (cached != null) return cached;
    for (final Book book in _dependencies.favorites()) {
      if (book.id == id) return book;
    }
    for (final LibraryEntry entry in _dependencies.history()) {
      if (entry.book.id == id) return entry.book;
    }
    final Book? found = await _dependencies.findBook?.call(id);
    if (found == null || found.id != id) {
      throw const McpToolException('找不到指定书籍，请先搜索、读取目录或加入书库');
    }
    _remember(<Book>[found]);
    return found;
  }

  void _remember(Iterable<Book> books) {
    for (final Book book in books) {
      if (book.id.isEmpty) continue;
      _bookCache.remove(book.id);
      _bookCache[book.id] = book;
    }
    while (_bookCache.length > maxCachedBooks) {
      _bookCache.remove(_bookCache.keys.first);
    }
  }

  static void _requireAppAudio(AppMcpPlaybackSnapshot playback) {
    if (!playback.hasPlayable) {
      throw const McpToolException('当前没有可控制的播放内容');
    }
    if (playback.isExternal) {
      throw const McpToolException('外部页面内容不能在应用内暂停或继续');
    }
  }

  static Map<String, dynamic> _bookJson(Book book) {
    final Object? rawCount = book.extra['chapterCount'];
    final int chapterCount = book.chapters.isNotEmpty
        ? book.chapters.length
        : rawCount is int && rawCount >= 0
        ? rawCount
        : 0;
    return <String, dynamic>{
      'id': book.id,
      'sourceId': book.sourceId,
      'rawId': book.rawId,
      'title': book.title,
      'author': book.author,
      'coverUrl': book.coverUrl,
      'description': book.description,
      'sourceUrl': book.sourceUrl,
      'category': book.category,
      'chapterCount': chapterCount,
      'catalogLoaded': book.chapters.isNotEmpty,
    };
  }

  static Map<String, dynamic> _chapterJson(Chapter chapter) =>
      <String, dynamic>{
        'id': chapter.id,
        'title': chapter.title,
        'url': chapter.url,
        'durationMs': chapter.duration?.inMilliseconds,
      };

  static Map<String, dynamic> _historyJson(LibraryEntry entry) =>
      <String, dynamic>{
        'book': _bookJson(entry.book),
        'chapterId': entry.chapterId,
        'chapterTitle': entry.chapterTitle,
        'chapterDurationMs': entry.chapterDuration.inMilliseconds,
        'positionMs': entry.position.inMilliseconds,
        'progress': entry.progress,
        'updatedAt': entry.updatedAt.toUtc().toIso8601String(),
      };

  static Map<String, dynamic> _playbackJson(AppMcpPlaybackSnapshot playback) =>
      <String, dynamic>{
        'hasPlayable': playback.hasPlayable,
        'isPlaying': playback.isPlaying,
        'isBuffering': playback.isBuffering,
        'isExternal': playback.isExternal,
        'isLive': playback.isLive,
        'bookId': playback.book?.id,
        'bookTitle': playback.book?.title,
        'chapterId': playback.chapter?.id,
        'chapterTitle': playback.chapter?.title,
        'positionMs': playback.position.inMilliseconds,
        'durationMs': playback.duration.inMilliseconds,
        'error': playback.error,
      };

  static List<T> _take<T>(List<T> values, int limit) {
    return values.length <= limit
        ? List<T>.of(values)
        : List<T>.of(values.take(limit));
  }

  static List<T> _slice<T>(List<T> values, int offset, int limit) {
    if (offset >= values.length) return <T>[];
    final int end = offset + limit < values.length
        ? offset + limit
        : values.length;
    return List<T>.of(values.sublist(offset, end));
  }

  static void _checkKeys(Map<String, dynamic> arguments, Set<String> allowed) {
    final List<String> unknown = arguments.keys
        .where((String key) => !allowed.contains(key))
        .toList();
    if (unknown.isNotEmpty) {
      unknown.sort();
      throw McpToolException('未知参数：${unknown.join(', ')}');
    }
  }

  static String _requiredString(
    Map<String, dynamic> arguments,
    String key,
    int maxLength,
  ) {
    final String? value = _optionalString(arguments, key, maxLength);
    if (value == null) throw McpToolException('$key 不能为空');
    return value;
  }

  static String? _optionalString(
    Map<String, dynamic> arguments,
    String key,
    int maxLength, {
    bool allowEmpty = false,
  }) {
    final Object? value = arguments[key];
    if (value == null && !arguments.containsKey(key)) return null;
    if (value is! String) throw McpToolException('$key 必须是字符串');
    final String normalized = value.trim();
    if (!allowEmpty && normalized.isEmpty) {
      throw McpToolException('$key 不能为空');
    }
    if (normalized.length > maxLength) {
      throw McpToolException('$key 不能超过 $maxLength 个字符');
    }
    return normalized;
  }

  static int? _optionalInt(
    Map<String, dynamic> arguments,
    String key,
    int minimum,
    int maximum,
  ) {
    final Object? value = arguments[key];
    if (value == null && !arguments.containsKey(key)) return null;
    if (value is! int) throw McpToolException('$key 必须是整数');
    if (value < minimum || value > maximum) {
      throw McpToolException('$key 必须在 $minimum–$maximum 之间');
    }
    return value;
  }

  static bool? _optionalBool(Map<String, dynamic> arguments, String key) {
    final Object? value = arguments[key];
    if (value == null && !arguments.containsKey(key)) return null;
    if (value is! bool) throw McpToolException('$key 必须是布尔值');
    return value;
  }
}
