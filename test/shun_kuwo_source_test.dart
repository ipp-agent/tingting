import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/plugins/shun_kuwo_source.dart';

http.Response _json(Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  200,
  headers: <String, String>{'content-type': 'application/json; charset=utf-8'},
);

void main() {
  test('酷我畅听搜索、分类、章节和签名播放地址可用', () async {
    final List<Uri> requests = <Uri>[];
    final ShunKuwoSource source = ShunKuwoSource(
      httpClient: AppHttpClient(
        client: MockClient((http.Request request) async {
          requests.add(request.url);
          if (request.url.path.endsWith('/api/search/Search')) {
            return _json(<String, dynamic>{
              'data': <String, dynamic>{
                'data': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'albumId': '123',
                    'albumName': '搜索专辑',
                    'artistName': '作者',
                    'coverImg': 'https://img.example/cover.jpg',
                  },
                ],
              },
            });
          }
          if (request.url.path.endsWith('/api/filter/albums')) {
            return _json(<String, dynamic>{
              'data': <String, dynamic>{
                'data': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'albumId': '456',
                    'albumName': '分类专辑',
                    'artistName': '分类作者',
                  },
                ],
              },
            });
          }
          if (request.url.path == '/r.s') {
            return _json(<String, dynamic>{
              'data': <String, dynamic>{
                'musiclist': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'name': '第一集',
                    'musicrid': 'MUSIC_789',
                  },
                ],
              },
            });
          }
          if (request.url.host == 'mobi.kuwo.cn') {
            return _json(<String, dynamic>{
              'data': <String, dynamic>{
                'url': 'https://media.example/episode.mp3',
              },
            });
          }
          throw StateError('Unexpected URL: ${request.url}');
        }),
      ),
    );

    final Book found = (await source.search('关键词')).single;
    expect(found.title, '搜索专辑');
    expect(found.author, '作者');

    final Book catalog = (await source.catalog(category: '小说 · 都市传说'))
        .single;
    expect(catalog.title, '分类专辑');

    final Book detail = await source.detail(found);
    expect(detail.chapters.single.url, 'kuwo:789');
    final Playable playable = await source.resolve(
      detail,
      detail.chapters.single,
    );
    expect(playable.url, 'https://media.example/episode.mp3');
    expect(requests, hasLength(4));
  });
}
