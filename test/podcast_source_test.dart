import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/podcast_source.dart';

/// 固定响应：按 UTF-8 编码字节，避免 http 包按 latin1 误解码中文。
http.Response textResponse(
  String body, {
  int status = 200,
  String contentType = 'text/html; charset=utf-8',
}) {
  return http.Response.bytes(
    utf8.encode(body),
    status,
    headers: <String, String>{'content-type': contentType},
  );
}

http.Response jsonResponse(Map<String, dynamic> body) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    200,
    headers: <String, String>{
      'content-type': 'application/json; charset=utf-8',
    },
  );
}

const String itunesJson = '''
{
  "resultCount": 3,
  "results": [
    {
      "collectionName": "故事FM",
      "artistName": "寇爱哲",
      "feedUrl": "https://feed.example.com/story.xml",
      "artworkUrl600": "https://img.example.com/story-600.jpg",
      "artworkUrl100": "https://img.example.com/story-100.jpg",
      "genres": ["Podcast", "故事"],
      "collectionViewUrl": "https://podcasts.apple.com/cn/podcast/id1"
    },
    {
      "collectionName": "无 feed 的条目",
      "artistName": "某人",
      "feedUrl": "",
      "genres": ["Podcast"]
    },
    {
      "collectionName": "夜间飞行",
      "artistName": "主播",
      "feedUrl": "https://feed.example.com/night.xml",
      "artworkUrl600": "//img.example.com/night.jpg",
      "genres": ["Podcast"]
    }
  ]
}
''';

const String rssXml = '''
<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
  <channel>
    <title>夜航故事</title>
    <link>https://example.com/podcast</link>
    <description>每期一个故事</description>
    <image><url>https://example.com/cover.jpg</url></image>
    <item>
      <title>第 1 集 开端</title>
      <guid>ep-1</guid>
      <enclosure url="https://cdn.example.com/1.mp3" type="audio/mpeg" length="1"/>
      <itunes:duration>01:05</itunes:duration>
      <description>第一期简介</description>
    </item>
    <item>
      <title>第 2 集 发展</title>
      <guid>ep-2</guid>
      <link>https://example.com/ep2</link>
    </item>
  </channel>
</rss>
''';

void main() {
  group('播客源：iTunes 目录', () {
    test('搜索把 feedUrl 当作一本书，并跳过没有 feed 的条目', () async {
      final List<Uri> calls = <Uri>[];
      final MockClient client = MockClient((http.Request request) async {
        calls.add(request.url);
        return jsonResponse(jsonDecode(itunesJson) as Map<String, dynamic>);
      });
      final PodcastSource source = PodcastSource(
        httpClient: AppHttpClient(client: client),
      );

      final List<Book> books = await source.search(' 故事 ');

      expect(calls.length, 1);
      expect(calls.first.host, 'itunes.apple.com');
      expect(calls.first.path, '/search');
      expect(calls.first.queryParameters['term'], '故事');
      expect(calls.first.queryParameters['country'], 'cn');
      expect(calls.first.queryParameters['media'], 'podcast');
      expect(books.length, 2);
      expect(books.first.rawId, 'https://feed.example.com/story.xml');
      expect(books.first.id, 'podcast:https://feed.example.com/story.xml');
      expect(books.first.title, '故事FM');
      expect(books.first.author, '寇爱哲');
      expect(books.first.coverUrl, 'https://img.example.com/story-600.jpg');
      expect(
        books.first.extra['feedUrl'],
        'https://feed.example.com/story.xml',
      );
      expect(books.last.coverUrl, 'https://img.example.com/night.jpg');
      expect(books.first.chapters, isEmpty);
    });

    test('空关键词不发起请求', () async {
      final MockClient client = MockClient((http.Request request) async {
        fail('空关键词不应该访问网络：${request.url}');
      });
      final PodcastSource source = PodcastSource(
        httpClient: AppHttpClient(client: client),
      );
      expect(await source.search('   '), isEmpty);
    });

    test('搜索结果是空数组时返回空列表', () async {
      final MockClient client = MockClient(
        (http.Request request) async =>
            jsonResponse(<String, dynamic>{'resultCount': 0}),
      );
      final PodcastSource source = PodcastSource(
        httpClient: AppHttpClient(client: client),
      );
      expect(await source.search('不存在'), isEmpty);
    });
  });

  group('播客源：RSS 章节', () {
    test('bookFromFeed 解析标题、封面、章节与时长', () async {
      final MockClient client = MockClient(
        (http.Request request) async =>
            textResponse(rssXml, contentType: 'application/rss+xml'),
      );
      final PodcastSource source = PodcastSource(
        httpClient: AppHttpClient(client: client),
      );

      final Book book = await source.bookFromFeed(
        'https://feed.example.com/story.xml',
      );

      expect(book.title, '夜航故事');
      expect(book.coverUrl, 'https://example.com/cover.jpg');
      expect(book.sourceUrl, 'https://example.com/podcast');
      expect(book.chapters.length, 2);
      final Chapter first = book.chapters.first;
      expect(first.id, 'ep-1');
      expect(first.title, '第 1 集 开端');
      expect(first.url, 'https://cdn.example.com/1.mp3');
      expect(first.duration, const Duration(seconds: 65));
      expect(first.extra['enclosure'], 'https://cdn.example.com/1.mp3');
      // 没有 enclosure 的条目回退到 link。
      expect(book.chapters.last.url, 'https://example.com/ep2');
      expect(book.chapters.last.duration, isNull);
    });

    test('详情在章节为空时补齐 RSS 章节', () async {
      final MockClient client = MockClient(
        (http.Request request) async => textResponse(rssXml),
      );
      final PodcastSource source = PodcastSource(
        httpClient: AppHttpClient(client: client),
      );
      final Book book = await source.detail(
        Book.create(
          sourceId: 'podcast',
          rawId: 'https://feed.example.com/story.xml',
          title: '夜航故事',
        ),
      );
      expect(book.chapters.length, 2);
    });

    test('详情已有章节时不再请求', () async {
      final MockClient client = MockClient((http.Request request) async {
        fail('已有章节不应该再拉 RSS：${request.url}');
      });
      final PodcastSource source = PodcastSource(
        httpClient: AppHttpClient(client: client),
      );
      final Book book = Book.create(
        sourceId: 'podcast',
        rawId: 'https://feed.example.com/story.xml',
        title: '夜航故事',
        chapters: const <Chapter>[
          Chapter(id: 'a', title: '第 1 集', url: 'https://cdn/a.mp3'),
        ],
      );
      expect((await source.detail(book)).chapters.length, 1);
    });

    test('RSS 结构损坏时抛出可读错误', () async {
      final MockClient client = MockClient(
        (http.Request request) async => textResponse('<rss><channel><title>x'),
      );
      final PodcastSource source = PodcastSource(
        httpClient: AppHttpClient(client: client),
      );
      await expectLater(
        source.bookFromFeed('https://feed.example.com/broken.xml'),
        throwsA(
          predicate<Object>(
            (Object error) =>
                '$error'.contains('播客 RSS 解析失败') &&
                '$error'.contains('broken.xml'),
          ),
        ),
      );
    });

    test('空响应也按解析失败处理', () async {
      final MockClient client = MockClient(
        (http.Request request) async => textResponse(''),
      );
      final PodcastSource source = PodcastSource(
        httpClient: AppHttpClient(client: client),
      );
      await expectLater(
        source.bookFromFeed('https://feed.example.com/empty.xml'),
        throwsA(isA<Exception>()),
      );
    });

    test('非 2xx 抛出 HTTP 状态错误', () async {
      final MockClient client = MockClient(
        (http.Request request) async => textResponse('not found', status: 404),
      );
      final PodcastSource source = PodcastSource(
        httpClient: AppHttpClient(client: client),
      );
      await expectLater(
        source.detail(
          Book.create(
            sourceId: 'podcast',
            rawId: 'https://feed.example.com/gone.xml',
            title: '已下架',
          ),
        ),
        throwsA(
          predicate<Object>((Object error) => '$error'.contains('HTTP 404')),
        ),
      );
    });
  });

  group('播客源：目录与播放', () {
    test('目录逐个 feed 容错：坏 feed 跳过', () async {
      final MockClient client = MockClient((http.Request request) async {
        if (request.url.host == 'feed.xyzfm.space' &&
            request.url.path.contains('yqmvctflkkxt')) {
          return textResponse('<rss>坏数据');
        }
        return textResponse(rssXml);
      });
      final PodcastSource source = PodcastSource(
        httpClient: AppHttpClient(client: client),
      );
      final List<Book> books = await source.catalog();
      expect(books.length, PodcastSource.featuredFeeds.length - 1);
      expect(books.every((Book b) => b.title == '夜航故事'), isTrue);
    });

    test('目录全部失败时抛出最后一个错误', () async {
      final MockClient client = MockClient(
        (http.Request request) async => textResponse('', status: 404),
      );
      final PodcastSource source = PodcastSource(
        httpClient: AppHttpClient(client: client),
      );
      await expectLater(source.catalog(), throwsA(isA<Exception>()));
    });

    test('resolve 返回 enclosure 音频地址', () async {
      final PodcastSource source = PodcastSource(
        httpClient: AppHttpClient(
          client: MockClient((http.Request request) async => textResponse('')),
        ),
      );
      final Playable playable = await source.resolve(
        Book.create(sourceId: 'podcast', rawId: 'f', title: 'x'),
        const Chapter(
          id: 'ep-1',
          title: '第 1 集',
          extra: <String, dynamic>{
            'enclosure': 'https://cdn.example.com/1.mp3',
            'link': 'https://example.com/ep2',
          },
        ),
      );
      expect(playable.kind, PlayableKind.audio);
      expect(playable.url, 'https://cdn.example.com/1.mp3');
      expect(playable.headers, isEmpty);
    });

    test('resolve 在没有 enclosure 时回退到 link', () async {
      final PodcastSource source = PodcastSource(
        httpClient: AppHttpClient(
          client: MockClient((http.Request request) async => textResponse('')),
        ),
      );
      final Playable playable = await source.resolve(
        Book.create(sourceId: 'podcast', rawId: 'f', title: 'x'),
        const Chapter(
          id: 'ep-2',
          title: '第 2 集',
          // RSS 里没有 enclosure 时，解析阶段会把 link 落到 chapter.url。
          url: 'https://example.com/ep2',
          extra: <String, dynamic>{
            'enclosure': '',
            'link': 'https://example.com/ep2',
          },
        ),
      );
      expect(playable.url, 'https://example.com/ep2');
    });

    test('resolve 对没有地址的章节报错', () async {
      final PodcastSource source = PodcastSource(
        httpClient: AppHttpClient(
          client: MockClient((http.Request request) async => textResponse('')),
        ),
      );
      await expectLater(
        source.resolve(
          Book.create(sourceId: 'podcast', rawId: 'f', title: 'x'),
          const Chapter(
            id: 'ep-3',
            title: '第 3 集',
            extra: <String, dynamic>{'enclosure': '', 'link': ''},
          ),
        ),
        throwsA(
          predicate<Object>((Object error) => '$error'.contains('没有可播放')),
        ),
      );
    });
  });
}
