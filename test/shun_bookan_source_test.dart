import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/plugins/shun_bookan_source.dart';

http.Response _json(Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  200,
  headers: <String, String>{'content-type': 'application/json; charset=utf-8'},
);

void main() {
  test('博看有声搜索、分类、全章节详情与直链播放可用', () async {
    final List<Uri> requests = <Uri>[];
    final ShunBookanSource source = ShunBookanSource(
      httpClient: AppHttpClient(
        client: MockClient((http.Request request) async {
          requests.add(request.url);
          if (request.url.host == 'es.bookan.com.cn') {
            return _json(<String, dynamic>{
              'data': <String, dynamic>{
                'list': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 'album-1',
                    'name': '搜索专辑',
                    'cover': 'https://img.example/search.jpg',
                  },
                ],
              },
            });
          }
          if (request.url.path == '/voice/book/list') {
            return _json(<String, dynamic>{
              'data': <String, dynamic>{
                'list': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 'book-2',
                    'name': '分类图书',
                    'cover': 'https://img.example/book.jpg',
                  },
                ],
              },
            });
          }
          if (request.url.path == '/voice/album/units') {
            final int page = int.parse(request.url.queryParameters['page']!);
            return _json(<String, dynamic>{
              'data': <String, dynamic>{
                'last_page': 2,
                'list': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'title': '第$page期',
                    'file': 'https://media.example/$page.mp3',
                  },
                ],
              },
            });
          }
          throw StateError('Unexpected URL: ${request.url}');
        }),
      ),
    );

    final List<Book> found = await source.search('经典');
    expect(found.map((Book book) => book.title), <String>['搜索专辑', '搜索专辑']);
    expect(found.first.sourceId, source.id);

    final List<Book> catalog = await source.catalog(category: '图书 · 经典必读');
    expect(catalog.single.title, '分类图书');

    final Book detail = await source.detail(found.first);
    expect(detail.chapters.map((Chapter chapter) => chapter.title), <String>[
      '第1期',
      '第2期',
    ]);
    final Playable playable = await source.resolve(
      detail,
      detail.chapters.last,
    );
    expect(playable.url, 'https://media.example/2.mp3');
    expect(requests, hasLength(5));
  });
}
