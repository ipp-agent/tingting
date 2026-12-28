import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/plugins/shun_netease_podcast_source.dart';

http.Response _json(Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  200,
  headers: <String, String>{'content-type': 'application/json; charset=utf-8'},
);

void main() {
  test('网易云播客公开目录、搜索、章节和音频可用', () async {
    final List<Uri> requests = <Uri>[];
    final ShunNeteasePodcastSource source = ShunNeteasePodcastSource(
      httpClient: AppHttpClient(
        client: MockClient((http.Request request) async {
          requests.add(request.url);
          if (request.url.path.endsWith('/djradio/hot')) {
            return _json(<String, dynamic>{
              'code': 200,
              'djRadios': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': '1234',
                  'name': '公开播客',
                  'picUrl': 'http://img.example/cover.png',
                  'dj': <String, dynamic>{'nickname': '播客主'},
                },
              ],
            });
          }
          if (request.url.path.endsWith('/search/get')) {
            expect(request.url.queryParameters['offset'], '30');
            return _json(<String, dynamic>{
              'code': 200,
              'result': <String, dynamic>{
                'djRadios': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': '5678',
                    'name': '搜索播客',
                  },
                ],
              },
            });
          }
          if (request.url.path.endsWith('/djradio/get')) {
            return _json(<String, dynamic>{
              'code': 200,
              'djRadio': <String, dynamic>{
                'id': '1234',
                'name': '公开播客',
                'picUrl': 'http://img.example/cover.png',
                'desc': '介绍',
                'dj': <String, dynamic>{'nickname': '播客主'},
              },
            });
          }
          if (request.url.path.endsWith('/dj/program/byradio')) {
            return _json(<String, dynamic>{
              'code': 200,
              'more': false,
              'programs': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'program-1',
                  'name': '第一期',
                  'mainSong': <String, dynamic>{'id': 567},
                  'programFeeType': 0,
                },
              ],
            });
          }
          if (request.url.path.endsWith('/song/enhance/player/url/v1')) {
            expect(request.url.queryParameters['ids'], '[567]');
            return _json(<String, dynamic>{
              'code': 200,
              'data': <Map<String, dynamic>>[
                <String, dynamic>{'url': 'http://media.example/episode.mp3'},
              ],
            });
          }
          throw StateError('Unexpected URL: ${request.url}');
        }),
      ),
    );

    final Book catalogBook = (await source.catalog(category: '有声书')).single;
    expect(catalogBook.title, '公开播客');
    final Book searchBook = (await source.search('关键词', page: 2)).single;
    expect(searchBook.title, '搜索播客');
    final Book imported = (await source.importLink(
      'https://music.163.com/djradio?id=1234',
    ))!;
    expect(imported.rawId, '1234');

    final Book detail = await source.detail(catalogBook);
    expect(detail.chapters.single.extra['isFree'], isTrue);
    final Playable playable = await source.resolve(
      detail,
      detail.chapters.single,
    );
    expect(playable.url, 'https://media.example/episode.mp3');
    expect(requests, hasLength(5));
  });
}
