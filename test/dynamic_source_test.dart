import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/custom_source_store.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/dynamic/dynamic_source.dart';
import 'package:tingshu_app/sources/dynamic/rule_engine.dart';
import 'package:tingshu_app/sources/dynamic/source_rule.dart';

const Map<String, dynamic> _ruleJson = <String, dynamic>{
  'id': 'demo_api',
  'name': '示例 API',
  'home': 'https://example.com',
  'categories': <String, String>{'新闻': '/api/list?cat=news'},
  'search': <String, dynamic>{
    'url': '/api/search?name={keyword}',
    'items': r'$.data[*]',
    'id': r'$.id',
    'title': r'$.name',
    'cover': r'$.cover',
    'author': r'$.author',
    'description': r'$.tags',
  },
  'catalog': <String, dynamic>{
    'url': '{category}',
    'items': r'$.data[*]',
    'id': r'$.id',
    'title': r'$.name',
  },
  'detail': <String, dynamic>{
    'url': '/api/item/{id}',
    'title': r'$[0].name',
    'cover': r'$[0].cover',
    'description': r'$[0].tags',
    'chapters': r'$[0]',
    'chapterId': r'$.id',
    'chapterTitle': r'$.name',
  },
  'play': <String, dynamic>{'audio': r'$.stream'},
};

http.Response _json(Object body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  200,
  headers: <String, String>{'content-type': 'application/json; charset=utf-8'},
);

AppHttpClient _client() {
  final MockClient client = MockClient((http.Request request) async {
    final String path = request.url.path;
    if (path == '/api/search') {
      return _json(<String, dynamic>{
        'data': <dynamic>[
          <String, dynamic>{
            'id': 's1',
            'name': '搜索台',
            'cover': '/cover/s1.jpg',
            'author': '主播',
            'tags': 'news',
          },
        ],
      });
    }
    if (path == '/api/list') {
      return _json(<String, dynamic>{
        'data': <dynamic>[
          <String, dynamic>{'id': 'l1', 'name': '分类台'},
        ],
      });
    }
    if (path.startsWith('/api/item/')) {
      return _json(<dynamic>[
        <String, dynamic>{
          'id': 's1',
          'name': '搜索台',
          'cover': '/cover/s1.jpg',
          'tags': 'news',
          'stream': '/media/s1.mp3',
        },
      ]);
    }
    return http.Response('not found', 404);
  });
  return AppHttpClient(client: client);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RuleEngine', () {
    test('模板替换会做 URL 编码', () {
      expect(
        RuleEngine.fill('/s?kw={keyword}&raw={keywordRaw}', <String, String>{
          'keyword': '%E4%B8%89%E4%BD%93',
          'keyword|raw': '三体',
        }),
        '/s?kw=%E4%B8%89%E4%BD%93&raw=三体',
      );
    });

    test('JSON 路径支持数组展开与下标', () {
      const Map<String, dynamic> data = <String, dynamic>{
        'data': <dynamic>[
          <String, dynamic>{'name': 'A'},
          <String, dynamic>{'name': 'B'},
        ],
      };
      expect(RuleEngine.path(data, r'$.data[*].name'), <dynamic>['A', 'B']);
      expect(RuleEngine.path(data, r'$.data[1].name'), 'B');
      expect(RuleEngine.path(data, r'$.nope'), isNull);
    });

    test('正则取第一个分组', () {
      expect(
        RuleEngine.regex(
          '<audio src="https://a/b.mp3">',
          r'regex:src="([^"]+)"',
        ),
        'https://a/b.mp3',
      );
    });

    test('列表可以是正则切出的片段', () {
      const String html = '<li>一</li><li>二</li>';
      final List<dynamic> items = RuleEngine.items(
        html,
        r'regex:<li>([^<]+)</li>',
      );
      expect(items, <dynamic>['一', '二']);
    });

    test('相对地址补全', () {
      expect(
        RuleEngine.absolute('https://example.com', '/a/b.jpg'),
        'https://example.com/a/b.jpg',
      );
      expect(
        RuleEngine.absolute('https://example.com/x/y', 'z.jpg'),
        'https://example.com/x/z.jpg',
      );
    });
  });

  group('SourceRule', () {
    test('缺字段时给出可读的错误', () {
      final SourceRule rule = SourceRule.fromJson(<String, dynamic>{
        'id': 'x',
        'name': 'x',
        'home': 'https://example.com',
      });
      expect(rule.validate(), contains('search 或 catalog'));
    });

    test('JSON 往返不丢字段', () {
      final SourceRule rule = SourceRule.fromJson(_ruleJson);
      expect(rule.validate(), isNull);
      final SourceRule again = SourceRule.fromJson(rule.toJson());
      expect(again.name, rule.name);
      expect(again.search!.items, rule.search!.items);
      expect(again.play!.audio, rule.play!.audio);
    });
  });

  group('DynamicSource', () {
    test('搜索解析书名、封面与原始 id', () async {
      final DynamicSource source = DynamicSource(
        SourceRule.fromJson(_ruleJson),
        httpClient: _client(),
      );
      final List<Book> books = await source.search('电台');
      expect(books, hasLength(1));
      final Book book = books.single;
      expect(book.sourceId, 'custom_demo_api');
      expect(book.rawId, 's1');
      expect(book.title, '搜索台');
      expect(book.author, '主播');
      expect(book.coverUrl, 'https://example.com/cover/s1.jpg');
    });

    test('分类模块来自规则里的 categories', () async {
      final DynamicSource source = DynamicSource(
        SourceRule.fromJson(_ruleJson),
        httpClient: _client(),
      );
      expect(source.categories, <String>['新闻']);
      final List<Book> books = await source.catalog(category: '新闻');
      expect(books.single.title, '分类台');
    });

    test('详情给出章节，播放按规则取直链', () async {
      final DynamicSource source = DynamicSource(
        SourceRule.fromJson(_ruleJson),
        httpClient: _client(),
      );
      final Book book = await source.detail(
        Book.create(sourceId: 'custom_demo_api', rawId: 's1', title: '搜索台'),
      );
      expect(book.chapters, hasLength(1));
      final Chapter chapter = book.chapters.single;
      expect(chapter.title, '搜索台');
      expect(chapter.url, 'https://example.com/api/item/s1');

      final Playable playable = await source.resolve(book, chapter);
      expect(playable.url, 'https://example.com/media/s1.mp3');
      expect(playable.kind, PlayableKind.audio);
    });
  });

  group('CustomSourceStore', () {
    test('保存、覆盖与删除', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final CustomSourceStore store = CustomSourceStore(
        await SharedPreferences.getInstance(),
      );
      final SourceRule rule = SourceRule.fromJson(_ruleJson);
      expect(await store.save(rule), isNull);
      expect(store.rules, hasLength(1));

      expect(
        await store.save(
          SourceRule.fromJson(<String, dynamic>{..._ruleJson, 'name': '改名了'}),
        ),
        isNull,
      );
      expect(store.rules.single.name, '改名了');

      await store.delete('demo_api');
      expect(store.isEmpty, isTrue);
    });

    test('非法规则不会入库', () async {
      final CustomSourceStore store = CustomSourceStore();
      final String? error = await store.save(
        SourceRule.fromJson(<String, dynamic>{'id': 'x', 'name': 'x'}),
      );
      expect(error, isNotNull);
      expect(store.isEmpty, isTrue);
    });
  });
  test('where 过滤、章节前缀与直通音频（Internet Archive 场景）', () async {
    final SourceRule? rule = SourceRule.tryParse('''
{
  "id": "ia_test",
  "name": "IA 测试",
  "home": "https://archive.org",
  "categories": {"有声书": "/advancedsearch.php?q=librivox"},
  "catalog": {
    "url": "/advancedsearch.php?q=librivox",
    "items": "\$.response.docs",
    "id": "\$.identifier",
    "title": "\$.title"
  },
  "detail": {
    "url": "/metadata/{id}",
    "chapters": "\$.files[*]",
    "where": {"path": "\$.format", "contains": "MP3"},
    "chapterId": "\$.name",
    "chapterTitle": "\$.name",
    "chapterUrl": "\$.name",
    "chapterTitleStrip": "\\\\.mp3\$",
    "chapterUrlPrefix": "https://archive.org/download/{id}/"
  },
  "play": {"audio": "{chapterUrl}"}
}
''');
    expect(rule!.validate(), isNull);
    final AppHttpClient client = AppHttpClient(
      client: MockClient((http.Request request) async {
        expect(request.url.path, '/metadata/book1');
        return _json(<String, dynamic>{
          'metadata': <String, dynamic>{'title': '测试书'},
          'files': <dynamic>[
            <String, String>{'name': '01.mp3', 'format': 'VBR MP3'},
            <String, String>{'name': '01.ogg', 'format': 'Ogg Vorbis'},
            <String, String>{'name': '02.mp3', 'format': '64Kbps MP3'},
            <String, String>{'name': 'cover.jpg', 'format': 'JPEG'},
          ],
        });
      }),
    );
    final DynamicSource detailSource = DynamicSource(rule, httpClient: client);
    final Book book = Book.create(
      sourceId: 'custom_ia_test',
      rawId: 'book1',
      title: '测试书',
    );
    final Book detail = await detailSource.detail(book);
    // where 过滤后只剩 VBR MP3（64Kbps 也是 MP3 字样会被保留：contains 匹配）。
    expect(detail.chapters.length, 2);
    expect(detail.chapters.first.title, '01');
    expect(
      detail.chapters.first.url,
      'https://archive.org/download/book1/01.mp3',
    );
    final Playable playable = await detailSource.resolve(
      detail,
      detail.chapters.first,
    );
    // 直通模板：章节地址即音频地址，不再发请求。
    expect(playable.url, 'https://archive.org/download/book1/01.mp3');
  });
}
