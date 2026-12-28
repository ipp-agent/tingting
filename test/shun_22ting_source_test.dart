import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/plugins/shun_22ting_source.dart';

void main() {
  test('一夜幻听搜索、详情和音频解析可用', () async {
    final List<Uri> requests = <Uri>[];
    final Shun22TingSource source = Shun22TingSource(
      httpClient: AppHttpClient(
        client: MockClient((http.Request request) async {
          requests.add(request.url);
          if (request.url.path == '/search.php') {
            return http.Response(
              '<ul class="row-b"><li><div class="clearfix">'
              '<section><div class="mb5"><a href="/book/1">节目册</a>'
              '<span class="f-gray">作者</span></div></section>'
              '</div></li></ul>',
              200,
            );
          }
          if (request.url.path == '/book/1') {
            return http.Response(
              '<div id="yuedu"><div class="clearfix"><li>'
              '<a href="/play/1">第一期</a></li></div></div>',
              200,
            );
          }
          if (request.url.path == '/play/1') {
            return http.Response(
              r'''<script>var now="https:\/\/media.example\/track.mp3";</script>''',
              200,
            );
          }
          throw StateError('Unexpected URL: ${request.url}');
        }),
      ),
    );

    final Book found = (await source.search('节目册')).single;
    expect(found.title, '节目册');
    expect(found.author, '作者');

    final Book detail = await source.detail(found);
    expect(detail.chapters.single.title, '第一期');
    final Playable playable = await source.resolve(
      detail,
      detail.chapters.single,
    );
    expect(playable.url, 'https://media.example/track.mp3');
    expect(requests, hasLength(3));
  });
}
