import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/bilibili_source.dart';
import 'package:tingshu_app/sources/registry.dart';
import 'package:tingshu_app/sources/source.dart';
import 'package:tingshu_app/sources/ximalaya_source.dart';
import 'package:tingshu_app/sources/ximalaya_crypto.dart';

const Map<String, String> _jsonHeaders = <String, String>{
  'content-type': 'application/json; charset=utf-8',
};

http.Response jsonResponse(Object body, {int status = 200}) =>
    http.Response(jsonEncode(body), status, headers: _jsonHeaders);

/// 按路径关键字路由的假 HTTP 客户端，顺便把每次请求记下来供断言。
class FakeHttp {
  FakeHttp(this.routes);

  final Map<String, http.Response Function(http.Request request)> routes;
  final List<http.Request> requests = <http.Request>[];

  late final MockClient client = MockClient((http.Request request) async {
    requests.add(request);
    for (final MapEntry<String, http.Response Function(http.Request)> entry
        in routes.entries) {
      if (request.url.path.contains(entry.key)) return entry.value(request);
    }
    return jsonResponse(<String, dynamic>{
      'code': -404,
      'message': '没有为 ${request.url.path} 配置假响应',
    });
  });

  AppHttpClient get httpClient => AppHttpClient(client: client);

  http.Request requestTo(String pathPart) => requests.firstWhere(
        (http.Request request) => request.url.path.contains(pathPart),
        orElse: () => throw StateError('没有请求过 $pathPart'),
      );

  bool hasRequestTo(String pathPart) => requests.any(
        (http.Request request) => request.url.path.contains(pathPart),
      );
}

Map<String, dynamic> biliNav({
  bool loggedIn = false,
  String mid = '',
  bool withWbi = true,
}) =>
    <String, dynamic>{
      'code': loggedIn ? 0 : -101,
      'message': loggedIn ? '0' : '账号未登录',
      'data': <String, dynamic>{
        'isLogin': loggedIn,
        'mid':
            loggedIn ? (mid.isEmpty ? 123456 : int.tryParse(mid) ?? 123456) : 0,
        if (withWbi)
          'wbi_img': <String, dynamic>{
            'img_url':
                'https://i0.hdslb.com/bfs/wbi/7cd084941338484aae1ad9425b84077c.png',
            'sub_url':
                'https://i0.hdslb.com/bfs/wbi/4932caff0ff746eab6f01bf08b70ac45.png',
          },
      },
    };

Map<String, dynamic> biliDashResponse({
  int bandwidthHigh = 203786,
  String? highUrl = 'https://cdn.bilivideo.com/high.m4s',
  String? highBackup,
}) {
  final Map<String, dynamic> high = <String, dynamic>{
    'id': 30280,
    'bandwidth': bandwidthHigh,
    'mimeType': 'audio/mp4',
  };
  if (highUrl != null) high['baseUrl'] = highUrl;
  if (highBackup != null) high['backupUrl'] = <String>[highBackup];
  return <String, dynamic>{
    'code': 0,
    'message': 'OK',
    'data': <String, dynamic>{
      'accept_quality': <int>[64, 32, 16],
      'dash': <String, dynamic>{
        'audio': <dynamic>[
          <String, dynamic>{
            'id': 30216,
            'bandwidth': 43962,
            'baseUrl': 'https://cdn.bilivideo.com/low.m4s',
            'mimeType': 'audio/mp4',
          },
          high,
        ],
      },
    },
  };
}

const String _aesSampleCipher =
    'snKr7BtRMlJ2LdDBVGL5UQ0MjkyNg0BcfOvjy0jXWQY5-EhZX6NDEfpaZCsc73igt5G1'
    'U9j6tfdzpt7w8i2RbA';
const String _aesSamplePlain =
    'https://aod.cos.tx.xmcdn.com/storages/test/a.m4a';

/// 网页版 `m.ximalaya.com/tracks/{id}.json` 的免费音轨样本。
Map<String, dynamic> xmFreeTrack({
  String trackId = '503082462',
  String? path64 = 'https://aod.cos.tx.xmcdn.com/free/64k.m4a',
  String? path32 = 'https://aod.cos.tx.xmcdn.com/free/32k.m4a',
  String? path,
  bool isPaid = false,
}) =>
    <String, dynamic>{
      'id': int.tryParse(trackId) ?? trackId,
      'duration': 466,
      'title': '《天地至尊》第1集',
      'nickname': '主播',
      'play_path_64': path64,
      'play_path_32': path32,
      'play_path': path,
      'is_paid': isPaid,
      'is_free': !isPaid,
      'album_id': 57161773,
    };

/// 付费 / 会员内容对匿名请求只返回 null 地址。
Map<String, dynamic> xmPaidTrack({String trackId = '325617128'}) =>
    <String, dynamic>{
      'id': int.tryParse(trackId) ?? trackId,
      'title': '三体 第1集',
      'play_path_64': null,
      'play_path_32': null,
      'play_path': null,
      'is_paid': true,
      'is_free': true,
    };

XimalayaSource xmSource(
  FakeHttp fake, {
  String cookies = '',
  String sign = '',
}) {
  final XimalayaSource source = XimalayaSource(httpClient: fake.httpClient);
  source.configure(
    SourceContext(
      logins: <String, SourceLogin>{
        'ximalaya': SourceLogin(
          cookies: cookies,
          headers: sign.isEmpty
              ? const <String, String>{}
              : <String, String>{'xm-sign': sign},
        ),
      },
    ),
  );
  return source;
}

BilibiliSource biliSource(FakeHttp fake, {String cookies = ''}) {
  final BilibiliSource source = BilibiliSource(httpClient: fake.httpClient);
  source.configure(
    SourceContext(
      logins: <String, SourceLogin>{'bilibili': SourceLogin(cookies: cookies)},
    ),
  );
  return source;
}

void main() {
  group('登录态判定', () {
    test('Cookie 字符串解析', () {
      final Map<String, String> cookies = CookieParser.parse(
        'SESSDATA=abc%2Fdef; bili_jct=xyz; 空=; =坏key',
      );
      expect(cookies['SESSDATA'], 'abc%2Fdef');
      expect(cookies['bili_jct'], 'xyz');
      expect(cookies.containsKey('坏key'), isFalse);
    });

    test('SourceLogin 判定登录态', () {
      expect(const SourceLogin().isLoggedIn, isFalse);
      expect(const SourceLogin(cookies: 'SESSDATA=abc').isLoggedIn, isTrue);
    });

    test('两家都只用真实有效的 Cookie 名判定登录成功', () {
      expect(BilibiliSource().loginCookieKeys, contains('SESSDATA'));
      // 喜马拉雅网页登录后种的是 `1&_token`（uid&token），
      // xmst / xmsu 只是会话标记，不能当成登录标志。
      expect(XimalayaSource().loginCookieKeys, contains('1&_token'));
      expect(XimalayaSource().loginCookieKeys, isNot(contains('xmst')));
      expect(XimalayaSource().signatureHeader, 'xm-sign');
    });

    test('喜马拉雅登录页固定为桌面版 /login，避免被跳到移动端唤起 App', () {
      // 应用 WebView 的 UA 带 Android 且窗口宽度 ≤1024，打开 www 域名任意页
      // 都会被网页脚本强制重定向到 m. 域名 → passport 移动端。
      // 只有直接以桌面版路径打开 /login 才保持本页渲染。
      expect(XimalayaSource().loginUrl, 'https://www.ximalaya.com/login');
    });
  });

  test('默认源列表不再注册登录高级源，个人订阅和存储源归入自有资源', () {
    final List<ContentSource> sources = SourceRegistry().sources;
    final Set<String> ids =
        sources.map((ContentSource source) => source.id).toSet();

    expect(ids, isNot(contains('bilibili')));
    expect(ids, isNot(contains('ximalaya')));
    expect(
      sources
          .singleWhere((ContentSource source) => source.id == 'custom_rss')
          .isPersonalResource,
      isTrue,
    );
    expect(
      sources
          .singleWhere((ContentSource source) => source.id == 'local')
          .isPersonalResource,
      isTrue,
    );
    expect(
      sources
          .singleWhere((ContentSource source) => source.id == 'webdav')
          .isPersonalResource,
      isTrue,
    );
    expect(
      sources
          .singleWhere((ContentSource source) => source.id == 'podcast')
          .isPersonalResource,
      isFalse,
    );
  });

  group('哔哩哔哩源', () {
    test('两级目录包含公开推荐与账号分类，旧分类字符串保留', () async {
      final BilibiliSource source = biliSource(
        FakeHttp(<String, http.Response Function(http.Request)>{}),
      );
      final List<SourceCategoryGroup> groups = await source.categoryGroups();

      expect(groups.map((SourceCategoryGroup group) => group.title), <String>[
        '推荐',
        '我的',
      ]);
      expect(groups[0].tabs.length, 9);
      expect(groups[0].tabs.first.value, 'search:有声小说');
      expect(
        groups[0]
            .tabs
            .singleWhere((SourceCategoryTab tab) => tab.title == '英文有声书')
            .value,
        'search:audiobooks',
      );
      expect(groups[1].tabs.map((SourceCategoryTab tab) => tab.value), <String>[
        'account:favorites',
        'account:collections',
      ]);
      expect(source.categories, <String>['我的收藏夹', '我收藏的合集']);
    });

    test('推荐分类直接复用公开搜索并透传分页，不读取登录导航', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/x/web-interface/search/all/v2': (http.Request request) {
            expect(request.url.queryParameters['keyword'], 'audiobooks');
            expect(request.url.queryParameters['page'], '2');
            return jsonResponse(<String, dynamic>{
              'code': 0,
              'data': <String, dynamic>{'result': <dynamic>[]},
            });
          },
        },
      );

      final List<Book> books = await biliSource(fake)
          .catalog(category: 'search:audiobooks', page: 2);
      expect(books, isEmpty);
      expect(fake.hasRequestTo('/x/web-interface/nav'), isFalse);
    });

    test('我的新分类值仍分别读取收藏夹与订阅合集接口', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/x/web-interface/nav': (http.Request request) =>
              jsonResponse(biliNav(loggedIn: true, mid: '42')),
          '/x/v3/fav/folder/created/list-all': (http.Request request) =>
              jsonResponse(<String, dynamic>{
                'code': 0,
                'data': <String, dynamic>{'list': <dynamic>[]},
              }),
          '/x/v3/fav/folder/collected/list': (http.Request request) =>
              jsonResponse(<String, dynamic>{
                'code': 0,
                'data': <String, dynamic>{'list': <dynamic>[]},
              }),
        },
      );
      final BilibiliSource source = biliSource(fake, cookies: 'SESSDATA=abc');

      await source.catalog(category: 'account:favorites');
      await source.catalog(category: 'account:collections');
      expect(fake.hasRequestTo('/x/v3/fav/folder/created/list-all'), isTrue);
      expect(fake.hasRequestTo('/x/v3/fav/folder/collected/list'), isTrue);
    });

    test('未登录也能搜索，只取 video 结果块', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/x/web-interface/search/all/v2': (http.Request request) =>
              jsonResponse(<String, dynamic>{
                'code': 0,
                'data': <String, dynamic>{
                  'result': <dynamic>[
                    <String, dynamic>{
                      'result_type': 'media_bangumi',
                      'data': <dynamic>[],
                    },
                    <String, dynamic>{
                      'result_type': 'video',
                      'data': <dynamic>[
                        <String, dynamic>{
                          'bvid': 'BV1xx411c7mD',
                          'title': '【三体】<em>有声</em>解读',
                          'author': 'UP主',
                          'pic': '//i0.hdslb.com/a.jpg',
                          'description': 'desc',
                          'typename': '知识',
                          'aid': 123,
                        },
                      ],
                    },
                  ],
                },
              }),
        },
      );
      final List<Book> books = await biliSource(fake).search('三体');
      expect(books.length, 1);
      expect(books.first.title, '【三体】有声解读');
      expect(books.first.coverUrl, 'https://i0.hdslb.com/a.jpg');
      expect(books.first.rawId, 'BV1xx411c7mD');
    });

    test('未登录也能看详情，分 P 展开成章节', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/x/web-interface/view': (http.Request request) =>
              jsonResponse(<String, dynamic>{
                'code': 0,
                'data': <String, dynamic>{
                  'title': '合集标题',
                  'pic': '//i0.hdslb.com/b.jpg',
                  'desc': '简介',
                  'owner': <String, dynamic>{'name': 'UP'},
                  'pages': <dynamic>[
                    <String, dynamic>{'cid': 111, 'part': 'P1 上', 'page': 1},
                    <String, dynamic>{'cid': 222, 'part': 'P2 下', 'page': 2},
                  ],
                },
              }),
        },
      );
      final Book detail = await biliSource(fake).detail(
        Book.create(sourceId: 'bilibili', rawId: 'BV1xx411c7mD', title: 'x'),
      );
      expect(detail.chapters.length, 2);
      expect(detail.chapters.first.extra['cid'], '111');
      expect(detail.chapters.last.title, 'P2 下');
      expect(detail.author, 'UP');
    });

    test('未登录读收藏夹：抛出登录请求且文案指明「收藏夹」', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/x/web-interface/nav': (http.Request request) =>
              jsonResponse(biliNav()),
        },
      );
      await expectLater(
        biliSource(fake).catalog(category: '我的收藏夹'),
        throwsA(
          isA<LoginRequiredException>()
              .having(
                (LoginRequiredException e) => e.sourceId,
                'sourceId',
                'bilibili',
              )
              .having(
                (LoginRequiredException e) => e.message,
                'message',
                allOf(contains('收藏夹'), contains('登录')),
              ),
        ),
      );
    });

    test('未登录读订阅合集：文案指明「合集」', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/x/web-interface/nav': (http.Request request) =>
              jsonResponse(biliNav()),
        },
      );
      await expectLater(
        biliSource(fake).catalog(category: '我收藏的合集'),
        throwsA(
          isA<LoginRequiredException>().having(
            (LoginRequiredException e) => e.message,
            'message',
            allOf(contains('合集'), contains('B 站账号')),
          ),
        ),
      );
    });

    test('登录后能列出我的收藏夹', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/x/web-interface/nav': (http.Request request) =>
              jsonResponse(biliNav(loggedIn: true, mid: '42')),
          '/x/v3/fav/folder/created/list-all': (http.Request request) {
            expect(request.url.queryParameters['up_mid'], '42');
            expect(request.headers['Cookie'], contains('SESSDATA=abc'));
            return jsonResponse(<String, dynamic>{
              'code': 0,
              'data': <String, dynamic>{
                'count': 1,
                'list': <dynamic>[
                  <String, dynamic>{
                    'id': 777,
                    'title': '睡前听',
                    'cover': '//i0.hdslb.com/c.jpg',
                    'intro': '放松',
                    'media_count': 12,
                  },
                ],
              },
            });
          },
        },
      );
      final List<Book> books = await biliSource(
        fake,
        cookies: 'SESSDATA=abc',
      ).catalog(category: '我的收藏夹');
      expect(books.length, 1);
      expect(books.first.rawId, 'fav_777');
      expect(books.first.title, '睡前听');
      expect(books.first.extra['mediaId'], '777');
    });

    test('登录后能列出订阅的合集（type=21 走合集分支）', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/x/web-interface/nav': (http.Request request) =>
              jsonResponse(biliNav(loggedIn: true, mid: '42')),
          '/x/v3/fav/folder/collected/list': (http.Request request) =>
              jsonResponse(<String, dynamic>{
                'code': 0,
                'data': <String, dynamic>{
                  'list': <dynamic>[
                    <String, dynamic>{
                      'id': 6056307,
                      'type': 21,
                      'title': '唐诗三百首',
                      'cover': '//i0.hdslb.com/d.jpg',
                      'media_count': 3,
                      'upper': <String, dynamic>{
                        'mid': 2007004733,
                        'name': 'UP',
                      },
                    },
                  ],
                },
              }),
        },
      );
      final List<Book> books = await biliSource(
        fake,
        cookies: 'SESSDATA=abc',
      ).catalog(category: '我收藏的合集');
      expect(books.single.rawId, 'season_6056307');
      expect(books.single.extra['mid'], '2007004733');
      expect(books.single.extra['isSeason'], isTrue);
    });

    test('收藏夹内容读不到时回环登录而不是静默返回空', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/x/v3/fav/resource/list': (http.Request request) =>
              jsonResponse(<String, dynamic>{'code': 0, 'data': null}),
        },
      );
      await expectLater(
        biliSource(fake).detail(
          Book.create(sourceId: 'bilibili', rawId: 'fav_777', title: '睡前听'),
        ),
        throwsA(
          isA<LoginRequiredException>().having(
            (LoginRequiredException e) => e.message,
            'message',
            contains('收藏夹'),
          ),
        ),
      );
    });

    test('播放：带 DASH 位请求 wbi 接口，取最高码率音频并带上必要请求头', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/x/web-interface/nav': (http.Request request) =>
              jsonResponse(biliNav()),
          '/x/player/wbi/playurl': (http.Request request) => jsonResponse(
                biliDashResponse(highUrl: 'https://cdn.bilivideo.com/high.m4s'),
              ),
        },
      );
      final Playable playable = await biliSource(fake).resolve(
        Book.create(sourceId: 'bilibili', rawId: 'BV1xx411c7mD', title: 'x'),
        const Chapter(
          id: '111',
          title: 'P1',
          extra: <String, dynamic>{'cid': 111, 'bvid': 'BV1xx411c7mD'},
        ),
      );
      final http.Request request = fake.requestTo('/x/player/wbi/playurl');
      final int fnval = int.parse(request.url.queryParameters['fnval']!);
      expect(fnval & 16, 16, reason: 'fnval 必须含 DASH 位才能拿到 dash.audio');
      expect(request.url.queryParameters['cid'], '111');
      expect(request.url.queryParameters['bvid'], 'BV1xx411c7mD');
      expect(request.url.queryParameters['wts'], isNotNull);
      expect(
        request.url.queryParameters['w_rid'],
        matches(RegExp(r'^[0-9a-f]{32}$')),
      );
      expect(playable.kind, PlayableKind.audio);
      expect(playable.url, 'https://cdn.bilivideo.com/high.m4s');
      expect(playable.mimeType, 'audio/mp4');
      expect(playable.headers['Referer'], 'https://www.bilibili.com/');
      expect(playable.headers['Origin'], 'https://www.bilibili.com');
      expect(playable.headers['User-Agent'], contains('Mozilla/5.0'));
    });

    test('播放：最高码率音轨缺地址时跳过，用下一条', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/x/web-interface/nav': (http.Request request) =>
              jsonResponse(biliNav()),
          '/x/player/wbi/playurl': (http.Request request) =>
              jsonResponse(biliDashResponse(highUrl: null)),
        },
      );
      final Playable playable = await biliSource(fake).resolve(
        Book.create(sourceId: 'bilibili', rawId: 'BV1xx411c7mD', title: 'x'),
        const Chapter(
          id: '111',
          title: 'P1',
          extra: <String, dynamic>{'cid': 111},
        ),
      );
      expect(playable.url, 'https://cdn.bilivideo.com/low.m4s');
    });

    test('播放：没有 baseUrl 时退回 backupUrl', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/x/web-interface/nav': (http.Request request) =>
              jsonResponse(biliNav()),
          '/x/player/wbi/playurl': (http.Request request) => jsonResponse(
                biliDashResponse(
                    highBackup: 'https://cdn.bilivideo.com/high.m4s'),
              ),
        },
      );
      final Playable playable = await biliSource(fake).resolve(
        Book.create(sourceId: 'bilibili', rawId: 'BV1xx411c7mD', title: 'x'),
        const Chapter(
          id: '111',
          title: 'P1',
          extra: <String, dynamic>{'cid': 111},
        ),
      );
      expect(playable.url, 'https://cdn.bilivideo.com/high.m4s');
    });

    test('收藏夹章节没有 cid：resolve 按章节位置补取对应分 P 的 cid', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/x/web-interface/nav': (http.Request request) =>
              jsonResponse(biliNav()),
          '/x/web-interface/view': (http.Request request) => jsonResponse(
                <String, dynamic>{
                  'code': 0,
                  'data': <String, dynamic>{
                    'pages': <dynamic>[
                      <String, dynamic>{'cid': 111, 'page': 1},
                      <String, dynamic>{'cid': 222, 'page': 2},
                      <String, dynamic>{'cid': 333, 'page': 3},
                    ],
                  },
                },
              ),
          '/x/player/wbi/playurl': (http.Request request) => jsonResponse(
                biliDashResponse(highUrl: 'https://cdn.bilivideo.com/high.m4s'),
              ),
        },
      );
      // 收藏夹 medias 不带 cid，章节 extra 只有 bvid。
      final Book book = Book.create(
        sourceId: 'bilibili',
        rawId: 'fav_777',
        title: '收藏夹',
        chapters: <Chapter>[
          const Chapter(
            id: 'BV1xx411c7mD',
            title: '第1集',
            extra: <String, dynamic>{'bvid': 'BV1xx411c7mD'},
          ),
          const Chapter(
            id: 'BV1xx411c7mD2',
            title: '第2集',
            extra: <String, dynamic>{'bvid': 'BV1xx411c7mD'},
          ),
        ],
      );
      final Playable playable = await biliSource(fake).resolve(
        book,
        book.chapters[1],
      );
      final http.Request view = fake.requestTo('/x/web-interface/view');
      expect(view.url.queryParameters['bvid'], 'BV1xx411c7mD');
      final http.Request playurl = fake.requestTo('/x/player/wbi/playurl');
      // 第二个章节 → 取分 P 2 的 cid=222，而不是第一个分 P。
      expect(playurl.url.queryParameters['cid'], '222');
      expect(playable.url, 'https://cdn.bilivideo.com/high.m4s');
    });

    test('播放：nav 没有 wbi_img 时退回不带签名的接口', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/x/web-interface/nav': (http.Request request) =>
              jsonResponse(biliNav(withWbi: false)),
          '/x/player/playurl': (http.Request request) => jsonResponse(
                biliDashResponse(
                    highUrl: 'https://cdn.bilivideo.com/plain.m4s'),
              ),
        },
      );
      final Playable playable = await biliSource(fake).resolve(
        Book.create(sourceId: 'bilibili', rawId: 'BV1xx411c7mD', title: 'x'),
        const Chapter(
          id: '111',
          title: 'P1',
          extra: <String, dynamic>{'cid': 111},
        ),
      );
      expect(fake.hasRequestTo('/x/player/wbi/playurl'), isFalse);
      expect(playable.url, 'https://cdn.bilivideo.com/plain.m4s');
    });

    test('播放：只有 durl（整段视频）时不退回去下视频，给可读错误', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/x/web-interface/nav': (http.Request request) =>
              jsonResponse(biliNav()),
          '/x/player/wbi/playurl': (http.Request request) =>
              jsonResponse(<String, dynamic>{
                'code': 0,
                'data': <String, dynamic>{
                  'accept_quality': <int>[16],
                  'durl': <dynamic>[
                    <String, dynamic>{
                      'url': 'https://cdn.bilivideo.com/video.mp4',
                    },
                  ],
                },
              }),
        },
      );
      await expectLater(
        biliSource(fake).resolve(
          Book.create(sourceId: 'bilibili', rawId: 'BV1xx411c7mD', title: 'x'),
          const Chapter(
            id: '111',
            title: 'P1',
            extra: <String, dynamic>{'cid': 111},
          ),
        ),
        throwsA(
          isA<Exception>().having(
            (Exception e) => e.toString(),
            'message',
            allOf(contains('DASH'), contains('登录')),
          ),
        ),
      );
    });

    test('登录态失效（code -101）抛登录请求', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/x/web-interface/nav': (http.Request request) =>
              jsonResponse(biliNav()),
          '/x/player/wbi/playurl': (http.Request request) =>
              jsonResponse(<String, dynamic>{'code': -101, 'message': '账号未登录'}),
        },
      );
      await expectLater(
        biliSource(fake).resolve(
          Book.create(sourceId: 'bilibili', rawId: 'BV1xx411c7mD', title: 'x'),
          const Chapter(
            id: '111',
            title: 'P1',
            extra: <String, dynamic>{'cid': 111},
          ),
        ),
        throwsA(isA<LoginRequiredException>()),
      );
    });

    test('风控 -412 给可读错误而不是登录提示', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/x/web-interface/search/all/v2': (http.Request request) =>
              jsonResponse(<String, dynamic>{'code': -412, 'message': '请求被拦截'}),
        },
      );
      await expectLater(
        biliSource(fake).search('三体'),
        throwsA(
          isA<Exception>().having(
            (Exception e) => e.toString(),
            'message',
            contains('412'),
          ),
        ),
      );
    });

    test('章节缺 cid 时用 view 接口补全', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/x/web-interface/nav': (http.Request request) =>
              jsonResponse(biliNav()),
          '/x/web-interface/view': (http.Request request) =>
              jsonResponse(<String, dynamic>{
                'code': 0,
                'data': <String, dynamic>{
                  'pages': <dynamic>[
                    <String, dynamic>{'cid': 999, 'page': 1},
                  ],
                },
              }),
          '/x/player/wbi/playurl': (http.Request request) {
            expect(request.url.queryParameters['cid'], '999');
            return jsonResponse(
              biliDashResponse(highUrl: 'https://cdn.bilivideo.com/a.m4s'),
            );
          },
        },
      );
      final Playable playable = await biliSource(fake).resolve(
        Book.create(sourceId: 'bilibili', rawId: 'BV1xx411c7mD', title: 'x'),
        const Chapter(id: 'BV1xx411c7mD', title: '第一集'),
      );
      expect(playable.url, 'https://cdn.bilivideo.com/a.m4s');
    });
  });

  group('喜马拉雅源', () {
    test('频道树只保留指定频道，解析全部与子分类并缓存成功结果', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/revision/category/allCategoryInfo': (http.Request request) =>
              jsonResponse(<String, dynamic>{
                'ret': 200,
                'data': <dynamic>[
                  <String, dynamic>{
                    'categories': <dynamic>[
                      <String, dynamic>{
                        'pinyin': 'lishi',
                        'displayName': '历史',
                        'subcategories': <dynamic>[],
                      },
                      <String, dynamic>{
                        'pinyin': 'other',
                        'displayName': '其他',
                        'subcategories': <dynamic>[],
                      },
                      <String, dynamic>{
                        'pinyin': 'youshengshu',
                        'displayName': '有声书',
                        'subcategories': <dynamic>[
                          <String, dynamic>{
                            'code': 'wenyi',
                            'displayValue': '文艺',
                          },
                        ],
                      },
                    ],
                  },
                ],
              }),
        },
      );
      final XimalayaSource source = xmSource(fake);

      final List<SourceCategoryGroup> groups = await source.categoryGroups();
      expect(groups.map((SourceCategoryGroup group) => group.title), <String>[
        '有声书',
        '历史',
      ]);
      expect(
        groups.first.tabs.map((SourceCategoryTab tab) => tab.title),
        <String>['全部', '文艺'],
      );
      expect(
        groups.first.tabs.map((SourceCategoryTab tab) => tab.value),
        <String>['youshengshu:', 'youshengshu:wenyi'],
      );
      expect(source.supportsCatalog, isTrue);
      expect(source.categories, <String>[
        '有声书',
        '广播剧',
        '相声评书',
        '儿童',
        '历史',
        '人文',
        '戏曲',
        '情感生活',
      ]);

      await source.categoryGroups();
      expect(
        fake.requests
            .where(
              (http.Request request) =>
                  request.url.path.contains('allCategoryInfo'),
            )
            .length,
        1,
      );
    });

    test('分类专辑映射完整字段并传递频道、子分类和分页参数', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/revision/category/queryCategoryPageAlbums': (http.Request request) {
            expect(request.url.queryParameters['category'], 'guangbojv');
            expect(request.url.queryParameters['subcategory'], 'jingdian');
            expect(request.url.queryParameters['meta'], '');
            expect(request.url.queryParameters['sort'], '0');
            expect(request.url.queryParameters['page'], '2');
            expect(request.url.queryParameters['perPage'], '30');
            return jsonResponse(<String, dynamic>{
              'ret': 200,
              'data': <String, dynamic>{
                'albums': <dynamic>[
                  <String, dynamic>{
                    'albumId': 12345,
                    'title': '广播剧专辑',
                    'coverPath': '//img.xmcdn.com/catalog.jpg',
                    'anchorName': '剧组主播',
                    'isFinished': 2,
                    'trackCount': 88,
                    'isPaid': true,
                  },
                ],
              },
            });
          },
        },
      );

      final Book book = (await xmSource(
        fake,
      ).catalog(category: 'guangbojv:jingdian', page: 2))
          .single;
      expect(book.rawId, '12345');
      expect(book.title, '广播剧专辑');
      expect(book.author, '剧组主播');
      expect(book.coverUrl, 'https://img.xmcdn.com/catalog.jpg');
      expect(book.sourceUrl, 'https://www.ximalaya.com/album/12345');
      expect(book.description, allOf(contains('已完结'), contains('88 集')));
      expect(book.extra['albumId'], '12345');
      expect(book.extra['isPaid'], isTrue);
    });

    test('分类接口 ret 非 200 时给出业务码和原因', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/revision/category/queryCategoryPageAlbums': (
            http.Request request,
          ) =>
              jsonResponse(<String, dynamic>{'ret': 500, 'msg': '目录维护中'}),
        },
      );

      await expectLater(
        xmSource(fake).catalog(),
        throwsA(
          isA<Exception>().having(
            (Exception error) => error.toString(),
            'message',
            allOf(contains('ret=500'), contains('目录维护中')),
          ),
        ),
      );
    });

    test('未登录也能搜索公开专辑', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/revision/search': (http.Request request) =>
              jsonResponse(<String, dynamic>{
                'ret': 200,
                'data': <String, dynamic>{
                  'result': <String, dynamic>{
                    'response': <String, dynamic>{
                      'docs': <dynamic>[
                        <String, dynamic>{
                          'id': 40121646,
                          'title': '三体有声书',
                          'nickname': '主播',
                          'cover_path': '//img.xmcdn.com/a.jpg',
                          'intro': '简介',
                        },
                      ],
                    },
                  },
                },
              }),
        },
      );
      final List<Book> books = await xmSource(fake).search('三体');
      expect(books.length, 1);
      expect(books.first.title, '三体有声书');
      expect(books.first.author, '主播');
      expect(books.first.rawId, '40121646');
    });

    test('未登录也能看专辑目录', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/revision/album': (http.Request request) =>
              jsonResponse(<String, dynamic>{
                'ret': 200,
                'data': <String, dynamic>{
                  'mainInfo': <String, dynamic>{
                    'albumTitle': '专辑',
                    'cover': '//img.xmcdn.com/b.jpg',
                    'shortIntro': 'intro',
                    'isPaid': true,
                  },
                  'anchorInfo': <String, dynamic>{'nickname': '主播'},
                  'tracksInfo': <String, dynamic>{
                    'trackTotalCount': 2,
                    'tracks': <dynamic>[
                      <String, dynamic>{
                        'trackId': 323320228,
                        'title': '第一集',
                        'duration': '120',
                        'isPaid': true,
                      },
                      <String, dynamic>{
                        'trackId': 323320229,
                        'title': '第二集',
                        'duration': '60',
                        'isPaid': false,
                      },
                    ],
                  },
                },
              }),
        },
      );
      final Book detail = await xmSource(fake).detail(
        Book.create(sourceId: 'ximalaya', rawId: '40121646', title: 'x'),
      );
      expect(detail.chapters.length, 2);
      expect(detail.chapters.first.id, '323320228');
      expect(detail.chapters.first.duration, const Duration(seconds: 120));
      expect(detail.chapters.first.extra['isPaid'], isTrue);
      expect(detail.author, '主播');
    });

    test('免费音频不需要登录：直接取 play_path_64', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/tracks/': (http.Request request) => jsonResponse(xmFreeTrack()),
        },
      );
      final Playable playable = await xmSource(fake).resolve(
        Book.create(sourceId: 'ximalaya', rawId: '57161773', title: 'x'),
        const Chapter(id: '503082462', title: '第1集'),
      );
      expect(playable.kind, PlayableKind.audio);
      expect(playable.url, 'https://aod.cos.tx.xmcdn.com/free/64k.m4a');
      expect(playable.headers['Referer'], 'https://www.ximalaya.com/');
      expect(playable.headers['User-Agent'], contains('Mozilla/5.0'));
      // 免费音频不应触发需要签名的兜底接口。
      expect(fake.hasRequestTo('baseInfo'), isFalse);
    });

    test('64K 缺失时退回 32K / 原始地址', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/tracks/': (http.Request request) => jsonResponse(
                xmFreeTrack(
                  path64: null,
                  path32: 'https://aod.cos.tx.xmcdn.com/free/32k.m4a',
                ),
              ),
        },
      );
      final Playable playable = await xmSource(fake).resolve(
        Book.create(sourceId: 'ximalaya', rawId: '57161773', title: 'x'),
        const Chapter(id: '503082462', title: '第1集'),
      );
      expect(playable.url, 'https://aod.cos.tx.xmcdn.com/free/32k.m4a');
    });

    test('会员内容未登录：抛登录请求，文案说明是会员 / 付费', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/tracks/': (http.Request request) => jsonResponse(xmPaidTrack()),
        },
      );
      await expectLater(
        xmSource(fake).resolve(
          Book.create(sourceId: 'ximalaya', rawId: '40121646', title: 'x'),
          const Chapter(id: '325617128', title: '第1集'),
        ),
        throwsA(
          isA<LoginRequiredException>()
              .having(
                (LoginRequiredException e) => e.sourceId,
                'sourceId',
                'ximalaya',
              )
              .having(
                (LoginRequiredException e) => e.message,
                'message',
                allOf(contains('会员'), contains('登录')),
              ),
        ),
      );
      expect(fake.hasRequestTo('baseInfo'), isFalse);
    });

    test('登录后走签名接口，AES 密文地址能解出可播放 URL', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/tracks/': (http.Request request) => jsonResponse(xmPaidTrack()),
          '/mobile-playpage/track/v3/baseInfo/': (http.Request request) {
            expect(request.headers['xm-sign'], 'bid&&sid');
            expect(request.headers['Cookie'], contains('1&_token='));
            expect(request.url.queryParameters['trackId'], '325617128');
            return jsonResponse(<String, dynamic>{
              'trackInfo': <String, dynamic>{
                'trackId': 325617128,
                'isAuthorized': true,
                'playUrlList': <dynamic>[
                  <String, dynamic>{'type': 'M4A_64', 'url': _aesSampleCipher},
                ],
              },
            });
          },
        },
      );
      final Playable playable = await xmSource(
        fake,
        cookies: '1&_token=42%26token',
        sign: 'bid&&sid',
      ).resolve(
        Book.create(sourceId: 'ximalaya', rawId: '40121646', title: 'x'),
        const Chapter(id: '325617128', title: '第1集'),
      );
      expect(playable.url, _aesSamplePlain);
      expect(playable.headers['Referer'], 'https://www.ximalaya.com/');
    });

    test('加密地址换一种长度（多分组 + 不同填充）同样解得出来', () async {
      const String plain =
          'https://aod.cos.tx.xmcdn.com/storages/test/sample-64k.m4a';
      const String cipher =
          'snKr7BtRMlJ2LdDBVGL5UQ0MjkyNg0BcfOvjy0jXWQZw0uZ3vF8VOSjtcyZD67s62'
          'Y8yF7uPTR9m5SA0Kz7puQ';
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/tracks/': (http.Request request) => jsonResponse(xmPaidTrack()),
          '/mobile-playpage/track/v3/baseInfo/': (http.Request request) =>
              jsonResponse(<String, dynamic>{
                'trackInfo': <String, dynamic>{
                  'playUrlList': <dynamic>[
                    <String, dynamic>{'type': 'M4A_64', 'url': cipher},
                  ],
                },
              }),
        },
      );
      final Playable playable = await xmSource(
        fake,
        cookies: '1&_token=42%26token',
        sign: 'bid&&sid',
      ).resolve(
        Book.create(sourceId: 'ximalaya', rawId: '40121646', title: 'x'),
        const Chapter(id: '325617128', title: '第1集'),
      );
      expect(playable.url, plain);
    });

    test('签名失效（ret=1001）抛登录请求', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/tracks/': (http.Request request) => jsonResponse(xmPaidTrack()),
          '/mobile-playpage/track/v3/baseInfo/': (http.Request request) =>
              jsonResponse(<String, dynamic>{
                'ret': 1001,
                'msg': '系统繁忙，请稍后再试!',
              }),
        },
      );
      await expectLater(
        xmSource(
          fake,
          cookies: '1&_token=42%26token',
          sign: 'expired&&sign',
        ).resolve(
          Book.create(sourceId: 'ximalaya', rawId: '40121646', title: 'x'),
          const Chapter(id: '325617128', title: '第1集'),
        ),
        throwsA(
          isA<LoginRequiredException>().having(
            (LoginRequiredException e) => e.message,
            'message',
            allOf(contains('签名'), contains('重新登录')),
          ),
        ),
      );
    });

    test('接口说未登录（ret=50）也抛登录请求', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/tracks/': (http.Request request) => jsonResponse(xmPaidTrack()),
          '/mobile-playpage/track/v3/baseInfo/': (http.Request request) =>
              jsonResponse(<String, dynamic>{'ret': 50, 'msg': '未登陆'}),
        },
      );
      await expectLater(
        xmSource(
          fake,
          cookies: '1&_token=42%26token',
          sign: 'bid&&sid',
        ).resolve(
          Book.create(sourceId: 'ximalaya', rawId: '40121646', title: 'x'),
          const Chapter(id: '325617128', title: '第1集'),
        ),
        throwsA(isA<LoginRequiredException>()),
      );
    });

    test('已登录但没有这一集的权限：给可读提示，不伪造会员状态', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/tracks/': (http.Request request) => jsonResponse(xmPaidTrack()),
          '/mobile-playpage/track/v3/baseInfo/': (http.Request request) =>
              jsonResponse(<String, dynamic>{
                'trackInfo': <String, dynamic>{
                  'isAuthorized': false,
                  'playUrlList': <dynamic>[],
                },
              }),
        },
      );
      await expectLater(
        xmSource(
          fake,
          cookies: '1&_token=42%26token',
          sign: 'bid&&sid',
        ).resolve(
          Book.create(sourceId: 'ximalaya', rawId: '40121646', title: 'x'),
          const Chapter(id: '325617128', title: '第1集'),
        ),
        throwsA(
          isA<Exception>().having(
            (Exception e) => e.toString(),
            'message',
            allOf(contains('会员'), contains('权限')),
          ),
        ),
      );
    });

    test('缺 trackId 时给可读错误', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/tracks/': (http.Request request) =>
              jsonResponse(<String, dynamic>{'id': 1}),
        },
      );
      await expectLater(
        xmSource(fake).resolve(
          Book.create(sourceId: 'ximalaya', rawId: '40121646', title: 'x'),
          const Chapter(id: '', title: '第1集'),
        ),
        throwsA(
          isA<Exception>().having(
            (Exception e) => e.toString(),
            'message',
            contains('trackId'),
          ),
        ),
      );
    });

    test('音轨接口报错时给可读错误（带 trackId 与原因）', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/tracks/': (http.Request request) => jsonResponse(<String, dynamic>{
                'res': false,
                'msg': 'Future.filter predicate is not satisfied',
              }, status: 400),
        },
      );
      await expectLater(
        xmSource(fake).resolve(
          Book.create(sourceId: 'ximalaya', rawId: '40121646', title: 'x'),
          const Chapter(id: '999', title: '第1集'),
        ),
        throwsA(
          isA<Exception>().having(
            (Exception e) => e.toString(),
            'message',
            allOf(contains('999'), contains('读取失败')),
          ),
        ),
      );
    });

    test('非 JSON 响应不会抛出解析异常栈', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/tracks/': (http.Request request) => http.Response(
                '<html>blocked</html>',
                200,
                headers: <String, String>{
                  'content-type': 'text/html; charset=utf-8',
                },
              ),
        },
      );
      await expectLater(
        xmSource(fake).resolve(
          Book.create(sourceId: 'ximalaya', rawId: '40121646', title: 'x'),
          const Chapter(id: '503082462', title: '第1集'),
        ),
        throwsA(
          isA<Exception>().having(
            (Exception e) => e.toString(),
            'message',
            contains('无法解析'),
          ),
        ),
      );
    });

    test('专辑接口要求登录时抛登录请求', () async {
      final FakeHttp fake = FakeHttp(
        <String, http.Response Function(http.Request)>{
          '/revision/album': (http.Request request) => jsonResponse(
                <String, dynamic>{
                  'ret': 401,
                  'msg': '用户未登录',
                  'isNeedLogin': true
                },
              ),
        },
      );
      await expectLater(
        xmSource(fake).detail(
          Book.create(sourceId: 'ximalaya', rawId: '40121646', title: 'x'),
        ),
        throwsA(isA<LoginRequiredException>()),
      );
    });

    test('老版替换表解密模块对无效输入安全', () {
      expect(decryptPlayUrl(''), '');
      expect(decryptPlayUrl('not-base64'), isA<String>());
    });
  });
}
