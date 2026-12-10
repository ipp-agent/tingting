import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/app_controller.dart';
import 'package:tingshu_app/services/audio_cache.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/services/library_store.dart';
import 'package:tingshu_app/services/player_service.dart';
import 'package:tingshu_app/services/settings_store.dart';
import 'package:tingshu_app/sources/registry.dart';
import 'package:tingshu_app/sources/source.dart';

/// 一个可配置延迟 / 返回值的假数据源，用来复现切集竞态与并发导入。
class _FakeSource extends ContentSource {
  _FakeSource({
    required this.id,
    this.delay = Duration.zero,
    this.url = 'https://example.com/a.mp3',
    this.book,
    this.supportsImport = false,
    this.importDelay = Duration.zero,
  });

  @override
  final String id;

  final Duration delay;
  final String url;
  final Book? book;
  final Duration importDelay;

  @override
  final bool supportsImport;

  @override
  String get name => '假源 $id';

  @override
  String get description => '测试用';

  @override
  bool get supportsSearch => false;

  @override
  bool get supportsCatalog => false;

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    await Future<void>.delayed(delay);
    return Playable(kind: PlayableKind.external, url: url);
  }

  @override
  Future<Book?> importLink(String input) async {
    await Future<void>.delayed(importDelay);
    return book;
  }
}

Future<AppController> _controller(List<ContentSource> sources) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  final SettingsStore settings = SettingsStore(prefs);
  final AppController app = AppController.preview(
    settings: settings,
    library: LibraryStore(prefs),
    player: PlayerService(),
    registry: SourceRegistry(sources: sources),
  );
  // 添加制：测试里的源要先「添加」才会参与搜索与导入。
  for (final ContentSource source in sources) {
    await settings.setSourceEnabled(source.id, true);
  }
  addTearDown(app.dispose);
  return app;
}

Book _book(String sourceId, String rawId) => Book.create(
  sourceId: sourceId,
  rawId: rawId,
  title: '书 $rawId',
  chapters: const <Chapter>[Chapter(id: 'c1', title: '第 1 集')],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppController 播放竞态', () {
    test('先发起但后返回的解析不会覆盖后一次选择', () async {
      final _FakeSource slow = _FakeSource(
        id: 'slow',
        url: 'https://slow',
        delay: const Duration(milliseconds: 300),
      );
      final _FakeSource fast = _FakeSource(id: 'fast', url: 'https://fast');
      final AppController app = await _controller(<ContentSource>[slow, fast]);

      final Book bookA = _book('slow', 'a');
      final Book bookB = _book('fast', 'b');
      final Future<String?> first = app.play(bookA, bookA.chapters.first);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final String? second = await app.play(bookB, bookB.chapters.first);

      expect(second, 'https://fast');
      // 慢的那次已经过期，不应再触发播放。
      expect(await first, isNull);
      expect(app.player.book?.id, bookB.id);
    });
  });

  group('AppController 链接导入', () {
    test('并发探测，慢源不拖住整体', () async {
      final Book found = _book('fast', 'x');
      final _FakeSource slow = _FakeSource(
        id: 'slow',
        url: '',
        supportsImport: true,
        importDelay: const Duration(milliseconds: 400),
      );
      final _FakeSource fast = _FakeSource(
        id: 'fast',
        url: '',
        supportsImport: true,
        importDelay: const Duration(milliseconds: 10),
        book: found,
      );
      final AppController app = await _controller(<ContentSource>[slow, fast]);

      final Stopwatch watch = Stopwatch()..start();
      final Book? result = await app.importLink('https://example.com/x');
      watch.stop();

      expect(result?.id, found.id);
      expect(watch.elapsedMilliseconds, lessThan(300));
    });

    test('所有源都认不出时返回 null', () async {
      final _FakeSource a = _FakeSource(id: 'a', url: '', supportsImport: true);
      final AppController app = await _controller(<ContentSource>[a]);
      expect(await app.importLink('https://example.com/none'), isNull);
    });
  });

  group('SettingsStore', () {
    test('倍速被限制在 0.5–3.0', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SettingsStore store = SettingsStore(
        await SharedPreferences.getInstance(),
      );
      await store.setSpeed(5);
      expect(store.speed, 3.0);
      await store.setSpeed(0.1);
      expect(store.speed, 0.5);
    });
  });

  group('AppHttpClient', () {
    test('5xx 会重试并最终成功', () async {
      int calls = 0;
      final MockClient client = MockClient((http.Request request) async {
        calls++;
        if (calls < 3) return http.Response('busy', 503);
        return http.Response('ok', 200);
      });
      final AppHttpClient api = AppHttpClient(client: client);
      final String body = await api.getText(Uri.parse('https://example.com'));
      expect(body, 'ok');
      expect(calls, 3);
    });

    test('GET 不携带空 body', () async {
      String? seenBody;
      final MockClient client = MockClient((http.Request request) async {
        seenBody = request.body;
        return http.Response('ok', 200);
      });
      final AppHttpClient api = AppHttpClient(client: client);
      await api.request('GET', Uri.parse('https://example.com'));
      expect(seenBody, isEmpty);
    });
  });

  group('LibraryStore', () {
    test('收藏会剥离章节，避免整本目录落盘', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final LibraryStore store = LibraryStore(
        await SharedPreferences.getInstance(),
      );
      final Book book = Book.create(
        sourceId: 'demo',
        rawId: 'b',
        title: '长书',
        chapters: List<Chapter>.generate(
          500,
          (int i) => Chapter(id: '$i', title: '第 $i 集'),
        ),
      );
      store.toggleFavorite(book);
      expect(store.favorites.single.chapters, isEmpty);
      expect(store.favorites.single.title, '长书');
    });

    test('单条历史损坏不会清空全部记录', () async {
      final Book good = Book.create(
        sourceId: 'demo',
        rawId: 'g',
        title: '好记录',
        chapters: const <Chapter>[Chapter(id: 'c1', title: '第 1 集')],
      );
      final Map<String, dynamic> entry = <String, dynamic>{
        'book': good.toJson(),
        'chapterId': 'c1',
        'chapterTitle': '第 1 集',
        'chapterDurationMs': 1000,
        'positionMs': 500,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      };
      SharedPreferences.setMockInitialValues(<String, Object>{
        'history_v1': jsonEncode(<String, dynamic>{
          'demo:g': entry,
          'broken': <String, dynamic>{'chapterId': 1},
        }),
      });
      final LibraryStore store = LibraryStore(
        await SharedPreferences.getInstance(),
      );
      expect(store.history, hasLength(1));
      expect(store.history.single.book.title, '好记录');
    });
  });

  group('自动缓存窗口', () {
    test('窗口是当前集加上后续 N-1 集', () async {
      final AppController app = await _controller(<ContentSource>[]);
      await app.settings.setAutoCacheCount(5);
      final Book book = Book.create(
        sourceId: 'demo',
        rawId: 'b',
        title: '书',
        chapters: List<Chapter>.generate(
          10,
          (int i) => Chapter(id: 'c$i', title: '第 $i 集'),
        ),
      );
      final List<Chapter> window = app.autoCacheWindow(book, book.chapters[2]);
      expect(window.map((Chapter c) => c.id).toList(), <String>[
        'c2',
        'c3',
        'c4',
        'c5',
        'c6',
      ]);
      // 接近结尾时自动收缩
      expect(app.autoCacheWindow(book, book.chapters[9]), hasLength(1));
    });

    test('设置上限后按最久远逐条清理', () async {
      final Directory dir = await Directory.systemTemp.createTemp(
        'cache_limit_',
      );
      addTearDown(() async {
        if (dir.existsSync()) await dir.delete(recursive: true);
      });
      final MockClient client = MockClient((http.Request request) async {
        return http.Response.bytes(List<int>.filled(64 * 1024, 2), 200);
      });
      final AudioCache cache = await AudioCache.create(
        root: dir,
        httpClient: AppHttpClient(client: client),
        maxBytes: 1024 * 1024 * 1024,
      );
      const Playable playable = Playable(
        kind: PlayableKind.audio,
        url: 'https://example.com/a.mp3',
      );
      final Book book = Book.create(sourceId: 's', rawId: 'b', title: '书');
      await cache.save(book, const Chapter(id: 'c1', title: '1'), playable);
      await cache.save(book, const Chapter(id: 'c2', title: '2'), playable);
      expect(cache.totalBytes, 128 * 1024);

      // 把上限压到 100KB：应删掉最旧的一集，留下新的那集。
      await cache.setLimit(100 * 1024);
      expect(cache.has(book.id, 'c1'), isFalse);
      expect(cache.has(book.id, 'c2'), isTrue);
      expect(cache.totalBytes, 64 * 1024);
    });
  });

  group('AudioCache 并发与配额', () {
    test('同一集并发保存只下载一次', () async {
      int requests = 0;
      final MockClient client = MockClient((http.Request request) async {
        requests++;
        await Future<void>.delayed(const Duration(milliseconds: 50));
        return http.Response.bytes(List<int>.filled(32 * 1024, 7), 200);
      });
      final Directory dir = await Directory.systemTemp.createTemp(
        'cache_race_',
      );
      addTearDown(() async {
        if (dir.existsSync()) await dir.delete(recursive: true);
      });
      final AudioCache cache = await AudioCache.create(
        root: dir,
        httpClient: AppHttpClient(client: client),
      );
      final Book book = Book.create(sourceId: 's', rawId: 'b', title: '书');
      const Chapter chapter = Chapter(id: 'c1', title: '第 1 集');
      final Playable playable = const Playable(
        kind: PlayableKind.audio,
        url: 'https://example.com/a.mp3',
      );

      final List<bool> results = await Future.wait<bool>(<Future<bool>>[
        cache.save(book, chapter, playable),
        cache.save(book, chapter, playable),
      ]);

      expect(results, <bool>[true, true]);
      expect(requests, 1);
      expect(cache.books.single.chapters, hasLength(1));
    });

    test('超过配额时按最旧的书回收', () async {
      final Directory dir = await Directory.systemTemp.createTemp(
        'cache_quota_',
      );
      addTearDown(() async {
        if (dir.existsSync()) await dir.delete(recursive: true);
      });
      final MockClient client = MockClient((http.Request request) async {
        return http.Response.bytes(List<int>.filled(64 * 1024, 1), 200);
      });
      final AudioCache cache = await AudioCache.create(
        root: dir,
        httpClient: AppHttpClient(client: client),
        maxBytes: 100 * 1024,
      );
      const Playable playable = Playable(
        kind: PlayableKind.audio,
        url: 'https://example.com/a.mp3',
      );
      final Book first = Book.create(sourceId: 's', rawId: 'one', title: '旧书');
      final Book second = Book.create(sourceId: 's', rawId: 'two', title: '新书');
      await cache.save(first, const Chapter(id: 'c1', title: '1'), playable);
      await cache.save(second, const Chapter(id: 'c2', title: '2'), playable);

      expect(cache.totalBytes, lessThanOrEqualTo(100 * 1024));
      expect(cache.has(second.id, 'c2'), isTrue);
      expect(cache.has(first.id, 'c1'), isFalse);
    });
  });
}
