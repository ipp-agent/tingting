import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/plugins/shun_shuyin_fm_source.dart';

http.Response _json(Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  200,
  headers: <String, String>{'content-type': 'application/json; charset=utf-8'},
);

void main() {
  test('书音FM 搜索、导入、章节和签名播放地址可用', () async {
    final List<Uri> requests = <Uri>[];
    final ShunShuyinFmSource source = ShunShuyinFmSource(
      httpClient: AppHttpClient(
        client: MockClient((http.Request request) async {
          requests.add(request.url);
          final Map<String, String> query = request.url.queryParameters;
          if (query['act'] == 'search') {
            return _json(<String, dynamic>{
              'code': 1,
              'data': <String, dynamic>{
                'list': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'classid': '12',
                    'id': '34',
                    'title': '测试有声书',
                    'player': '测试作者',
                    'titlepic': 'https://img.example/cover.jpg',
                  },
                ],
                'totalpage': 1,
              },
            });
          }
          if (query['act'] == 'detail') {
            return _json(<String, dynamic>{
              'code': 1,
              'data': <String, dynamic>{
                'detail': <String, dynamic>{
                  'title': '测试有声书',
                  'moviesay': '简介',
                },
              },
            });
          }
          if (query['act'] == 'movielist') {
            return _json(<String, dynamic>{
              'code': 1,
              'data': <String, dynamic>{
                'totalpage': 1,
                'moielist': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': '56',
                    'title': '第一集',
                    'control': '0',
                    'level': '0',
                    'ofen': '0',
                  },
                ],
              },
            });
          }
          if (query['act'] == 'wapseries') {
            expect(query['mod'], 'movie');
            expect(query['id'], '34');
            expect(query['movieId'], '56');
            expect(int.tryParse(query['t'] ?? ''), isNotNull);
            expect(query['token'], isNotEmpty);
            return _json(<String, dynamic>{
              'code': 1,
              'data': <String, dynamic>{
                'SeriesUrl': 'https://media.example/episode.mp3',
              },
            });
          }
          throw StateError('Unexpected URL: ${request.url}');
        }),
      ),
    );

    final Book found = (await source.search('测试')).single;
    expect(found.title, '测试有声书');
    expect((await source.search(' ')), isEmpty);
    final Book imported = (await source.importLink(
      'https://m.mekui.com/album-12-34.html',
    ))!;
    expect(imported.rawId, '12-34');

    final Book detail = await source.detail(found);
    expect(detail.description, '简介');
    expect(detail.chapters.single.title, '第一集');
    expect(detail.chapters.single.extra['isFree'], isTrue);

    final Playable playable = await source.resolve(
      detail,
      detail.chapters.single,
    );
    expect(playable.url, 'https://media.example/episode.mp3');
    expect(playable.headers['Referer'], 'https://m.mekui.com/');
    expect(requests, hasLength(4));
  });
}
