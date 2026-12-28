import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/app_mcp_service.dart';
import 'package:tingshu_app/services/library_store.dart';
import 'package:tingshu_app/sources/source.dart';

/// 本测试的所有 URL 都来自 service.endpoint，仅恢复真实回环 socket。
class _LoopbackHttpOverrides extends HttpOverrides {}

class _FakeSource extends ContentSource {
  _FakeSource(this.books);

  final List<Book> books;
  String? lastKeyword;
  int? lastPage;
  Object? searchError;

  @override
  String get id => 'fake';

  @override
  String get name => '假书源';

  @override
  String get description => '离线测试书源';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => const <String>['科幻', '历史'];

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    lastKeyword = keyword;
    lastPage = page;
    final Object? error = searchError;
    if (error != null) throw error;
    return books;
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) {
    throw UnimplementedError('测试不会解析或播放真实音频');
  }
}

Book _book({bool withChapters = false}) {
  return Book.create(
    sourceId: 'fake',
    rawId: 'book-1',
    title: '真实测试书',
    author: '测试作者',
    coverUrl: 'https://example.invalid/cover.jpg',
    description: 'fake 回调返回，不访问网络',
    category: '测试',
    chapters: withChapters
        ? <Chapter>[
            Chapter(
              id: 'c1',
              title: '第一章',
              duration: const Duration(minutes: 10),
              extra: <String, dynamic>{'unsafe': Object()},
            ),
            const Chapter(id: 'c2', title: '第二章'),
          ]
        : const <Chapter>[],
    extra: <String, dynamic>{'unsafe': Object(), 'chapterCount': 2},
  );
}

AppMcpPlaybackSnapshot _playback({
  Book? book,
  Chapter? chapter,
  bool hasPlayable = false,
  bool playing = false,
  bool external = false,
  String? error,
}) {
  return AppMcpPlaybackSnapshot(
    book: book,
    chapter: chapter,
    hasPlayable: hasPlayable,
    isPlaying: playing,
    isExternal: external,
    position: const Duration(seconds: 12),
    duration: const Duration(minutes: 10),
    error: error,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppMcpService service;
  late AppMcpConfigStore config;
  late HttpOverrides? previousHttpOverrides;
  late _FakeSource source;
  late List<Book> favorites;
  late List<LibraryEntry> history;
  late AppMcpPlaybackSnapshot playback;
  late AppMcpQueryResult searchResult;
  late AppMcpQueryResult catalogResult;
  late String? externalUrl;
  late String? searchedKeyword;
  late String? searchedSourceId;
  late String? catalogSourceId;
  late String? catalogCategory;
  late Chapter? playedChapter;
  late bool? playedRestart;
  late int searchCalls;
  late int playCalls;
  late int openCalls;

  setUp(() async {
    previousHttpOverrides = HttpOverrides.current;
    HttpOverrides.global = _LoopbackHttpOverrides();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final Book listedBook = _book();
    source = _FakeSource(<Book>[listedBook]);
    favorites = <Book>[listedBook];
    history = <LibraryEntry>[
      LibraryEntry(
        book: listedBook,
        chapterId: 'c1',
        chapterTitle: '第一章',
        chapterDuration: const Duration(minutes: 10),
        position: const Duration(seconds: 12),
        updatedAt: DateTime.utc(2026, 1, 2, 3, 4, 5),
      ),
    ];
    playback = _playback();
    searchResult = AppMcpQueryResult(
      books: <Book>[listedBook],
      failedSources: const <String>['离线坏源'],
    );
    catalogResult = AppMcpQueryResult(books: <Book>[listedBook]);
    externalUrl = null;
    searchedKeyword = null;
    searchedSourceId = null;
    catalogSourceId = null;
    catalogCategory = null;
    playedChapter = null;
    playedRestart = null;
    searchCalls = 0;
    playCalls = 0;
    openCalls = 0;

    final AppMcpDependencies dependencies = AppMcpDependencies(
      search: (String keyword, {String? sourceId}) async {
        searchCalls += 1;
        searchedKeyword = keyword;
        searchedSourceId = sourceId;
        return searchResult;
      },
      catalog: ({String? sourceId, String? category}) async {
        catalogSourceId = sourceId;
        catalogCategory = category;
        return catalogResult;
      },
      favorites: () => favorites,
      history: () => history,
      sources: () => <ContentSource>[source],
      enabledSourceIds: () => const <String>{'fake'},
      openBook: (Book book) async {
        openCalls += 1;
        return _book(withChapters: true);
      },
      playChapter: (Book book, Chapter chapter, {required bool restart}) async {
        playCalls += 1;
        playedChapter = chapter;
        playedRestart = restart;
        playback = _playback(
          book: book,
          chapter: chapter,
          hasPlayable: true,
          playing: externalUrl == null,
          external: externalUrl != null,
        );
        return externalUrl;
      },
      pause: () async {
        playback = _playback(
          book: playback.book,
          chapter: playback.chapter,
          hasPlayable: true,
        );
      },
      resume: () async {
        playback = _playback(
          book: playback.book,
          chapter: playback.chapter,
          hasPlayable: true,
          playing: true,
        );
      },
      stop: () async {
        playback = _playback(book: playback.book, chapter: playback.chapter);
      },
      playback: () => playback,
      findBook: (String bookId) async => null,
    );
    service = await AppMcpService.create(
      dependencies: dependencies,
      preferences: prefs,
    );
    config = service.settings;
    await config.save(port: 0, token: 'secret');
  });

  tearDown(() async {
    try {
      await service.dispose();
    } finally {
      HttpOverrides.global = previousHttpOverrides;
    }
  });

  Future<http.Response> post(
    Map<String, dynamic> body, {
    String? token = 'secret',
  }) {
    return http.post(
      Uri.parse(service.endpoint!),
      headers: <String, String>{
        'content-type': 'application/json',
        if (token != null) 'authorization': 'Bearer $token',
      },
      body: jsonEncode(body),
    );
  }

  Future<Map<String, dynamic>> rpc(
    String method, {
    Map<String, dynamic>? params,
  }) async {
    final http.Response response = await post(<String, dynamic>{
      'jsonrpc': '2.0',
      'id': 1,
      'method': method,
      'params': ?params,
    });
    expect(response.statusCode, HttpStatus.ok);
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<Map<String, dynamic>> call(
    String name, [
    Map<String, dynamic> arguments = const <String, dynamic>{},
  ]) async {
    final Map<String, dynamic> response = await rpc(
      'tools/call',
      params: <String, dynamic>{'name': name, 'arguments': arguments},
    );
    return Map<String, dynamic>.from(response['result'] as Map);
  }

  Map<String, dynamic> structured(Map<String, dynamic> result) {
    expect(result['isError'], isFalse);
    return Map<String, dynamic>.from(result['structuredContent'] as Map);
  }

  test('创建不自动启动，初始化、工具列表、实际回环地址和启停状态', () async {
    expect(service.running, isFalse);
    expect(service.address, isNull);
    expect(service.port, 0);

    await service.start();
    expect(service.running, isTrue);
    expect(service.port, greaterThan(0));
    expect(service.address, 'http://127.0.0.1:${service.port}');
    expect(service.endpoint, '${service.address}/mcp');

    final Map<String, dynamic> initialized = await rpc('initialize');
    final Map<String, dynamic> result = Map<String, dynamic>.from(
      initialized['result'] as Map,
    );
    expect(result['protocolVersion'], '2025-03-26');

    final Map<String, dynamic> listed = await rpc('tools/list');
    final List<dynamic> tools =
        Map<String, dynamic>.from(listed['result'] as Map)['tools']
            as List<dynamic>;
    expect(tools, hasLength(10));
    final Set<String> names = tools
        .map((dynamic tool) => (tool as Map)['name'] as String)
        .toSet();
    expect(
      names,
      containsAll(<String>{
        'search_books',
        'list_favorites',
        'list_history',
        'play_chapter',
        'pause_playback',
        'resume_playback',
        'stop_playback',
        'list_sources',
        'source_catalog',
        'test_source_search',
      }),
    );

    await service.stop();
    expect(service.running, isFalse);
    expect(service.address, isNull);
    expect(service.lastError, isNull);
  });

  test('搜索、收藏、历史、书源目录和搜索测试均调用 fake 真实回调', () async {
    await service.start();

    final Map<String, dynamic> searched = structured(
      await call('search_books', <String, dynamic>{
        'keyword': '  三体  ',
        'sourceId': 'fake',
        'limit': 10,
      }),
    );
    expect(searchedKeyword, '三体');
    expect(searchedSourceId, 'fake');
    expect(searchCalls, 1);
    expect(searched['count'], 1);
    expect(searched['failedSources'], <String>['离线坏源']);
    final Map<String, dynamic> searchedBook = Map<String, dynamic>.from(
      (searched['books'] as List<dynamic>).single as Map,
    );
    expect(searchedBook['id'], 'fake:book-1');
    expect(searchedBook['chapterCount'], 2);
    expect(searchedBook.containsKey('extra'), isFalse);
    expect(jsonEncode(searched), isNotEmpty);

    final Map<String, dynamic> favoriteResult = structured(
      await call('list_favorites', <String, dynamic>{'limit': 10}),
    );
    expect(favoriteResult['total'], 1);
    expect(favoriteResult['count'], 1);

    final Map<String, dynamic> historyResult = structured(
      await call('list_history', <String, dynamic>{'limit': 10}),
    );
    final Map<String, dynamic> historyItem = Map<String, dynamic>.from(
      (historyResult['items'] as List<dynamic>).single as Map,
    );
    expect(historyItem['chapterId'], 'c1');
    expect(historyItem['positionMs'], 12000);
    expect(historyItem['updatedAt'], '2026-01-02T03:04:05.000Z');

    final Map<String, dynamic> sources = structured(await call('list_sources'));
    final Map<String, dynamic> sourceInfo = Map<String, dynamic>.from(
      (sources['sources'] as List<dynamic>).single as Map,
    );
    expect(sourceInfo['enabled'], isTrue);
    expect(sourceInfo['categories'], <String>['科幻', '历史']);

    final Map<String, dynamic> catalog = structured(
      await call('source_catalog', <String, dynamic>{
        'sourceId': 'fake',
        'category': '科幻',
      }),
    );
    expect(catalog['count'], 1);
    expect(catalogSourceId, 'fake');
    expect(catalogCategory, '科幻');

    final Map<String, dynamic> tested = structured(
      await call('test_source_search', <String, dynamic>{
        'sourceId': 'fake',
        'keyword': '测试',
        'page': 3,
      }),
    );
    expect(tested['page'], 3);
    expect(source.lastKeyword, '测试');
    expect(source.lastPage, 3);
  });

  test('指定章节播放、暂停、继续和停止返回真实假播放状态', () async {
    await service.start();

    final Map<String, dynamic> played = structured(
      await call('play_chapter', <String, dynamic>{
        'bookId': 'fake:book-1',
        'chapterIndex': 2,
        'restart': true,
      }),
    );
    expect(openCalls, 1);
    expect(playCalls, 1);
    expect(playedChapter?.id, 'c2');
    expect(playedRestart, isTrue);
    expect(played['status'], 'playing');
    expect(played['played'], isTrue);
    expect(played['chapter'], containsPair('id', 'c2'));
    expect(jsonEncode(played), isNotEmpty);

    final Map<String, dynamic> paused = structured(
      await call('pause_playback'),
    );
    expect(paused['changed'], isTrue);
    expect(paused['playback'], containsPair('isPlaying', false));

    final Map<String, dynamic> resumed = structured(
      await call('resume_playback'),
    );
    expect(resumed['changed'], isTrue);
    expect(resumed['playback'], containsPair('isPlaying', true));

    final Map<String, dynamic> stopped = structured(
      await call('stop_playback'),
    );
    expect(stopped['changed'], isTrue);
    expect(stopped['playback'], containsPair('isPlaying', false));
    final Map<String, dynamic> stoppedAgain = structured(
      await call('stop_playback'),
    );
    expect(stoppedAgain['changed'], isFalse);
  });

  test('外部页面播放只返回真实地址，不伪报应用内播放成功', () async {
    externalUrl = 'https://example.invalid/watch';
    await service.start();

    final Map<String, dynamic> played = structured(
      await call('play_chapter', <String, dynamic>{
        'bookId': 'fake:book-1',
        'chapterId': 'c1',
      }),
    );
    expect(played['status'], 'external_required');
    expect(played['played'], isFalse);
    expect(played['externalUrl'], externalUrl);

    final Map<String, dynamic> pause = await call('pause_playback');
    expect(pause['isError'], isTrue);
    expect(pause['content'], isNotEmpty);
  });

  test('Bearer 鉴权、非法参数和回调错误均返回协议错误', () async {
    await service.start();

    final http.Response wrongToken = await post(<String, dynamic>{
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'ping',
    }, token: 'wrong');
    expect(wrongToken.statusCode, HttpStatus.unauthorized);
    expect(
      Map<String, dynamic>.from(jsonDecode(wrongToken.body) as Map)['error'],
      containsPair('code', -32001),
    );
    final http.Response noToken = await post(<String, dynamic>{
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'ping',
    }, token: null);
    expect(noToken.statusCode, HttpStatus.unauthorized);

    final Map<String, dynamic> blank = await call(
      'search_books',
      <String, dynamic>{'keyword': '   '},
    );
    expect(blank['isError'], isTrue);
    expect(searchCalls, 0);
    final Map<String, dynamic> badLimit = await call(
      'search_books',
      <String, dynamic>{'keyword': 'x', 'limit': 0},
    );
    expect(badLimit['isError'], isTrue);
    final Map<String, dynamic> unknownArgument = await call(
      'search_books',
      <String, dynamic>{'keyword': 'x', 'unexpected': true},
    );
    expect(unknownArgument['isError'], isTrue);
    expect(searchCalls, 0);

    final Map<String, dynamic> badChapter = await call(
      'play_chapter',
      <String, dynamic>{'bookId': 'fake:book-1', 'chapterIndex': 99},
    );
    expect(badChapter['isError'], isTrue);
    expect(playCalls, 0);
    final Map<String, dynamic> noPlayback = await call('resume_playback');
    expect(noPlayback['isError'], isTrue);

    source.searchError = StateError('预期的 fake 搜索失败');
    final Map<String, dynamic> failedSource = await call(
      'test_source_search',
      <String, dynamic>{'sourceId': 'fake', 'keyword': 'x'},
    );
    expect(failedSource['isError'], isTrue);
    expect(jsonEncode(failedSource), contains('预期的 fake 搜索失败'));

    final http.Response malformed = await http.post(
      Uri.parse(service.endpoint!),
      headers: const <String, String>{'authorization': 'Bearer secret'},
      body: '{',
    );
    expect(
      Map<String, dynamic>.from(jsonDecode(malformed.body) as Map)['error'],
      containsPair('code', -32700),
    );
  });

  test('配置持久化、端口和 token 边界及端口占用错误状态', () async {
    await expectLater(config.save(port: -1, token: ''), throwsArgumentError);
    await expectLater(config.save(port: 65536, token: ''), throwsArgumentError);
    await expectLater(
      config.save(port: 0, token: 'has space'),
      throwsArgumentError,
    );
    await expectLater(
      config.save(port: 0, token: 'line\nfeed'),
      throwsArgumentError,
    );

    await config.save(port: 12345, token: 'persisted-token');
    final AppMcpConfigStore restored = AppMcpConfigStore(
      await SharedPreferences.getInstance(),
    );
    expect(restored.value.port, 12345);
    expect(restored.value.token, 'persisted-token');

    final HttpServer occupied = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    addTearDown(() => occupied.close(force: true));
    await config.save(port: occupied.port, token: 'secret');
    await expectLater(service.start(), throwsA(isA<SocketException>()));
    expect(service.running, isFalse);
    expect(service.address, isNull);
    expect(service.lastError, isNotEmpty);
    expect(service.value.status, AppMcpServiceStatus.stopped);
  });
}
