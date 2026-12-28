import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/plugins/shun_xinli_fm_source.dart';

http.Response _htmlResponse(String body) => http.Response.bytes(
  utf8.encode(body),
  200,
  headers: <String, String>{'content-type': 'text/html; charset=utf-8'},
);

http.Response _json(Map<String, dynamic> value) => http.Response(
  jsonEncode(value),
  200,
  headers: <String, String>{'content-type': 'application/json; charset=utf-8'},
);

void main() {
  test('心理FM 搜索、标签目录、连播详情和播放地址可用', () async {
    final ShunXinliFmSource source = ShunXinliFmSource(
      httpClient: AppHttpClient(
        client: MockClient((http.Request request) async {
          if (request.url.path == '/search' || request.url.path == '/tagshow') {
            return _htmlResponse(
              '<a href="/1" data-pk="1" class="broadcast">'
              '<img src="https://img.example/cover!80"></a>'
              '<a class="broadcast broadcast_title">节目 &amp; 标题</a>'
              '<span>主播 测试主播</span>',
            );
          }
          if (request.url.path == '/broadcast-pk-list') {
            return _json(<String, dynamic>{
              'data': <String>['2', '3'],
            });
          }
          if (request.url.path == '/broadcast') {
            final String pk = request.url.queryParameters['pk']!;
            return _json(<String, dynamic>{
              'data': <String, dynamic>{
                'id': pk,
                'title': '节目 $pk',
                'speak': '测试主播',
                'content': '节目简介',
                'cover': 'https://img.example/cover.jpg',
                'jingxuan_id': 'queue',
                'url': 'http://audio.example/$pk.mp3',
              },
            });
          }
          throw StateError('Unexpected URL: ${request.url}');
        }),
      ),
    );

    final List<Book> found = await source.search('节目');
    expect(found.single.sourceId, source.id);
    expect(found.single.rawId, '1');
    expect(found.single.author, '测试主播');
    expect(found.single.coverUrl, 'https://img.example/cover');

    final List<Book> tagged = await source.catalog(category: '睡前');
    expect(tagged.single.title, '节目 & 标题');

    final Book detail = await source.detail(found.single);
    expect(detail.chapters.map((Chapter item) => item.id), <String>[
      '1',
      '2',
      '3',
    ]);
    final Playable playable = await source.resolve(
      detail,
      detail.chapters.first,
    );
    expect(playable.url, 'https://audio.example/1.mp3');
  });
}
