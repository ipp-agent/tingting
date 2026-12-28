import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/plugins/shun_tingyou_source.dart';

http.Response _json(Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  200,
  headers: <String, String>{'content-type': 'application/json; charset=utf-8'},
);

void main() {
  test('听友听书搜索、专辑章节和播放接口可用', () async {
    final List<http.Request> requests = <http.Request>[];
    final ShunTingyouSource source = ShunTingyouSource(
      httpClient: AppHttpClient(
        client: MockClient((http.Request request) async {
          requests.add(request);
          if (request.url.path.endsWith('/search')) {
            return _json(<String, dynamic>{
              'results': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 42,
                  'title': '专辑名称',
                  'author': '作者',
                  'cover_url': 'https://img.example/cover.jpg',
                  'intro': '专辑简介',
                },
              ],
              'has_more': false,
            });
          }
          if (request.url.path.endsWith('/album/42')) {
            return _json(<String, dynamic>{
              'id': 42,
              'title': '完整专辑名',
              'author': '作者',
              'intro': '完整简介',
              'available': true,
            });
          }
          if (request.url.path.endsWith('/chapters/42')) {
            return _json(<String, dynamic>{
              'chapters': <Map<String, dynamic>>[
                <String, dynamic>{'index': 3, 'title': '第三集'},
              ],
            });
          }
          if (request.url.path.endsWith('/play')) {
            expect(jsonDecode(request.body), <String, dynamic>{
              'album_id': '42',
              'chapter_idx': 3,
            });
            return _json(<String, dynamic>{
              'play_url': 'https://media.example/episode.mp3',
            });
          }
          throw StateError('Unexpected URL: ${request.url}');
        }),
      ),
    );

    final Book found = (await source.search('关键词')).single;
    expect(found.title, '专辑名称');
    expect(found.sourceUrl, 'https://tingyou.fm/listening/album/42');
    final Book detail = await source.detail(found);
    expect(detail.title, '完整专辑名');
    expect(detail.chapters.single.title, '第三集');

    final Playable playable = await source.resolve(
      detail,
      detail.chapters.single,
    );
    expect(playable.url, 'https://media.example/episode.mp3');
    expect(requests, hasLength(4));
    expect(
      requests.every(
        (http.Request request) =>
            request.headers['x-listening-session']?.isNotEmpty ?? false,
      ),
      isTrue,
    );
  });
}
