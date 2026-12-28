import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/plugins/shun_cctv_news_source.dart';

http.Response _json(Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  200,
  headers: <String, String>{'content-type': 'application/json; charset=utf-8'},
);

void main() {
  test('新闻联播按日期搜索、展开节目并获取 HLS 播放地址', () async {
    final List<Uri> requests = <Uri>[];
    final ShunCctvNewsSource source = ShunCctvNewsSource(
      httpClient: AppHttpClient(
        client: MockClient((http.Request request) async {
          requests.add(request.url);
          if (request.url.host == 'api.cntv.cn') {
            return _json(<String, dynamic>{
              'data': <String, dynamic>{
                'list': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'guid': 'a1b2c3',
                    'title': '《新闻联播》 20240315 19:00',
                    'time': '2024-03-15 19:00',
                    'length': '00:30:00',
                    'image': 'https://img.example/show.jpg',
                    'brief': '新闻概要',
                  },
                  <String, dynamic>{
                    'guid': 'b2c3d4',
                    'title': '[视频]第一条新闻',
                    'time': '2024-03-15 19:05',
                    'length': '00:02:00',
                  },
                ],
              },
            });
          }
          if (request.url.host == 'vdn.apps.cntv.cn') {
            return _json(<String, dynamic>{
              'hls_url': 'https://media.example/news.m3u8',
            });
          }
          throw StateError('Unexpected URL: ${request.url}');
        }),
      ),
    );

    final Book found = (await source.search('20240315')).single;
    expect(found.title, '新闻联播 2024-03-15');
    final Book detail = await source.detail(found);
    expect(detail.description, '新闻概要');
    expect(detail.chapters.map((Chapter chapter) => chapter.title), <String>[
      '完整版',
      '第一条新闻',
    ]);

    final Playable playable = await source.resolve(
      detail,
      detail.chapters.first,
    );
    expect(playable.url, 'https://media.example/news.m3u8');
    expect(playable.mimeType, 'application/vnd.apple.mpegurl');
    expect(requests, hasLength(2));
  });
}
