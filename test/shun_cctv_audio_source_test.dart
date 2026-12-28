import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/plugins/shun_cctv_audio_source.dart';

http.Response _json(Map<String, dynamic> value) =>
    http.Response(jsonEncode(value), 200, headers: <String, String>{
      'content-type': 'application/json; charset=utf-8',
    });

void main() {
  test('央视听音搜索、目录、专辑详情和 HLS 播放串联可用', () async {
    final List<Uri> requests = <Uri>[];
    final ShunCctvAudioSource source = ShunCctvAudioSource(
      httpClient: AppHttpClient(
        client: MockClient((http.Request request) async {
          requests.add(request.url);
          if (request.url.host == 'search.cctv.com') {
            return _json(<String, dynamic>{
              'total': 1,
              'list': <Map<String, dynamic>>[
                <String, dynamic>{
                  'ALBUMID': 'album-1',
                  'PAGELINK': '//tv.cctv.cn/VIDA1.shtml?from=search',
                  'DRETITLE': '<b>专题</b>',
                  'DRECONTENT': '简介',
                  'CHANNEL': '讲座',
                },
              ],
            });
          }
          if (request.url.host == 'api.cntv.cn' &&
              request.url.path.contains('getVideoAlbumListByPageIdTvty')) {
            return _json(<String, dynamic>{
              'data': <String, dynamic>{
                'list': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 'VIDA2',
                    'title': '目录专辑',
                    'url': 'https://tv.cctv.com/VIDA2.shtml',
                  },
                ],
              },
            });
          }
          if (request.url.path.contains('getVideoAlbumInfo')) {
            return _json(<String, dynamic>{
              'data': <String, dynamic>{
                'title': '完整专辑',
                'brief': '专辑简介',
                'image': 'https://img.example/cover.jpg',
              },
            });
          }
          if (request.url.path.contains('getVideoListByAlbumIdNew')) {
            return _json(<String, dynamic>{
              'data': <String, dynamic>{
                'total': 1,
                'list': <Map<String, dynamic>>[
                  <String, dynamic>{'guid': 'a1b2c3', 'title': '第一期'},
                ],
              },
            });
          }
          if (request.url.host == 'vdn.apps.cntv.cn') {
            return _json(<String, dynamic>{
              'hls_url': 'https://media.example/episode.m3u8',
            });
          }
          throw StateError('Unexpected URL: ${request.url}');
        }),
      ),
    );

    final List<Book> found = await source.search('专题');
    expect(found.single.title, '专题');
    expect(found.single.sourceId, source.id);
    expect(found.single.sourceUrl, 'https://tv.cctv.com/VIDA1.shtml');

    final List<Book> catalog = await source.catalog();
    expect(catalog.single.title, '目录专辑');
    expect(catalog.single.sourceUrl, 'https://tv.cctv.com/VIDA2.shtml');

    final Book detail = await source.detail(found.single);
    expect(detail.title, '完整专辑');
    expect(detail.chapters.single.title, '第一期');
    final Playable playable = await source.resolve(
      detail,
      detail.chapters.single,
    );
    expect(playable.url, 'https://media.example/episode.m3u8');
    expect(playable.mimeType, 'application/vnd.apple.mpegurl');
    expect(requests, hasLength(5));
  });
}
