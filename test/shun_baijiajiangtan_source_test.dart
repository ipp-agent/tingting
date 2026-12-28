import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/plugins/shun_baijiajiangtan_source.dart';

http.Response _json(Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  200,
  headers: <String, String>{'content-type': 'application/json; charset=utf-8'},
);

void main() {
  test('百家讲坛按年份列出节目并播放央视 HLS 音轨', () async {
    final List<Uri> requests = <Uri>[];
    final ShunBaijiajiangtanSource source = ShunBaijiajiangtanSource(
      httpClient: AppHttpClient(
        client: MockClient((http.Request request) async {
          requests.add(request.url);
          if (request.url.host == 'api.cntv.cn') {
            expect(request.url.queryParameters['d'], '2020');
            return _json(<String, dynamic>{
              'data': <String, dynamic>{
                'list': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'guid': 'abcdef1234',
                    'title': '百家讲坛 测试节目',
                    'length': '00:45:00',
                    'time': '2020-03-15 10:00:00',
                    'image': 'https://img.example/show.jpg',
                    'brief': '节目简介',
                  },
                ],
              },
            });
          }
          if (request.url.host == 'vdn.apps.cntv.cn') {
            return _json(<String, dynamic>{
              'hls_url': 'https://media.example/show.m3u8',
            });
          }
          throw StateError('Unexpected URL: ${request.url}');
        }),
      ),
    );

    final Book book = (await source.catalog(category: '2020')).single;
    expect(book.title, '百家讲坛 测试节目');
    final Book detail = await source.detail(book);
    expect(detail.chapters.single.url, contains('guid=abcdef1234'));
    final Playable playable = await source.resolve(
      detail,
      detail.chapters.single,
    );
    expect(playable.url, 'https://media.example/show.m3u8');
    expect(playable.mimeType, 'application/vnd.apple.mpegurl');
    expect(requests, hasLength(2));
  });
}
