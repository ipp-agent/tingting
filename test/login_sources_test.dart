import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/bilibili_source.dart';
import 'package:tingshu_app/sources/ximalaya_source.dart';
import 'package:tingshu_app/sources/ximalaya_crypto.dart';

http.Response jsonResponse(Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  200,
  headers: <String, String>{'content-type': 'application/json; charset=utf-8'},
);

void main() {
  group('登录态基础', () {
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
  });

  group('哔哩哔哩源', () {
    test('搜索只取 video 结果块', () async {
      final MockClient client = MockClient((http.Request request) async {
        return jsonResponse(<String, dynamic>{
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
        });
      });
      final BilibiliSource source = BilibiliSource(
        httpClient: AppHttpClient(client: client),
      );
      final List<Book> books = await source.search('三体');
      expect(books.length, 1);
      expect(books.first.title, '【三体】有声解读');
      expect(books.first.coverUrl, 'https://i0.hdslb.com/a.jpg');
      expect(books.first.rawId, 'BV1xx411c7mD');
    });

    test('详情把分 P 展开成章节', () async {
      final MockClient client = MockClient((http.Request request) async {
        return jsonResponse(<String, dynamic>{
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
        });
      });
      final BilibiliSource source = BilibiliSource(
        httpClient: AppHttpClient(client: client),
      );
      final Book detail = await source.detail(
        Book.create(sourceId: 'bilibili', rawId: 'BV1xx411c7mD', title: 'x'),
      );
      expect(detail.chapters.length, 2);
      expect(detail.chapters.first.title, 'P1 上');
      expect(detail.chapters.last.extra['cid'], '222');
      expect(detail.author, 'UP');
    });

    test('播放只取最高码率的音频轨', () async {
      final MockClient client = MockClient((http.Request request) async {
        return jsonResponse(<String, dynamic>{
          'code': 0,
          'data': <String, dynamic>{
            'dash': <String, dynamic>{
              'audio': <dynamic>[
                <String, dynamic>{
                  'url': 'https://cdn/low.m4s',
                  'bandwidth': 65536,
                },
                <String, dynamic>{
                  'url': 'https://cdn/high.m4s',
                  'bandwidth': 131072,
                },
              ],
            },
          },
        });
      });
      final BilibiliSource source = BilibiliSource(
        httpClient: AppHttpClient(client: client),
      );
      final Playable playable = await source.resolve(
        Book.create(sourceId: 'bilibili', rawId: 'BV1xx411c7mD', title: 'x'),
        const Chapter(
          id: '111',
          title: 'P1',
          extra: <String, dynamic>{'cid': 111},
        ),
      );
      expect(playable.kind, PlayableKind.audio);
      expect(playable.url, 'https://cdn/high.m4s');
      expect(playable.headers['Referer'], 'https://www.bilibili.com/');
    });

    test('未登录读收藏夹抛登录请求', () async {
      final MockClient client = MockClient((http.Request request) async {
        return jsonResponse(<String, dynamic>{
          'code': 0,
          'data': <String, dynamic>{'isLogin': false},
        });
      });
      final BilibiliSource source = BilibiliSource(
        httpClient: AppHttpClient(client: client),
      );
      expect(() => source.catalog(), throwsA(isA<LoginRequiredException>()));
    });
  });

  group('喜马拉雅源', () {
    test('搜索解析公开专辑目录', () async {
      final MockClient client = MockClient((http.Request request) async {
        return jsonResponse(<String, dynamic>{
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
        });
      });
      final XimalayaSource source = XimalayaSource(
        httpClient: AppHttpClient(client: client),
      );
      final List<Book> books = await source.search('三体');
      expect(books.length, 1);
      expect(books.first.title, '三体有声书');
      expect(books.first.author, '主播');
    });

    test('详情展开曲目', () async {
      final MockClient client = MockClient((http.Request request) async {
        return jsonResponse(<String, dynamic>{
          'ret': 200,
          'data': <String, dynamic>{
            'mainInfo': <String, dynamic>{
              'albumTitle': '专辑',
              'cover': '//img.xmcdn.com/b.jpg',
              'shortIntro': 'intro',
            },
            'anchorInfo': <String, dynamic>{'nickname': '主播'},
            'tracksInfo': <String, dynamic>{
              'trackTotalCount': 1,
              'tracks': <dynamic>[
                <String, dynamic>{
                  'trackId': 323320228,
                  'title': '第一集',
                  'duration': '120',
                  'isPaid': false,
                },
              ],
            },
          },
        });
      });
      final XimalayaSource source = XimalayaSource(
        httpClient: AppHttpClient(client: client),
      );
      final Book detail = await source.detail(
        Book.create(sourceId: 'ximalaya', rawId: '40121646', title: 'x'),
      );
      expect(detail.chapters.length, 1);
      expect(detail.chapters.first.id, '323320228');
      expect(detail.chapters.first.duration, const Duration(seconds: 120));
    });

    test('没有网页签名时播放回环登录', () async {
      final XimalayaSource source = XimalayaSource(
        httpClient: AppHttpClient(
          client: MockClient((_) async {
            throw StateError('不该发起请求');
          }),
        ),
      );
      expect(
        () => source.resolve(
          Book.create(sourceId: 'ximalaya', rawId: '1', title: 'x'),
          const Chapter(id: '2', title: '第一集'),
        ),
        throwsA(isA<LoginRequiredException>()),
      );
    });

    test('有签名时解密播放地址', () async {
      final MockClient client = MockClient((http.Request request) async {
        expect(request.headers['xm-sign'], 'bid&&sid');
        return jsonResponse(<String, dynamic>{
          'ret': 200,
          'trackInfo': <String, dynamic>{
            'playUrlList': <dynamic>[
              <String, dynamic>{
                'type': 'M4A_64',
                'url': 'https://cdn.xmcdn.com/track.m4a',
              },
            ],
          },
        });
      });
      final XimalayaSource source =
          XimalayaSource(httpClient: AppHttpClient(client: client))..configure(
            SourceContext(
              logins: <String, SourceLogin>{
                'ximalaya': const SourceLogin(
                  cookies: 'xmst=abc',
                  headers: <String, String>{'xm-sign': 'bid&&sid'},
                ),
              },
            ),
          );
      final Playable playable = await source.resolve(
        Book.create(sourceId: 'ximalaya', rawId: '1', title: 'x'),
        const Chapter(
          id: '2',
          title: '第一集',
          extra: <String, dynamic>{'trackId': 2},
        ),
      );
      expect(playable.url, 'https://cdn.xmcdn.com/track.m4a');
    });

    test('解密模块对无效输入安全', () {
      expect(decryptPlayUrl(''), '');
      expect(decryptPlayUrl('not-base64'), isA<String>());
    });
  });
}
