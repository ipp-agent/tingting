import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/plugins/shun_lrts_source.dart';

http.Response _json(Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  200,
  headers: <String, String>{'content-type': 'application/json; charset=utf-8'},
);

void main() {
  test('懒人听书搜索、导入、免费章节播放与付费章节限制', () async {
    final List<Uri> requests = <Uri>[];
    final ShunLrtsSource source = ShunLrtsSource(
      httpClient: AppHttpClient(
        client: MockClient((http.Request request) async {
          requests.add(request.url);
          if (request.url.path.endsWith('/ajax/search')) {
            return _json(<String, dynamic>{
              'data': <String, dynamic>{
                'bookResult': <String, dynamic>{
                  'list': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'id': '123',
                      'name': '测试有声书',
                      'author': '测试作者',
                      'cover': 'https://img.example/book.jpg',
                      'sections': 2,
                    },
                  ],
                },
              },
            });
          }
          if (request.url.path.endsWith('/ajax/getBookInfo')) {
            return _json(<String, dynamic>{
              'name': '测试有声书',
              'author': '测试作者',
              'bestCover': 'https://img.example/book_180x254.jpg',
              'extraInfos': <Map<String, String>>[
                <String, String>{'content': '作品简介'},
              ],
            });
          }
          if (request.url.path.endsWith('/ajax/getBookMenu')) {
            return _json(<String, dynamic>{
              'sections': 2,
              'list': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'track-free',
                  'section': 1,
                  'name': '免费章节',
                  'payType': 0,
                },
                <String, dynamic>{
                  'id': 'track-paid',
                  'section': 2,
                  'name': '付费章节',
                  'payType': 1,
                },
              ],
            });
          }
          if (request.url.path.endsWith('/ajax/getPlayPath')) {
            expect(request.url.queryParameters['entityId'], '123');
            expect(request.url.queryParameters['sections'], '[1]');
            return _json(<String, dynamic>{
              'list': <Map<String, String>>[
                <String, String>{
                  'path': 'https://media.example/free.mp3',
                },
              ],
            });
          }
          throw StateError('Unexpected URL: ${request.url}');
        }),
      ),
    );

    final Book found = (await source.search('测试')).single;
    expect(found.title, '测试有声书');
    final Book imported = (await source.importLink(
      'https://m.lrts.me?123',
    ))!;
    expect(imported.rawId, '123');

    final Book detail = await source.detail(found);
    expect(detail.description, '作品简介');
    expect(detail.chapters, hasLength(2));
    expect(detail.chapters.first.extra['isFree'], isTrue);
    expect(
      () => source.resolve(detail, detail.chapters.last),
      throwsA(isA<Exception>()),
    );
    final Playable playable = await source.resolve(
      detail,
      detail.chapters.first,
    );
    expect(playable.url, 'https://media.example/free.mp3');
    expect(requests, hasLength(4));
  });
}
