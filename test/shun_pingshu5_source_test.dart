import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/plugins/shun_pingshu5_source.dart';

http.Response _htmlResponse(String body) => http.Response.bytes(
  utf8.encode(body),
  200,
  headers: <String, String>{'content-type': 'text/html; charset=utf-8'},
);

void main() {
  test('单田芳评书网分类、详情和音频解析可用', () async {
    final List<Uri> requests = <Uri>[];
    final ShunPingshu5Source source = ShunPingshu5Source(
      httpClient: AppHttpClient(
        client: MockClient((http.Request request) async {
          requests.add(request.url);
          if (request.url.path == '/pbook/') {
            return _htmlResponse(
              '<div class="pop-books2"><ul><li><img src="/cover.jpg">'
              '<div class="caption"><a href="/book/1">经典评书</a>'
              '<span>书目简介</span></div></li></ul></div>',
            );
          }
          if (request.url.path == '/book/1') {
            return _htmlResponse(
              '<div class="book-list"><ul><li>'
              '<a href="/play/1">第一回</a></li></ul></div>',
            );
          }
          if (request.url.path == '/play/1') {
            return _htmlResponse(
              '<audio><source src="//media.example/episode.mp3"></audio>',
            );
          }
          throw StateError('Unexpected URL: ${request.url}');
        }),
      ),
    );

    final List<Book> books = await source.catalog(category: '单田芳');
    expect(books.single.title, '经典评书');
    expect(books.single.coverUrl, 'http://www.pingshu5.net/cover.jpg');
    expect(books.single.description, '书目简介');

    final Book detail = await source.detail(books.single);
    expect(detail.chapters.single.title, '第一回');
    final Playable playable = await source.resolve(
      detail,
      detail.chapters.single,
    );
    expect(playable.url, 'http://media.example/episode.mp3');
    expect(requests, hasLength(3));
  });
}
