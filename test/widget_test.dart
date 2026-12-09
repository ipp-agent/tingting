import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/services/wbi.dart';
import 'package:tingshu_app/sources/hongguo_source.dart';
import 'package:tingshu_app/sources/kuwo_source.dart';
import 'package:tingshu_app/sources/ximalaya_source.dart';

/// 测试用假 HTTP 客户端，返回预设响应。
class FakeClient extends http.BaseClient {
  FakeClient(this.body);
  final String body;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    return http.StreamedResponse(
      Stream<List<int>>.fromIterable(<List<int>>[utf8.encode(body)]),
      200,
      headers: <String, String>{'content-type': 'application/json'},
    );
  }
}

void main() {
  test('红果分享链接解析出剧集与分集 ID', () {
    final ids = HongguoSource.parseLink(
      'https://hongguoduanju.com/player/123456789012345/987654321098765?x=1',
    );
    expect(ids.seriesId, '123456789012345');
    expect(ids.chapterId, '987654321098765');
  });

  test('红果 schemeParams 内嵌 JSON 也能解析', () {
    final scheme = Uri.encodeQueryComponent(
      jsonEncode(<String, String>{
        'video_id': '1111222233334444',
        'vid': '5555666677778888',
      }),
    );
    final ids = HongguoSource.parseLink(
      'https://novelquickapp.com/s/abc?schemeParams=$scheme',
    );
    expect(ids.seriesId, '1111222233334444');
    expect(ids.chapterId, '5555666677778888');
  });

  test('WBI 签名添加 wts 与 32 位 w_rid', () {
    final signer = WbiSigner(
      now: () => DateTime.fromMillisecondsSinceEpoch(1700000000000),
    );
    final signed = signer.signWithKeys(
      <String, dynamic>{'foo': 'bar', 'baz': 1919810},
      'abcdef0123456789abcdef0123456789',
      'fedcba9876543210fedcba9876543210',
    );
    expect(signed['wts'], '1700000000');
    expect(signed['w_rid'], hasLength(32));
  });

  test('喜马拉雅搜索解析 docs 数组', () async {
    final sample = jsonEncode(<String, dynamic>{
      'data': <String, dynamic>{
        'result': <String, dynamic>{
          'response': <String, dynamic>{
            'docs': <dynamic>[
              <String, dynamic>{
                'id': 13396678,
                'title': '百家讲坛 易中天品三国',
                'nickname': '百家讲坛',
                'cover_path': '//imagev2.xmcdn.com/a.jpeg',
                'intro': '三国介绍',
                'tracks': 52,
                'category_title': '历史',
                'is_paid': false,
              },
            ],
          },
        },
      },
    });
    final source = XimalayaSource(httpClient: _clientWith(sample));
    final books = await source.search('三国');
    expect(books, hasLength(1));
    expect(books.first.rawId, '13396678');
    expect(books.first.coverUrl, startsWith('https://'));
    expect(books.first.sourceUrl, contains('/album/13396678'));
  });

  test('喜马拉雅详情解析章节目录', () async {
    final sample = jsonEncode(<String, dynamic>{
      'ret': 200,
      'data': <String, dynamic>{
        'mainInfo': <String, dynamic>{
          'albumTitle': '测试专辑',
          'richIntro': '简介',
          'cover': '//img/a.jpg',
        },
        'tracksInfo': <String, dynamic>{
          'tracks': <dynamic>[
            <String, dynamic>{
              'trackId': 72982155,
              'title': '第1集',
              'index': 1,
              'duration': 561,
              'isPaid': false,
            },
          ],
        },
      },
    });
    final source = XimalayaSource(httpClient: _clientWith(sample));
    final base = _ximalayaBook();
    final detailed = await source.detail(base);
    expect(detailed.chapters, hasLength(1));
    expect(detailed.chapters.first.id, '72982155');
    expect(detailed.chapters.first.url, contains('/sound/72982155'));
    expect(detailed.chapters.first.duration, const Duration(seconds: 561));
  });

  test('酷我搜索解析 album 列表', () async {
    final sample = jsonEncode(<String, dynamic>{
      'code': 200,
      'data': <String, dynamic>{
        'data': <dynamic>[
          <String, dynamic>{
            'albumId': 21711704,
            'albumName': '老郭有新番',
            'coverImg': 'http://img/a.png',
            'artistName': '郭德纲',
            'songTotal': 104,
            'vip': 0,
          },
        ],
      },
    });
    final source = KuwoSource(httpClient: _clientWith(sample));
    final books = await source.search('三国');
    expect(books, hasLength(1));
    expect(books.first.rawId, '21711704');
    expect(books.first.sourceUrl, contains('/album/21711704'));
  });
}

AppHttpClient _clientWith(String body) =>
    AppHttpClient(client: FakeClient(body));

Book _ximalayaBook() => Book.create(
      sourceId: 'ximalaya',
      rawId: '13396678',
      title: '测试专辑',
      sourceUrl: 'https://www.ximalaya.com/album/13396678',
    );

