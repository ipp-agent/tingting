import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/plugins/shun_tingzhongguo_source.dart';

http.Response _html(String body, {Map<String, String> headers = const {}}) =>
    http.Response(
      body,
      200,
      headers: <String, String>{
        'content-type': 'text/html; charset=utf-8',
        ...headers,
      },
    );

void main() {
  test('听中国搜索、目录、章节、会话 Cookie 与公开音频地址', () async {
    final List<http.Request> requests = <http.Request>[];
    final ShunTingZhongguoSource source = ShunTingZhongguoSource(
      httpClient: AppHttpClient(
        client: MockClient((http.Request request) async {
          requests.add(request);
          if (request.url.path == '/search.php') {
            return _html(
              '<div class="divide-y"><a href="/book/123.html">'
              '<img src="/cover.jpg"><h3>搜索书</h3><p>作者：作者名</p>'
              '<p>搜索简介</p></a></div>',
            );
          }
          if (request.url.path == '/') {
            return _html(
              '<div class="grid"><a href="/book/456.html">'
              '<img src="/latest.jpg"><div class="p-2"><div>新书</div>'
              '<div>演播者</div></div></a></div>',
            );
          }
          if (request.url.path == '/book/123.html') {
            return _html(
              '<h1>书名</h1><p class="leading-relaxed">作品简介</p>'
              '<div class="shadow-lg"><img src="/detail.jpg"></div>'
              '<p>作者：<span>作者名</span></p>'
              '<a id="chapter-pos-1" href="/play/123/1.html">'
              '<span>1</span><span>第一集</span></a>',
              headers: <String, String>{'set-cookie': 'sid=abc; Path=/'},
            );
          }
          if (request.url.path == '/play/123/1.html') {
            expect(request.headers['cookie'], 'sid=abc');
            return _html(
              '<script>audio : [{ url : '
              '"https://media.example/episode.mp3" }];</script>',
            );
          }
          throw StateError('Unexpected URL: ${request.url}');
        }),
      ),
    );

    final Book searchResult = (await source.search('关键词')).single;
    expect(searchResult.title, '搜索书');
    expect(searchResult.author, '作者名');
    final Book catalogResult = (await source.catalog()).single;
    expect(catalogResult.title, '新书');
    final Book imported = (await source.importLink(
      'https://m.i275.com/book/123.html',
    ))!;
    final Book detail = await source.detail(imported);
    expect(detail.chapters.single.title, '第一集');
    final Playable playable = await source.resolve(
      detail,
      detail.chapters.single,
    );
    expect(playable.url, 'https://media.example/episode.mp3');
    expect(requests, hasLength(5));
  });
}
