import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/plugins/shun_diantaiwang_source.dart';

http.Response _html(String body) => http.Response(
  body,
  200,
  headers: <String, String>{'content-type': 'text/html; charset=utf-8'},
);

void main() {
  test('电台网分类、跨地区搜索和直播地址解析可用', () async {
    final List<Uri> requests = <Uri>[];
    final ShunDiantaiwangSource source = ShunDiantaiwangSource(
      httpClient: AppHttpClient(
        client: MockClient((http.Request request) async {
          requests.add(request.url);
          if (request.url.path == '/radio/station-1.html') {
            return _html(
              '<script>var vvid = "https://media.example/live.m3u8";</script>',
            );
          }
          if (request.url.path.startsWith('/')) {
            return _html(
              '<div class="content"><ul><li>'
              '<a href="/fm/station-1.html">经典广播</a>'
              '</li></ul></div>',
            );
          }
          throw StateError('Unexpected URL: ${request.url}');
        }),
        charsetDecoder: (String charset, List<int> bytes) async =>
            utf8.decode(bytes),
      ),
    );

    final List<Book> catalog = await source.catalog(category: '北京');
    expect(catalog.single.title, '经典广播');
    expect(catalog.single.category, '北京');
    final Book detail = await source.detail(catalog.single);
    expect(detail.chapters.single.title, '直播');

    final List<Book> results = await source.search('经典 广播');
    expect(results.single.title, '经典广播');
    expect(requests, hasLength(33));

    final Playable playable = await source.resolve(
      detail,
      detail.chapters.single,
    );
    expect(playable.url, 'https://media.example/live.m3u8');
    expect(playable.live, isTrue);
    expect(playable.mimeType, 'application/vnd.apple.mpegurl');
  });
}
