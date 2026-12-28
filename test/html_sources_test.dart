import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/psmp3_source.dart';
import 'package:tingshu_app/sources/ytysxs_source.dart';

http.Response htmlResponse(String body, {int status = 200}) {
  return http.Response.bytes(
    utf8.encode(body),
    status,
    headers: <String, String>{'content-type': 'text/html; charset=utf-8'},
  );
}

http.Response jsonBody(Object body, {int status = 200}) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: <String, String>{
      'content-type': 'application/json; charset=utf-8',
    },
  );
}

const String ytysxsListHtml = '''
<html><body>
<main id="main">
  <article id="post-50" class="post-item-list post">
    <figure><a class="thumbs-back sc" href="https://www.ytysxs.com/50.html"
      data-src="https://mp3.ytysxs.top/img/50.jpg"></a></figure>
    <h2 class="grid-title"><a href="https://www.ytysxs.com/50.html">《凡人修仙傳》有聲書</a></h2>
    <span class="grid-inf"><time datetime="2024-06-09 10:50:03">06/09</time></span>
  </article>
  <article id="post-16984" class="post-item-list post">
    <figure><a class="thumbs-back sc" href="https://www.ytysxs.com/16984.html"
      data-src="https://mp3.ytysxs.top/img/16984.webp"></a></figure>
    <h2 class="grid-title"><a href="https://www.ytysxs.com/16984.html">《權臣閒妻》有聲書</a></h2>
    <span class="grid-inf"><time datetime="2026-06-21 15:40:23">06/21</time></span>
  </article>
</main>
</body></html>
''';

const String ytysxsDetailHtml = '''
<html><head>
  <meta property="og:image" content="https://mp3.ytysxs.top/img/50.jpg">
  <meta name="description" content="凡人修仙傳有聲書小說簡介">
</head><body>
  <h1 class="entry-title">《凡人修仙傳》有聲書小說</h1>
  <a href="https://www.ytysxs.com/xianxia/" rel="category tag">仙俠有聲書小說</a>
  <h6>凡人修仙傳001-500集</h6>
  <div id="audioigniter-10932" class="audioigniter-root"
    data-tracks-url="https://www.ytysxs.com/?audioigniter_playlist_id=10932"></div>
  <h6>凡人修仙傳501-1000集</h6>
  <div id="audioigniter-10943" class="audioigniter-root"
    data-tracks-url="https://www.ytysxs.com/?audioigniter_playlist_id=10943"></div>
</body></html>
''';

const String psmp3ArtistHtml = '''
<html><body>
<div class="list-nav"><ul>
  <li><a href="https://www.psmp3.com/stf.html" title="单田芳">全部</a></li>
  <li><a href="https://www.psmp3.com/stf-styy.html" title="单田芳隋唐演义">单田芳隋唐演义</a></li>
  <li><a href="https://www.psmp3.com/stf-lsxx.html" title="单田芳乱世枭雄">单田芳乱世枭雄</a></li>
</ul></div>
<ul id="post_list_box"><li><h2><a href="https://www.psmp3.com/stf-styy/styy-1.html">单田芳评书(一)</a></h2></li></ul>
</body></html>
''';

const String psmp3HomeHtml = '''
<html><body>
<ul id="post_list_box">
  <li class="post_list_li">
    <div class="fenli"><a href="https://www.psmp3.com/ykc-sgyy.html">袁阔成三国演义</a></div>
    <h2><a href="https://www.psmp3.com/ykc-sgyy/sgyy-1.html">袁阔成评书(一)</a></h2>
  </li>
  <li class="post_list_li">
    <div class="fenli"><a href="https://www.psmp3.com/ykc-sgyy.html">袁阔成三国演义</a></div>
    <h2><a href="https://www.psmp3.com/ykc-sgyy/sgyy-2.html">袁阔成评书(二)</a></h2>
  </li>
</ul>
</body></html>
''';

const String psmp3BookHtml = '''
<html><head>
  <meta name="description" content="单田芳隋唐演义216回评书在线收听">
</head><body>
<div class="sitemap">当前位置：<a href="https://www.psmp3.com/">首页</a> &gt;
  <a href="https://www.psmp3.com/stf-styy.html">单田芳隋唐演义</a></div>
<ul id="post_list_box">
  <li class="post_list_li">
    <h2><a href="https://www.psmp3.com/stf-styy/styy-1.html">单田芳评书全216回(一)</a></h2>
  </li>
  <li class="post_list_li">
    <h2><a href="https://www.psmp3.com/stf-styy/styy-2.html">单田芳评书全216回(二)</a></h2>
  </li>
</ul>
</body></html>
''';

const String psmp3Part1Html = '''
<html><body>
<div class="news_con">
  <div id="aplayer"></div>
  <script>const ap = new APlayer({container: document.getElementById("aplayer"),audio: [
    {name: "隋唐演义010回",artist: "单田芳",url: "//audio.psmp3.com/55/2/b",cover: "https://www.psmp3.com/cover.jpg"},
    {name: "隋唐演义002回",artist: "单田芳",url: "//audio.psmp3.com/55/2/a",cover: "https://www.psmp3.com/cover.jpg"}
  ]});</script>
</div>
</body></html>
''';

const String psmp3Part2Html = '''
<html><body>
<script>const ap = new APlayer({container: document.getElementById("aplayer"),audio: [
  {name: "隋唐演义020回",artist: "单田芳",url: "//audio.psmp3.com/55/2/c"}
]});</script>
</body></html>
''';

void main() {
  group('悦听有声书', () {
    test('分类页解析书目并拼出分页地址', () async {
      final List<Uri> calls = <Uri>[];
      final MockClient client = MockClient((http.Request request) async {
        calls.add(request.url);
        return htmlResponse(ytysxsListHtml);
      });
      final YtysxsSource source = YtysxsSource(
        httpClient: AppHttpClient(client: client),
      );

      final List<Book> books = await source.catalog(category: '仙俠', page: 2);

      expect(calls.single.toString(), 'https://www.ytysxs.com/xianxia/page/2/');
      expect(books.length, 2);
      expect(books.first.rawId, '50');
      expect(books.first.title, '《凡人修仙傳》有聲書');
      expect(books.first.coverUrl, 'https://mp3.ytysxs.top/img/50.jpg');
      expect(books.first.sourceUrl, 'https://www.ytysxs.com/50.html');
      expect(books.first.category, '仙俠');
      expect(books.first.extra['updated'], '2024-06-09 10:50:03');
    });

    test('没有分类时走首页', () async {
      final List<Uri> calls = <Uri>[];
      final MockClient client = MockClient((http.Request request) async {
        calls.add(request.url);
        return htmlResponse(ytysxsListHtml);
      });
      final YtysxsSource source = YtysxsSource(
        httpClient: AppHttpClient(client: client),
      );
      expect((await source.catalog()).length, 2);
      expect(calls.single.toString(), 'https://www.ytysxs.com/');
    });

    test('未知分类直接报错', () async {
      final YtysxsSource source = YtysxsSource(
        httpClient: AppHttpClient(
          client: MockClient((http.Request request) async {
            fail('未知分类不应该请求网络');
          }),
        ),
      );
      await expectLater(
        source.catalog(category: '不存在的分类'),
        throwsA(predicate<Object>((Object e) => '$e'.contains('没有这个分类'))),
      );
    });

    test('详情汇总多个播放器并按自然序排章节', () async {
      final MockClient client = MockClient((http.Request request) async {
        final String url = request.url.toString();
        if (url == 'https://www.ytysxs.com/50.html') {
          return htmlResponse(ytysxsDetailHtml);
        }
        if (request.url.queryParameters['audioigniter_playlist_id'] ==
            '10932') {
          return jsonBody(<dynamic>[
            <String, dynamic>{
              'title': '第10集 收尾',
              'subtitle': '光合積木',
              'audio': 'https://mp3.ytysxs.top/2024/50/010.mp3',
              'cover': 'https://mp3.ytysxs.top/img/50.jpg',
            },
            <String, dynamic>{
              'title': '第2集 继续',
              'subtitle': '光合積木',
              'audio': 'https://mp3.ytysxs.top/2024/50/002.mp3',
            },
          ]);
        }
        if (request.url.queryParameters['audioigniter_playlist_id'] ==
            '10943') {
          return jsonBody(<dynamic>[
            <String, dynamic>{
              'title': '第1集 开篇',
              'subtitle': '光合積木',
              'audio': 'https://mp3.ytysxs.top/2024/50/001.mp3',
            },
          ]);
        }
        fail('未预期的请求：$url');
      });
      final YtysxsSource source = YtysxsSource(
        httpClient: AppHttpClient(client: client),
      );

      final Book detail = await source.detail(
        Book.create(
          sourceId: 'ytysxs',
          rawId: '50',
          title: '《凡人修仙傳》有聲書',
          sourceUrl: 'https://www.ytysxs.com/50.html',
        ),
      );

      expect(detail.title, '《凡人修仙傳》有聲書小說');
      expect(detail.coverUrl, 'https://mp3.ytysxs.top/img/50.jpg');
      expect(detail.description, '凡人修仙傳有聲書小說簡介');
      expect(detail.category, '仙俠有聲書小說');
      expect(detail.chapters.map((Chapter c) => c.title).toList(), <String>[
        '第1集 开篇',
        '第2集 继续',
        '第10集 收尾',
      ]);
      expect(
        detail.chapters.first.url,
        'https://mp3.ytysxs.top/2024/50/001.mp3',
      );
      expect(detail.chapters.first.extra['artist'], '光合積木');
    });

    test('resolve 带上 Referer 与 UA', () async {
      final YtysxsSource source = YtysxsSource(
        httpClient: AppHttpClient(
          client: MockClient((http.Request request) async => htmlResponse('')),
        ),
      );
      final Playable playable = await source.resolve(
        Book.create(sourceId: 'ytysxs', rawId: '50', title: 'x'),
        const Chapter(
          id: 'a',
          title: '第1集',
          url: 'https://mp3.ytysxs.top/2024/50/001.mp3',
        ),
      );
      expect(playable.kind, PlayableKind.audio);
      expect(playable.url, 'https://mp3.ytysxs.top/2024/50/001.mp3');
      expect(playable.headers['Referer'], 'https://www.ytysxs.com/');
      expect(playable.headers['User-Agent'], AppHttpClient.userAgent);
    });

    test('空页面与非 2xx 都抛可读错误', () async {
      final YtysxsSource empty = YtysxsSource(
        httpClient: AppHttpClient(
          client: MockClient((http.Request request) async => htmlResponse(' ')),
        ),
      );
      await expectLater(
        empty.catalog(),
        throwsA(predicate<Object>((Object e) => '$e'.contains('空页面'))),
      );

      final YtysxsSource broken = YtysxsSource(
        httpClient: AppHttpClient(
          client: MockClient(
            (http.Request request) async => htmlResponse('<html></html>'),
          ),
        ),
      );
      await expectLater(
        broken.catalog(),
        throwsA(predicate<Object>((Object e) => '$e'.contains('结构已变化'))),
      );

      final YtysxsSource gone = YtysxsSource(
        httpClient: AppHttpClient(
          client: MockClient(
            (http.Request request) async => htmlResponse('gone', status: 404),
          ),
        ),
      );
      await expectLater(
        gone.catalog(),
        throwsA(predicate<Object>((Object e) => '$e'.contains('HTTP 404'))),
      );
    });

    test('链接导入取 URL 里的书目 id', () async {
      final MockClient client = MockClient((http.Request request) async {
        if (request.url.path == '/50.html') {
          return htmlResponse(ytysxsDetailHtml);
        }
        return jsonBody(<dynamic>[
          <String, dynamic>{
            'title': '第1集 开篇',
            'audio': 'https://mp3.ytysxs.top/2024/50/001.mp3',
          },
        ]);
      });
      final YtysxsSource source = YtysxsSource(
        httpClient: AppHttpClient(client: client),
      );
      final Book? book = await source.importLink(
        '【凡人修仙傳】 https://www.ytysxs.com/50.html 好听',
      );
      expect(book, isNotNull);
      expect(book!.rawId, '50');
      expect(book.chapters.length, 1);
    });
  });

  group('评书随身听', () {
    test('分类页从导航里取书目，并支持分页', () async {
      final List<Uri> calls = <Uri>[];
      final MockClient client = MockClient((http.Request request) async {
        calls.add(request.url);
        return htmlResponse(psmp3ArtistHtml);
      });
      final Psmp3Source source = Psmp3Source(
        httpClient: AppHttpClient(client: client),
      );

      final List<Book> books = await source.catalog(category: '单田芳', page: 2);

      expect(calls.single.toString(), 'https://www.psmp3.com/stf/2.html');
      expect(books.length, 2);
      expect(books.first.rawId, 'stf-styy');
      expect(books.first.title, '单田芳隋唐演义');
      expect(books.first.author, '单田芳');
      expect(books.first.sourceUrl, 'https://www.psmp3.com/stf-styy.html');
    });

    test('首页按书目去重', () async {
      final Psmp3Source source = Psmp3Source(
        httpClient: AppHttpClient(
          client: MockClient(
            (http.Request request) async => htmlResponse(psmp3HomeHtml),
          ),
        ),
      );
      final List<Book> books = await source.catalog();
      expect(books.length, 1);
      expect(books.single.rawId, 'ykc-sgyy');
      expect(books.single.title, '袁阔成三国演义');
      expect(books.single.author, '袁阔成');
    });

    test('详情合并多个分卷的 APlayer 列表', () async {
      final List<Uri> calls = <Uri>[];
      final MockClient client = MockClient((http.Request request) async {
        calls.add(request.url);
        final String url = request.url.toString();
        if (url == 'https://www.psmp3.com/stf-styy.html') {
          return htmlResponse(psmp3BookHtml);
        }
        if (url.endsWith('/styy-1.html')) return htmlResponse(psmp3Part1Html);
        if (url.endsWith('/styy-2.html')) return htmlResponse(psmp3Part2Html);
        fail('未预期的请求：$url');
      });
      final Psmp3Source source = Psmp3Source(
        httpClient: AppHttpClient(client: client),
      );

      final Book detail = await source.detail(
        Book.create(
          sourceId: 'psmp3',
          rawId: 'stf-styy',
          title: '单田芳隋唐演义',
          sourceUrl: 'https://www.psmp3.com/stf-styy.html',
        ),
      );

      expect(calls.length, 3);
      expect(detail.title, '单田芳隋唐演义');
      expect(detail.description, '单田芳隋唐演义216回评书在线收听');
      expect(detail.chapters.map((Chapter c) => c.title).toList(), <String>[
        '隋唐演义002回',
        '隋唐演义010回',
        '隋唐演义020回',
      ]);
      expect(detail.chapters.first.url, 'https://audio.psmp3.com/55/2/a');
      expect(detail.chapters.first.extra['artist'], '单田芳');
      expect(detail.extra['parts'], 2);
    });

    test('resolve 用 https 地址并带 Referer', () async {
      final Psmp3Source source = Psmp3Source(
        httpClient: AppHttpClient(
          client: MockClient((http.Request request) async => htmlResponse('')),
        ),
      );
      final Playable playable = await source.resolve(
        Book.create(sourceId: 'psmp3', rawId: 'stf-styy', title: 'x'),
        const Chapter(
          id: 'a',
          title: '隋唐演义001回',
          url: '//audio.psmp3.com/55/2/a',
        ),
      );
      expect(playable.url, 'https://audio.psmp3.com/55/2/a');
      expect(playable.headers['Referer'], 'https://www.psmp3.com/');
      expect(playable.mimeType, 'audio/mpeg');
    });

    test('分卷页没有 APlayer 时抛出可读错误', () async {
      final MockClient client = MockClient((http.Request request) async {
        if (request.url.path.endsWith('.html') &&
            !request.url.path.contains('stf-styy/styy')) {
          return htmlResponse(psmp3BookHtml);
        }
        return htmlResponse('<html><body>无播放器</body></html>');
      });
      final Psmp3Source source = Psmp3Source(
        httpClient: AppHttpClient(client: client),
      );
      await expectLater(
        source.detail(
          Book.create(sourceId: 'psmp3', rawId: 'stf-styy', title: '单田芳隋唐演义'),
        ),
        throwsA(predicate<Object>((Object e) => '$e'.contains('没有解析到章节'))),
      );
    });

    test('非 2xx 与未知分类都报错', () async {
      final Psmp3Source gone = Psmp3Source(
        httpClient: AppHttpClient(
          client: MockClient(
            (http.Request request) async =>
                htmlResponse('blocked', status: 403),
          ),
        ),
      );
      await expectLater(
        gone.catalog(category: '单田芳'),
        throwsA(predicate<Object>((Object e) => '$e'.contains('HTTP 403'))),
      );

      final Psmp3Source unknown = Psmp3Source(
        httpClient: AppHttpClient(
          client: MockClient((http.Request request) async {
            fail('未知分类不应该请求网络');
          }),
        ),
      );
      await expectLater(
        unknown.catalog(category: '不存在的演员'),
        throwsA(predicate<Object>((Object e) => '$e'.contains('没有这个分类'))),
      );
    });
  });
}
