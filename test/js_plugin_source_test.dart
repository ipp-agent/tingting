import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/sources/plugins/js_engine_adapter.dart';
import 'package:tingshu_app/sources/plugins/js_plugin_host.dart';
import 'package:tingshu_app/sources/plugins/js_plugin_source.dart';
import 'package:tingshu_app/sources/plugins/plugin_package.dart';

class _Call {
  const _Call(this.sourceId, this.method, this.arguments);

  final String sourceId;
  final String method;
  final Map<String, dynamic> arguments;
}

class _FakeEngine implements JsEngineAdapter {
  List<PluginScript> initializedScripts = <PluginScript>[];
  List<JsSourceMetadata> metadata = <JsSourceMetadata>[];
  final Map<String, dynamic Function(Map<String, dynamic>)> handlers =
      <String, dynamic Function(Map<String, dynamic>)>{};
  final List<_Call> calls = <_Call>[];
  bool disposed = false;

  @override
  Future<void> initialize(
    List<PluginScript> scripts, {
    required JsPluginHost host,
  }) async {
    initializedScripts = scripts;
  }

  @override
  Future<List<JsSourceMetadata>> listSources() async => metadata;

  @override
  Future<dynamic> callSource(
    String sourceId,
    String method,
    Map<String, dynamic> arguments,
  ) async {
    calls.add(_Call(sourceId, method, arguments));
    final dynamic Function(Map<String, dynamic>)? handler = handlers[method];
    if (handler == null) throw StateError('没有假实现：$method');
    return handler(arguments);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

PluginPackage _package({String name = '测试包'}) => PluginPackage(
  manifest: PluginManifest(
    name: name,
    version: '1.0.0',
    scripts: const <String>['main.js'],
  ),
  scripts: const <PluginScript>[
    PluginScript(path: 'main.js', code: '// only declared script'),
  ],
  archiveBytes: Uint8List(0),
  hasManifest: true,
);

JsSourceMetadata get _metadata => const JsSourceMetadata(
  id: 'demo',
  name: '假 JS 源',
  description: 'fake',
  group: '测试',
  methods: <String>{
    'search',
    'categoryMenus',
    'categoryPage',
    'bookDetail',
    'audio',
  },
);

void main() {
  group('JsPluginSource', () {
    test('load 只初始化声明脚本，源 id 带稳定插件前缀', () async {
      final _FakeEngine engine = _FakeEngine()..metadata.add(_metadata);
      final PluginPackage package = _package();
      final List<JsPluginSource> sources = await JsPluginSource.load(
        package,
        engine,
        host: const JsPluginHost(),
      );
      expect(engine.initializedScripts.single.code, '// only declared script');
      expect(sources.single.id, 'js_${package.id}_demo');
      expect(sources.single.rawSourceId, 'demo');
      expect(sources.single.group, '测试');

      final PluginPackage other = _package(name: '另一个包');
      expect(other.id, isNot(package.id));
      expect('js_${other.id}_demo', isNot(sources.single.id));
    });

    test('搜索、分类、详情、章节及直播 audio 完整映射', () async {
      final _FakeEngine engine = _FakeEngine()..metadata.add(_metadata);
      engine.handlers['search'] = (Map<String, dynamic> args) =>
          <String, dynamic>{
            'items': <dynamic>[
              <String, dynamic>{
                'id': 'b1',
                'title': '一本书',
                'author': '作者',
                'cover': 'https://img/cover.jpg',
                'intro': '搜索简介',
                'status': '连载',
                'url': 'https://books/b1',
              },
            ],
          };
      engine.handlers['categoryMenus'] = (Map<String, dynamic> args) =>
          <dynamic>[
            <String, String>{'id': 'news', 'name': '新闻'},
            <String, String>{'id': 'story', 'name': '故事'},
          ];
      engine.handlers['categoryPage'] = (Map<String, dynamic> args) =>
          <dynamic>[
            <String, dynamic>{'id': 'b2', 'name': '分类书'},
          ];
      engine.handlers['bookDetail'] = (Map<String, dynamic> args) =>
          <String, dynamic>{
            'id': 'b1',
            'title': '一本书（详情）',
            'intro': '完整简介',
            'status': '已完结',
            'chapters': <dynamic>[
              <String, dynamic>{
                'id': 'c1',
                'title': '第一集',
                'url': 'https://books/b1/c1',
                'durationSeconds': 61,
              },
            ],
          };
      engine.handlers['audio'] = (Map<String, dynamic> args) =>
          <String, dynamic>{
            'kind': 'dashAudio',
            'url': 'https://media/live.m3u8',
            'headers': <String, dynamic>{
              'Referer': 'https://books',
              'X-Number': 7,
            },
            'mimeType': 'application/vnd.apple.mpegurl',
            'live': true,
          };
      final JsPluginSource source = (await JsPluginSource.load(
        _package(),
        engine,
        host: const JsPluginHost(),
      )).single;

      final List<Book> books = await source.search('关键词', page: 2);
      final Book book = books.single;
      expect(book.rawId, 'b1');
      expect(book.title, '一本书');
      expect(book.description, '搜索简介');
      expect(book.extra['status'], '连载');
      expect(book.sourceId, source.id);
      expect(engine.calls.last.arguments, <String, dynamic>{
        'keyword': '关键词',
        'page': 2,
      });

      final List<JsCategory> menus = await source.categoryMenus();
      expect(menus.map((JsCategory item) => item.name), <String>['新闻', '故事']);
      expect(source.categories, <String>['新闻', '故事']);
      final List<Book> categoryBooks = await source.catalog(
        category: '新闻',
        page: 3,
      );
      expect(categoryBooks.single.title, '分类书');
      expect(categoryBooks.single.category, '新闻');
      expect(engine.calls.last.arguments['category'], 'news');
      expect(engine.calls.last.arguments['categoryName'], '新闻');
      expect(engine.calls.last.arguments['page'], 3);

      final Book detail = await source.detail(book);
      expect(detail.title, '一本书（详情）');
      expect(detail.description, '完整简介');
      expect(detail.extra['intro'], '完整简介');
      expect(detail.extra['status'], '已完结');
      expect(detail.chapters.single.duration, const Duration(seconds: 61));
      final Chapter chapter = detail.chapters.single;

      final Playable playable = await source.resolve(detail, chapter);
      expect(playable.kind, PlayableKind.dashAudio);
      expect(playable.url, 'https://media/live.m3u8');
      expect(playable.live, isTrue);
      expect(playable.mimeType, 'application/vnd.apple.mpegurl');
      expect(playable.headers, <String, String>{
        'Referer': 'https://books',
        'X-Number': '7',
      });
      expect(engine.calls.last.method, 'audio');
      expect(engine.calls.last.arguments['chapterId'], 'c1');
      expect(engine.calls.last.arguments['chapterUrl'], chapter.url);
    });

    test('引擎错误、HTML 列表及空音频地址给出明确错误', () async {
      final _FakeEngine engine = _FakeEngine()..metadata.add(_metadata);
      final JsPluginSource source = (await JsPluginSource.load(
        _package(),
        engine,
        host: const JsPluginHost(),
      )).single;
      engine.handlers['search'] = (Map<String, dynamic> args) =>
          '<html>不是 DOM</html>';
      await expectLater(
        source.search('x'),
        throwsA(
          isA<JsPluginSourceException>().having(
            (JsPluginSourceException error) => error.message,
            'message',
            contains('列表方法'),
          ),
        ),
      );
      engine.handlers['search'] = (Map<String, dynamic> args) =>
          throw StateError('boom');
      await expectLater(
        source.search('x'),
        throwsA(
          isA<JsPluginSourceException>().having(
            (JsPluginSourceException error) => error.message,
            'message',
            contains('search'),
          ),
        ),
      );
      engine.handlers['audio'] = (Map<String, dynamic> args) =>
          <String, dynamic>{};
      final Book book = Book.create(
        sourceId: source.id,
        rawId: 'b',
        title: '书',
        chapters: const <Chapter>[Chapter(id: 'c', title: '集')],
      );
      await expectLater(
        source.resolve(book, book.chapters.single),
        throwsA(
          isA<JsPluginSourceException>().having(
            (JsPluginSourceException error) => error.message,
            'message',
            contains('音频地址'),
          ),
        ),
      );
    });
  });

  group('JsPluginHost', () {
    test('prefs 按源隔离，日志与 base64/md5/sha256 可用', () async {
      final Map<String, String> prefs = <String, String>{};
      final List<String> logs = <String>[];
      final JsPluginHost host = JsPluginHost(
        readPref: (String sourceId, String key) async =>
            prefs['$sourceId:$key'],
        writePref: (String sourceId, String key, String? value) async {
          if (value == null) {
            prefs.remove('$sourceId:$key');
          } else {
            prefs['$sourceId:$key'] = value;
          }
        },
        writeLog: (String sourceId, String level, String message) async {
          logs.add('$sourceId/$level/$message');
        },
      );
      await host.dispatch(
        'setPref',
        sourceId: 'a',
        arguments: <String, String>{'key': 'token', 'value': 'A'},
      );
      await host.dispatch(
        'setPref',
        sourceId: 'b',
        arguments: <String, String>{'key': 'token', 'value': 'B'},
      );
      expect(
        await host.dispatch(
          'getPref',
          sourceId: 'a',
          arguments: <String, String>{'key': 'token'},
        ),
        'A',
      );
      await host.dispatch(
        'log',
        sourceId: 'a',
        arguments: <String, String>{'level': 'debug', 'message': '测试'},
      );
      expect(logs.single, 'a/debug/测试');
      expect(
        await host.dispatch('base64Encode', arguments: '你好'),
        base64Encode(utf8.encode('你好')),
      );
      expect(
        await host.dispatch(
          'base64Decode',
          arguments: base64Encode(utf8.encode('你好')),
        ),
        '你好',
      );
      expect(
        await host.dispatch('md5', arguments: 'abc'),
        '900150983cd24fb0d6963f7d28e17f72',
      );
      expect(
        await host.dispatch('sha256', arguments: 'abc'),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      await expectLater(
        host.dispatch('readFile', arguments: '/etc/passwd'),
        throwsA(isA<UnsupportedError>()),
      );
    });
  });
}
