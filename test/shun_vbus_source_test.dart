import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/plugins/shun_vbus_source.dart';

http.Response _htmlResponse(String body) => http.Response.bytes(
  utf8.encode(body),
  200,
  headers: <String, String>{'content-type': 'text/html; charset=utf-8'},
);

void main() {
  test('声音巴士分类节目可展开并解析音频地址', () async {
    final List<Uri> requests = <Uri>[];
    final ShunVbusSource source = ShunVbusSource(
      httpClient: AppHttpClient(
        client: MockClient((http.Request request) async {
          requests.add(request.url);
          if (request.url.path == '/recommend/1') {
            return _htmlResponse(
              '<ul class="program-list"><li>'
              '<h3><a href="/program/42">节目名称</a></h3>'
              '<div class="program-meta"><a>播主</a><span>更新时间</span></div>'
              '</li></ul>',
            );
          }
          if (request.url.path == '/program/42') {
            return _htmlResponse(
              '<audio><source src="/program/get-source/42"></audio>',
            );
          }
          throw StateError('Unexpected URL: ${request.url}');
        }),
      ),
    );

    final List<Book> books = await source.catalog(category: '推荐');
    expect(books.single.title, '节目名称');
    expect(books.single.author, '播主');

    final Book detail = await source.detail(books.single);
    expect(detail.chapters.single.title, '音频');
    final Playable playable = await source.resolve(
      detail,
      detail.chapters.single,
    );
    expect(playable.url, 'https://vbus.cc/program/get-source/42');
    expect(requests, hasLength(2));
  });
}
