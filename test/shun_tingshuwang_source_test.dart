import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/plugins/shun_tingshuwang_source.dart';

http.Response _htmlResponse(String body) => http.Response.bytes(
  utf8.encode(body),
  200,
  headers: <String, String>{'content-type': 'text/html; charset=utf-8'},
);

void main() {
  test('听书网搜索、分页目录、正序章节和直链播放可用', () async {
    final List<Uri> requests = <Uri>[];
    final ShunTingshuwangSource source = ShunTingshuwangSource(
      httpClient: AppHttpClient(
        client: MockClient((http.Request request) async {
          requests.add(request.url);
          if (request.url.path.startsWith('/so/')) {
            return _htmlResponse(
              '<ul class="m-book-list"><li><h5><a href="/book/1.html">'
              '搜索书</a></h5></li></ul>',
            );
          }
          if (request.url.path == '/book/index.html') {
            return _htmlResponse(
              '<div class="mpages"><a class="next" '
              'href="/book/index_2.html">下一页</a></div>',
            );
          }
          if (request.url.path == '/book/index_2.html') {
            return _htmlResponse(
              '<ul class="m-book-list"><li><div class="cover">'
              '<img src="/cover.jpg"></div><h5><a href="/book/1.html">'
              '目录书</a></h5><div class="author"><a>作者</a></div>'
              '<p class="intro">简介</p></li></ul>',
            );
          }
          if (request.url.path == '/book/1.html') {
            return _htmlResponse(
              '<h1 class="bookname">目录书</h1>'
              '<ul class="chapter-list-data"><li>'
              '<a href="/chapter/10.html">目录书 第十回</a></li><li>'
              '<a href="/chapter/2.html">目录书 第二回</a></li></ul>',
            );
          }
          if (request.url.path == '/chapter/2.html') {
            return _htmlResponse(
              "var videourl: 'https://media.example/episode.mp3'; "
              "var videotype: 'mp3';",
            );
          }
          throw StateError('Unexpected URL: ${request.url}');
        }),
      ),
    );

    expect((await source.search('评书')).single.title, '搜索书');
    final List<Book> page = await source.catalog(page: 2);
    expect(page.single.title, '目录书');
    expect(page.single.author, '作者');
    expect(page.single.coverUrl, 'https://m.tingshuwang.cc/cover.jpg');

    final Book detail = await source.detail(page.single);
    expect(detail.chapters.map((Chapter chapter) => chapter.title), <String>[
      '第二回',
      '第十回',
    ]);
    final Playable playable = await source.resolve(
      detail,
      detail.chapters.first,
    );
    expect(playable.url, 'https://media.example/episode.mp3');
    expect(playable.headers['Referer'], 'https://m.tingshuwang.cc/');
    expect(requests, hasLength(5));
  });
}
