import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/cms_audio_source.dart';

AppHttpClient fakeHttp(
  Future<http.Response> Function(http.Request request) handler,
) {
  return AppHttpClient(
    client: MockClient(handler),
    charsetDecoder: (String charset, List<int> bytes) async =>
        utf8.decode(bytes),
  );
}

http.Response jsonResponse(String body, {int statusCode = 200}) {
  return http.Response.bytes(
    utf8.encode(body),
    statusCode,
    headers: <String, String>{
      'content-type': 'application/json; charset=utf-8',
    },
  );
}

http.Response htmlResponse(String body) {
  return http.Response.bytes(
    utf8.encode(body),
    200,
    headers: <String, String>{'content-type': 'text/html; charset=utf-8'},
  );
}

String searchPage() {
  return '''
<html><body>
<div class="category-list">
  <h3 class="caterank">搜索“凡人”结果</h3>
  <div class="c-page"><span class="current">1</span>&nbsp;</div>
  <ul>
    <li>
      <div class="img"><a href="/wuxiaxuanhuan/1770.html" title="凡人修仙传">
        <img width="120" height="160" src="https://img.example.com/1770.png" alt="凡人修仙传"></a></div>
      <div class="info">
        <h4><a href="/wuxiaxuanhuan/1770.html" title="凡人修仙传">凡人修仙传</a></h4>
        <p>类别：武侠玄幻</p>
        <p>作者：忘语</p>
        <p>播音：关彦之</p>
        <p>时间：2023-09-19 09:13:46</p>
      </div>
    </li>
    <li>
      <div class="img"><a href="/wuxiaxuanhuan/1528.html" title="凡人修仙传之仙界篇">
        <img src="https://img.example.com/1528.png" alt="凡人修仙传之仙界篇"></a></div>
      <div class="info">
        <h4><a href="/wuxiaxuanhuan/1528.html">凡人修仙传之仙界篇</a></h4>
        <p>类别：武侠玄幻</p>
        <p>作者：忘语</p>
        <p>播音：桑梓</p>
        <p>时间：2023-07-05 23:13:41</p>
      </div>
    </li>
  </ul>
</div>
</body></html>
''';
}

String categoryPage() {
  return '''
<html><body>
<div class="category-list">
  <h3 class="caterank">武侠玄幻列表</h3>
  <div class="c-page"><span class="current">2</span>
    <a href="/wuxiaxuanhuan/index3.html">3</a>
    <a href="/wuxiaxuanhuan/index28.html" class="next pagegbk">尾页</a></div>
  <ul>
    <li>
      <div class="img"><a href="/wuxiaxuanhuan/2084.html"><img src="https://img.example.com/2084.jpg"></a></div>
      <div class="info">
        <h4><a href="/wuxiaxuanhuan/2084.html">无敌剑域</a></h4>
        <p>类别：武侠玄幻</p>
        <p>作者：青鸾峰上</p>
        <p>播音：有声的紫襟</p>
        <p>状态：全集完结</p>
        <p>时间：2026-07-20 16:17:17</p>
      </div>
    </li>
  </ul>
</div>
</body></html>
''';
}

String mobileCategoryPage() {
  return '''
<html><body>
<section class="category">
  <h1>武侠玄幻</h1>
  <div class="cate-nav">
    <a href="/wuxiaxuanhuan/index1-order-hits.html" data="order-hits">按人气排</a>
  </div>
  <div class="clist">
    <a href="/wuxiaxuanhuan/2117.html">
      <dl>
        <dt><img src="https://img.example.com/2117.jpg" alt="无敌剑域" width="75" height="100"></dt>
        <dd>
          <h3>无敌剑域</h3>
          <p>类别：武侠玄幻</p>
          <p>作者：青鸾峰上</p>
          <p>播音：有声的紫襟</p>
          <p>时间：2026-07-20 16:17:16</p>
        </dd>
      </dl>
    </a>
    <a href="/wuxiaxuanhuan/2114.html">
      <dl>
        <dt><img src="https://img.example.com/2114.jpg" alt="我身上有条龙"></dt>
        <dd>
          <h3>我身上有条龙</h3>
          <p>类别：武侠玄幻</p>
          <p>作者：香辣小龙虾</p>
        </dd>
      </dl>
    </a>
  </div>
</section>
</body></html>
''';
}

String bookPage() {
  return '''
<html><body>
<div class="bookinfo">
  <div class="book">
    <div class="bimg">
      <img width="180" height="240" src="https://img.example.com/1770.jpg" alt="凡人修仙传有声小说">
    </div>
    <div class="binfo">
      <h1>凡人修仙传有声小说</h1>
      <p>类别：武侠玄幻</p>
      <p>作者：忘语</p>
      <p>播音：关彦之</p>
      <p>状态：全集完结</p>
    </div>
  </div>
</div>
<div class="intro"><p>一个普通的山村穷小子，偶然之下跨入江湖小门派。</p></div>
<div class="playlist">
  <h3>凡人修仙传在线收听</h3>
  <div class="plist">
    <ul>
      <li><a class="f" href="/wuxiaxuanhuan/1770/0-1.html">第1集</a></li>
      <li><a href="/wuxiaxuanhuan/1770/0-2.html">第2集</a></li>
    </ul>
  </div>
</div>
</body></html>
''';
}

String playApiBody({int status = 1}) {
  return '\uFEFF${jsonEncode(<String, dynamic>{'url': status == 1 ? 'https://cloud.guoguo.org.cn/nyts.php?uid=t002/23-凡人修仙传/0001.mp3' : '', 'status': status, 'ourl': ''})}';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('听书站搜索', () {
    test('搜索页解析书名、作者、播音与封面', () async {
      late Uri requested;
      final AppHttpClient client = fakeHttp((http.Request request) async {
        requested = request.url;
        return htmlResponse(searchPage());
      });
      final NianYinSource source = NianYinSource(httpClient: client);

      final List<Book> books = await source.search('凡人');

      expect(books, hasLength(2));
      expect(books.first.title, '凡人修仙传');
      expect(books.first.author, '忘语');
      expect(books.first.extra['artist'], '关彦之');
      expect(books.first.coverUrl, 'https://img.example.com/1770.png');
      expect(books.first.category, '武侠玄幻');
      expect(
        books.first.sourceUrl,
        'https://www.nianyin.com/wuxiaxuanhuan/1770.html',
      );
      expect(books.first.description, contains('播音：关彦之'));
      expect(requested.queryParameters['s'], 'ting-search-wd-凡人-p-1.html');
      expect(
        (await source.search('凡人', page: 3)).first.sourceUrl,
        endsWith('1770.html'),
      );
      expect(source.supportsImport, isTrue);
    });

    test('页面结构变化时抛异常而不是返回空列表', () async {
      final AppHttpClient client = fakeHttp(
        (http.Request request) async =>
            htmlResponse('<html><body><div>改版了</div></body></html>'),
      );
      final NianYinSource source = NianYinSource(httpClient: client);

      expect(
        () => source.search('凡人'),
        throwsA(predicate((Object error) => '$error'.contains('结构变化'))),
      );
      expect(
        () => source.catalog(category: '武侠玄幻'),
        throwsA(predicate((Object error) => '$error'.contains('结构变化'))),
      );
      expect(
        () => source.catalog(category: '不存在的分类'),
        throwsA(predicate((Object error) => '$error'.contains('没有这个分类'))),
      );
    });

    test('页面结构完全不认识时，报错里带上真正请求的地址', () async {
      final AppHttpClient client = fakeHttp(
        (http.Request request) async =>
            htmlResponse('<html><body><div>改版了</div></body></html>'),
      );
      final NianYinSource source = NianYinSource(httpClient: client);

      expect(
        () => source.catalog(category: '恐怖灵异', page: 3),
        throwsA(
          predicate(
            (Object error) =>
                '$error'.contains('结构变化') &&
                '$error'.contains(
                  'https://www.nianyin.com/kongbulingyi/index3.html',
                ),
          ),
        ),
      );
    });
  });

  group('听书站目录', () {
    test('分类页按 indexN.html 翻页，并带状态行', () async {
      final List<Uri> requested = <Uri>[];
      final AppHttpClient client = fakeHttp((http.Request request) async {
        requested.add(request.url);
        return htmlResponse(categoryPage());
      });
      final YouTingSource source = YouTingSource(httpClient: client);

      final List<Book> books = await source.catalog(category: '武侠玄幻', page: 2);

      expect(
        requested.single.toString(),
        'https://www.ting15.com/wuxiaxuanhuan/index2.html',
      );
      expect(books, hasLength(1));
      expect(books.single.title, '无敌剑域');
      expect(books.single.description, contains('全集完结'));
      expect(source.categories, contains('武侠玄幻'));
    });

    test('默认分类取第一个，站点信息各不相同', () async {
      final AppHttpClient client = fakeHttp(
        (http.Request request) async => htmlResponse(categoryPage()),
      );
      final YouTingSource source = YouTingSource(httpClient: client);
      final List<Book> books = await source.catalog();

      expect(books, hasLength(1));
      expect(source.id, 'youting');
      expect(source.name, '有听网');
      expect(NianYinSource().id, 'nianyin');
      expect(NianYinSource().name, '念音网');
      expect(source.group, '在线内容');
    });

    // 同一套站点程序还有手机版模板（`m.ting15.com` 下同样的分类路径），
    // 列表是 `.clist > a > dl`：以前只认 `.category-list`，命中手机版就会
    // 抛「结构变化」导致整个目录空态，这里锁住双模板解析。
    test('手机版模板（.clist）也能解析出同样的书籍', () async {
      final AppHttpClient client = fakeHttp(
        (http.Request request) async => htmlResponse(mobileCategoryPage()),
      );
      final NianYinSource source = NianYinSource(httpClient: client);

      final List<Book> books = await source.catalog(category: '武侠玄幻');

      expect(books, hasLength(2));
      expect(books.first.title, '无敌剑域');
      expect(books.first.author, '青鸾峰上');
      expect(books.first.extra['artist'], '有声的紫襟');
      expect(books.first.extra['updatedAt'], '2026-07-20 16:17:16');
      expect(books.first.category, '武侠玄幻');
      expect(books.first.coverUrl, 'https://img.example.com/2117.jpg');
      expect(
        books.first.sourceUrl,
        'https://www.nianyin.com/wuxiaxuanhuan/2117.html',
      );
      expect(books.first.description, contains('播音：有声的紫襟'));
      // 手机版列表没有「状态」行，第二本书也没有播音，不能因此丢掉条目。
      expect(books.last.title, '我身上有条龙');
      expect(books.last.description, isEmpty);
    });
  });

  group('听书站详情', () {
    test('书籍页解析章节、简介与标题', () async {
      final AppHttpClient client = fakeHttp(
        (http.Request request) async => htmlResponse(bookPage()),
      );
      final NianYinSource source = NianYinSource(httpClient: client);
      final Book book = Book.create(
        sourceId: 'nianyin',
        rawId: 'https://www.nianyin.com/wuxiaxuanhuan/1770.html',
        title: '凡人修仙传',
        sourceUrl: 'https://www.nianyin.com/wuxiaxuanhuan/1770.html',
      );

      final Book detailed = await source.detail(book);

      expect(detailed.title, '凡人修仙传');
      expect(detailed.chapters, hasLength(2));
      expect(detailed.chapters.first.title, '第1集');
      expect(
        detailed.chapters.first.url,
        'https://www.nianyin.com/wuxiaxuanhuan/1770/0-1.html',
      );
      expect(detailed.description, contains('山村穷小子'));
      // 真实书籍页的封面在 `.bookinfo .book .bimg img`，旧的 `.pic img` 已不存在。
      expect(detailed.coverUrl, 'https://img.example.com/1770.jpg');
    });

    test('书籍页没有章节时抛异常', () async {
      final AppHttpClient client = fakeHttp(
        (http.Request request) async =>
            htmlResponse('<html><body></body></html>'),
      );
      final NianYinSource source = NianYinSource(httpClient: client);

      expect(
        () => source.detail(
          Book.create(
            sourceId: 'nianyin',
            rawId: 'https://www.nianyin.com/wuxiaxuanhuan/1770.html',
            title: '凡人修仙传',
            sourceUrl: 'https://www.nianyin.com/wuxiaxuanhuan/1770.html',
          ),
        ),
        throwsA(predicate((Object error) => '$error'.contains('找不到章节列表'))),
      );
    });
  });

  group('听书站播放', () {
    test('按书号与集号取音频，改写成静态直链并带 Referer', () async {
      late http.Request apiRequest;
      final AppHttpClient client = fakeHttp((http.Request request) async {
        apiRequest = request;
        return jsonResponse(playApiBody());
      });
      final NianYinSource source = NianYinSource(httpClient: client);

      final Playable playable = await source.resolve(
        Book.create(
          sourceId: 'nianyin',
          rawId: 'https://www.nianyin.com/wuxiaxuanhuan/1770.html',
          title: '凡人修仙传',
          sourceUrl: 'https://www.nianyin.com/wuxiaxuanhuan/1770.html',
        ),
        Chapter(
          id: 'https://www.nianyin.com/wuxiaxuanhuan/1770/0-1.html',
          title: '第1集',
          url: 'https://www.nianyin.com/wuxiaxuanhuan/1770/0-1.html',
        ),
      );

      expect(apiRequest.method, 'POST');
      expect(apiRequest.url.queryParameters['s'], 'api-getneoplay');
      expect(apiRequest.body, contains('bookId=1770'));
      expect(apiRequest.body, contains('page=1'));
      expect(
        apiRequest.headers['Referer'],
        'https://www.nianyin.com/wuxiaxuanhuan/1770/0-1.html',
      );
      expect(playable.kind, PlayableKind.audio);
      expect(playable.live, isFalse);
      expect(
        playable.url,
        'https://oss-links.guoguo.org.cn/uploads/t002/23-凡人修仙传/0001.mp3',
      );
      expect(playable.headers['Referer'], 'https://www.nianyin.com/');
    });

    test('地址不是标准格式时退回播放页 meta 取书号与集号', () async {
      final List<http.Request> requests = <http.Request>[];
      final AppHttpClient client = fakeHttp((http.Request request) async {
        requests.add(request);
        if (request.method == 'GET') {
          return htmlResponse('''
<html><head>
  <meta name="_b" content="1770" />
  <meta name="_cp" content="12" />
</head><body></body></html>
''');
        }
        return jsonResponse(playApiBody());
      });
      final NianYinSource source = NianYinSource(httpClient: client);

      await source.resolve(
        Book.create(
          sourceId: 'nianyin',
          rawId: 'https://www.nianyin.com/wuxiaxuanhuan/1770.html',
          title: '凡人修仙传',
          sourceUrl: 'https://www.nianyin.com/wuxiaxuanhuan/1770.html',
        ),
        Chapter(
          id: 'https://www.nianyin.com/player/1770.html',
          title: '第12集',
          url: 'https://www.nianyin.com/player/1770.html',
        ),
      );

      expect(requests, hasLength(2));
      expect(requests.first.method, 'GET');
      expect(requests.last.body, contains('bookId=1770'));
      expect(requests.last.body, contains('page=12'));
    });

    test('章节已下架、返回非 JSON、地址无法识别都抛可读异常', () async {
      final AppHttpClient removed = fakeHttp(
        (http.Request request) async => jsonResponse(playApiBody(status: -1)),
      );
      expect(
        () => NianYinSource(httpClient: removed).resolve(
          Book.create(
            sourceId: 'nianyin',
            rawId: 'https://www.nianyin.com/wuxiaxuanhuan/1770.html',
            title: '凡人修仙传',
            sourceUrl: 'https://www.nianyin.com/wuxiaxuanhuan/1770.html',
          ),
          Chapter(
            id: 'https://www.nianyin.com/wuxiaxuanhuan/1770/0-999.html',
            title: '第999集',
            url: 'https://www.nianyin.com/wuxiaxuanhuan/1770/0-999.html',
          ),
        ),
        throwsA(predicate((Object error) => '$error'.contains('已经不存在'))),
      );

      final AppHttpClient broken = fakeHttp(
        (http.Request request) async =>
            htmlResponse('<html>bad gateway</html>'),
      );
      expect(
        () => NianYinSource(httpClient: broken).resolve(
          Book.create(
            sourceId: 'nianyin',
            rawId: 'https://www.nianyin.com/wuxiaxuanhuan/1770.html',
            title: '凡人修仙传',
            sourceUrl: 'https://www.nianyin.com/wuxiaxuanhuan/1770.html',
          ),
          Chapter(
            id: 'https://www.nianyin.com/wuxiaxuanhuan/1770/0-1.html',
            title: '第1集',
            url: 'https://www.nianyin.com/wuxiaxuanhuan/1770/0-1.html',
          ),
        ),
        throwsA(predicate((Object error) => '$error'.contains('无法识别的数据'))),
      );

      expect(
        () => NianYinSource(httpClient: broken).resolve(
          Book.create(sourceId: 'nianyin', rawId: 'x', title: 'x'),
          const Chapter(id: 'x', title: 'x'),
        ),
        throwsA(predicate((Object error) => '$error'.contains('没有可播放的页面地址'))),
      );
    });

    test('播放页地址解析只认标准章节格式', () {
      expect(CmsAudioSource.parsePlayPath('/wuxiaxuanhuan/1770/0-12.html'), (
        '1770',
        '12',
      ));
      expect(CmsAudioSource.parsePlayPath('/wuxiaxuanhuan/1770.html'), isNull);
    });
  });

  group('听书站导入', () {
    test('接受本站书籍链接，拒绝别的站点', () async {
      final AppHttpClient client = fakeHttp(
        (http.Request request) async => htmlResponse(bookPage()),
      );
      final NianYinSource source = NianYinSource(httpClient: client);

      final Book? imported = await source.importLink(
        '【凡人修仙传】 https://www.nianyin.com/wuxiaxuanhuan/1770.html 复制打开',
      );
      expect(imported, isNotNull);
      expect(imported!.title, '凡人修仙传');
      expect(imported.chapters, hasLength(2));

      expect(
        await source.importLink(
          'https://www.ting15.com/wuxiaxuanhuan/1770.html',
        ),
        isNull,
      );
      expect(await source.importLink('随便一段文字'), isNull);
      expect(
        await source.importLink('https://www.nianyin.com/zhuanti/2024.html'),
        isNull,
      );
    });
  });
}
