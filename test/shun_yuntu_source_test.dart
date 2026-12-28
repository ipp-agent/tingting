import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/plugins/shun_yuntu_source.dart';

http.Response _json(Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  200,
  headers: <String, String>{'content-type': 'application/json; charset=utf-8'},
);

void main() {
  test('云图有声搜索、分类、分页章节和直链播放可用', () async {
    final List<Uri> requests = <Uri>[];
    final ShunYuntuSource source = ShunYuntuSource(
      httpClient: AppHttpClient(
        client: MockClient((http.Request request) async {
          requests.add(request.url);
          if (request.url.path.contains('/search/')) {
            return _json(<String, dynamic>{
              'data': <String, dynamic>{
                'list': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'bookId': 'book-1',
                    'bookName': '搜索书',
                    'authorName': '作者',
                    'audioUrl': '',
                    'cover': 'https://img.example/cover.jpg',
                  },
                ],
              },
            });
          }
          if (request.url.path.contains('/getBookListByType/')) {
            return _json(<String, dynamic>{
              'data': <String, dynamic>{
                'list': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'bookId': 'book-2',
                    'bookName': '分类书',
                    'authorName': '分类作者',
                    'cover': '',
                  },
                ],
              },
            });
          }
          if (request.url.path.contains('/getChapters/')) {
            final int page = int.parse(
              request.url.queryParameters['pageNum']!,
            );
            return _json(<String, dynamic>{
              'data': <String, dynamic>{
                'pageQuery': <String, dynamic>{
                  'totalPage': 2,
                  'list': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'name': '第$page章',
                      'audioUrl': 'https://media.example/$page.mp3',
                    },
                  ],
                },
              },
            });
          }
          throw StateError('Unexpected URL: ${request.url}');
        }),
      ),
    );

    final Book found = (await source.search('关键词')).single;
    expect(found.title, '搜索书');
    expect(found.author, '作者');

    final Book catalog = (await source.catalog(
      category: '特色 · 四史专栏',
    )).single;
    expect(catalog.title, '分类书');

    final Book detail = await source.detail(found);
    expect(detail.chapters.map((Chapter chapter) => chapter.title), <String>[
      '第1章',
      '第2章',
    ]);
    final Playable playable = await source.resolve(
      detail,
      detail.chapters.last,
    );
    expect(playable.url, 'https://media.example/2.mp3');
    expect(requests, hasLength(4));
  });
}
