import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/cctv_source.dart';
import 'package:tingshu_app/sources/cnradio_source.dart';
import 'package:tingshu_app/sources/tingtingfm_source.dart';

/// 注入假 HTTP 客户端：不联网，字符集解码直接按 UTF-8。
AppHttpClient fakeHttp(
  Future<http.Response> Function(http.Request request) handler,
) {
  return AppHttpClient(
    client: MockClient(handler),
    charsetDecoder: (String charset, List<int> bytes) async =>
        utf8.decode(bytes),
  );
}

http.Response jsonResponse(String body, {int statusCode = 200}) {
  return http.Response.bytes(
    utf8.encode(body),
    statusCode,
    headers: <String, String>{
      'content-type': 'application/json; charset=utf-8',
    },
  );
}

http.Response htmlResponse(String body, {int statusCode = 200}) {
  return http.Response.bytes(
    utf8.encode(body),
    statusCode,
    headers: <String, String>{'content-type': 'text/html; charset=utf-8'},
  );
}

/// 央视取流接口的返回：一段脚本，里面是 JSON。
String cctvLiveBody({
  String play = '1',
  String stream = 'https://hls.example.com/audio/cctv1_2.m3u8',
  String tip = '',
}) {
  final String payload = jsonEncode(<String, dynamic>{
    'play': play,
    'tip_msg': tip,
    'hls_url': <String, dynamic>{'hls6': stream},
  });
  return "var html5VideoData = '$payload';getHtml5VideoData(html5VideoData);";
}

Map<String, dynamic> cctvGuide({
  String live = '晚间新闻',
  List<Map<String, dynamic>> programs = const <Map<String, dynamic>>[],
}) {
  return <String, dynamic>{'isLive': live, 'program': programs};
}

Map<String, dynamic> radioStation(
  String id,
  String title, {
  bool withStream = true,
}) {
  return <String, dynamic>{
    'contentId': id,
    'title': title,
    'subtitle': '正在直播：新闻进行时',
    'image': 'https://img.example.com/$id.png',
    if (withStream) 'mp3PlayUrlHigh': 'https://stream.example.com/$id.m3u8',
    if (withStream) 'playUrlLow': 'https://stream.example.com/$id-low.m3u8',
  };
}

/// 听听FM 接口统一返回 `{errno, data}`。
String fmBody(Object? data, {int errno = 0, String error = ''}) {
  return jsonEncode(<String, dynamic>{
    'errno': errno,
    'error': error,
    'data': data,
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('央视直播', () {
    test('频道列表解析：每个频道一本书，只有一集直播', () async {
      final List<Uri> requested = <Uri>[];
      final AppHttpClient client = fakeHttp((http.Request request) async {
        requested.add(request.url);
        if (request.url.host == 'api.cntv.cn') {
          return jsonResponse(
            jsonEncode(<String, dynamic>{
              'cctv1': cctvGuide(
                programs: <Map<String, dynamic>>[
                  <String, dynamic>{
                    't': '晚间新闻',
                    'st':
                        DateTime.utc(2026, 12, 28, 12).millisecondsSinceEpoch ~/
                        1000,
                    'et':
                        DateTime.utc(
                          2026,
                          12,
                          28,
                          12,
                          30,
                        ).millisecondsSinceEpoch ~/
                        1000,
                  },
                ],
              ),
            }),
          );
        }
        return jsonResponse('{}', statusCode: 404);
      });

      final CctvSource source = CctvSource(httpClient: client);
      final List<Book> books = await source.catalog();

      expect(books, hasLength(CctvSource.channels.length));
      expect(books.first.rawId, 'cctv1');
      expect(books.first.title, 'CCTV-1 综合');
      expect(source.group, '电台直播');
      expect(source.categories, contains('央视频道'));
      expect(books.first.chapters, hasLength(1));
      expect(books.first.chapters.single.title, '直播');
      expect(books.first.chapters.single.extra['live'], isTrue);
      expect(books.first.description, contains('正在播：晚间新闻'));

      final Uri guide = requested.first;
      expect(guide.queryParameters['serviceId'], 'shiyi');
      expect(guide.queryParameters['d'], matches(RegExp(r'^\d{8}$')));
      expect(guide.queryParameters['c']!.split(','), contains('cctv13'));
    });

    test('节目单取不到时仍返回频道列表，并说明节目单缺失', () async {
      final AppHttpClient client = fakeHttp(
        (http.Request request) async => jsonResponse('{}', statusCode: 404),
      );
      final CctvSource source = CctvSource(httpClient: client);
      final List<Book> books = await source.catalog();

      expect(books, hasLength(CctvSource.channels.length));
      expect(books.first.description, contains('纯音频'));
    });

    test('搜索按频道名字与编号匹配', () async {
      final AppHttpClient client = fakeHttp(
        (http.Request request) async => jsonResponse('{}'),
      );
      final CctvSource source = CctvSource(httpClient: client);

      final List<Book> byName = await source.search('新闻');
      expect(byName.map((Book b) => b.rawId), <String>['cctv13']);

      final List<Book> byCode = await source.search('cctv-5');
      expect(byCode.map((Book b) => b.rawId), contains('cctv5'));
      expect(byCode.map((Book b) => b.rawId), contains('cctv5plus'));

      expect(await source.search('  '), isEmpty);
    });

    test('resolve 取纯音频 HLS 流，并带上直播与 Referer 标记', () async {
      late http.Request liveRequest;
      final AppHttpClient client = fakeHttp((http.Request request) async {
        if (request.url.host == 'vdn.live.cntv.cn') {
          liveRequest = request;
          return htmlResponse(cctvLiveBody());
        }
        return jsonResponse('{}');
      });
      final CctvSource source = CctvSource(httpClient: client);
      final List<Book> books = await source.catalog();
      final Book book = books.first;

      final Playable playable = await source.resolve(
        book,
        book.chapters.single,
      );

      expect(playable.kind, PlayableKind.audio);
      expect(playable.live, isTrue);
      expect(playable.url, 'https://hls.example.com/audio/cctv1_2.m3u8');
      expect(playable.headers['X-Media-Type'], 'hls');
      expect(playable.headers['Referer'], CctvSource.site);
      expect(
        liveRequest.url.queryParameters['channel'],
        '${CctvSource.channelPrefix}cctv1',
      );
      expect(liveRequest.headers['Referer'], CctvSource.site);
    });

    test('版权限制时把央视的提示抛给用户', () async {
      final AppHttpClient client = fakeHttp((http.Request request) async {
        if (request.url.host == 'vdn.live.cntv.cn') {
          return htmlResponse(cctvLiveBody(play: '0', tip: '本节目暂不支持播放'));
        }
        return jsonResponse('{}');
      });
      final CctvSource source = CctvSource(httpClient: client);
      final List<Book> books = await source.catalog();

      expect(
        () => source.resolve(books.first, books.first.chapters.single),
        throwsA(predicate((Object error) => '$error'.contains('本节目暂不支持播放'))),
      );
    });

    test('取流接口返回结构变化时抛出可读异常', () async {
      final AppHttpClient client = fakeHttp((http.Request request) async {
        if (request.url.host == 'vdn.live.cntv.cn') {
          return htmlResponse('<html>forbidden</html>');
        }
        return jsonResponse('{}');
      });
      final CctvSource source = CctvSource(httpClient: client);
      final List<Book> books = await source.catalog();

      expect(
        () => source.resolve(books.first, books.first.chapters.single),
        throwsA(predicate((Object error) => '$error'.contains('无法识别的数据'))),
      );
    });

    test('detail 用节目单填简介，并保留直播章节', () async {
      final AppHttpClient client = fakeHttp((http.Request request) async {
        if (request.url.host == 'api.cntv.cn') {
          return jsonResponse(
            jsonEncode(<String, dynamic>{
              'cctv1': cctvGuide(
                programs: <Map<String, dynamic>>[
                  <String, dynamic>{
                    't': '晚间新闻',
                    'st':
                        DateTime.utc(2026, 12, 28, 12).millisecondsSinceEpoch ~/
                        1000,
                    'et':
                        DateTime.utc(
                          2026,
                          12,
                          28,
                          12,
                          30,
                        ).millisecondsSinceEpoch ~/
                        1000,
                  },
                ],
              ),
            }),
          );
        }
        return jsonResponse('{}', statusCode: 404);
      });
      final CctvSource source = CctvSource(httpClient: client);
      final List<Book> books = await source.catalog();

      final Book detailed = await source.detail(books.first);
      expect(detailed.chapters.single.extra['live'], isTrue);
      expect(detailed.description, contains('20:00'));
      expect(detailed.description, contains('晚间新闻'));
    });

    test('北京时间换算不跟随设备时区', () {
      expect(
        CctvSource.beijingDay(DateTime.utc(2026, 12, 27, 16, 30)),
        '20261228',
      );
      final int seconds =
          DateTime.utc(2026, 12, 28, 0, 5).millisecondsSinceEpoch ~/ 1000;
      expect(CctvSource.beijingHm(seconds), '08:05');
    });
  });

  group('云听电台', () {
    test('按地区取电台列表并生成直播章节', () async {
      final List<http.Request> requests = <http.Request>[];
      final AppHttpClient client = fakeHttp((http.Request request) async {
        requests.add(request);
        if (request.url.path == '/web/appBroadcast/list') {
          return jsonResponse(
            jsonEncode(<String, dynamic>{
              'code': 0,
              'message': 'SUCCESS',
              'data': <dynamic>[
                radioStation('639', '中国之声'),
                radioStation('640', '经济之声'),
              ],
            }),
          );
        }
        return jsonResponse('{"code":1,"message":"未知接口"}', statusCode: 404);
      });
      final CnRadioSource source = CnRadioSource(httpClient: client);
      final List<Book> books = await source.catalog(category: '北京');

      expect(books, hasLength(2));
      expect(books.first.rawId, '639');
      expect(books.first.category, '北京');
      expect(books.first.coverUrl, 'https://img.example.com/639.png');
      expect(books.first.chapters.single.extra['live'], isTrue);
      expect(books.first.extra['provinceCode'], 110000);
      expect(source.categories.first, '央广');

      final http.Request request = requests.single;
      expect(request.url.host, 'ytmsout.radio.cn');
      expect(request.url.queryParameters['provinceCode'], '110000');
      expect(request.url.queryParameters['categoryId'], '0');
      expect(request.headers['platformCode'], 'WEB');
      expect(request.headers['equipmentId'], '0000');
      final String timestamp = request.headers['timestamp']!;
      final String expected = md5
          .convert(
            utf8.encode(
              'categoryId=0&provinceCode=110000&timestamp=$timestamp'
              '&key=${CnRadioSource.signKey}',
            ),
          )
          .toString()
          .toUpperCase();
      expect(request.headers['sign'], expected);
    });

    test('接口业务错误与结构变化都抛可读异常', () async {
      final AppHttpClient failing = fakeHttp(
        (http.Request request) async => jsonResponse(
          jsonEncode(<String, dynamic>{'code': 1, 'message': '验签错误'}),
        ),
      );
      expect(
        () => CnRadioSource(httpClient: failing).catalog(category: '北京'),
        throwsA(predicate((Object error) => '$error'.contains('验签错误'))),
      );

      final AppHttpClient changed = fakeHttp(
        (http.Request request) async => jsonResponse(
          jsonEncode(<String, dynamic>{'code': 0, 'data': 'oops'}),
        ),
      );
      expect(
        () => CnRadioSource(httpClient: changed).catalog(category: '北京'),
        throwsA(predicate((Object error) => '$error'.contains('结构异常'))),
      );

      expect(
        () => CnRadioSource(httpClient: changed).catalog(category: '火星'),
        throwsA(predicate((Object error) => '$error'.contains('没有这个地区'))),
      );
    });

    test('resolve 现取直播地址并标记 live', () async {
      final AppHttpClient client = fakeHttp(
        (http.Request request) async => jsonResponse(
          jsonEncode(<String, dynamic>{
            'code': 0,
            'data': <dynamic>[radioStation('639', '中国之声')],
          }),
        ),
      );
      final CnRadioSource source = CnRadioSource(httpClient: client);
      final List<Book> books = await source.catalog(category: '央广');
      final Playable playable = await source.resolve(
        books.single,
        books.single.chapters.single,
      );

      expect(playable.kind, PlayableKind.audio);
      expect(playable.live, isTrue);
      expect(playable.url, 'https://stream.example.com/639.m3u8');
    });

    test('电台没有直播信号时抛异常', () async {
      final AppHttpClient client = fakeHttp(
        (http.Request request) async => jsonResponse(
          jsonEncode(<String, dynamic>{
            'code': 0,
            'data': <dynamic>[radioStation('639', '中国之声', withStream: false)],
          }),
        ),
      );
      final CnRadioSource source = CnRadioSource(httpClient: client);
      final List<Book> books = await source.catalog(category: '央广');

      expect(
        () => source.resolve(books.single, books.single.chapters.single),
        throwsA(predicate((Object error) => '$error'.contains('暂时没有直播信号'))),
      );
    });

    test('detail 拼出直播 + 已播完的回听节目', () async {
      final int now = DateTime.now().millisecondsSinceEpoch;
      final AppHttpClient client = fakeHttp((http.Request request) async {
        if (request.url.path == '/web/appBroadcast/listenbackList') {
          return jsonResponse(
            jsonEncode(<String, dynamic>{
              'code': 0,
              'data': <dynamic>[
                <String, dynamic>{'id': '639', 'broadcastName': '中国之声'},
              ],
            }),
          );
        }
        if (request.url.path == '/web/appProgram/listByDate') {
          return jsonResponse(
            jsonEncode(<String, dynamic>{
              'code': 0,
              'data': <dynamic>[
                <String, dynamic>{
                  'id': '1001',
                  'programName': '档案揭秘',
                  'startTime': now - 7200000,
                  'endTime': now - 5400000,
                  'playUrlHigh': 'https://record.example.com/a.m4a',
                  'enableStatus': 1,
                },
                <String, dynamic>{
                  'id': '1002',
                  'programName': '还没播完',
                  'startTime': now - 600000,
                  'endTime': now + 600000,
                  'playUrlHigh': 'https://record.example.com/b.m4a',
                  'enableStatus': 1,
                },
                <String, dynamic>{
                  'id': '1003',
                  'programName': '已下架',
                  'startTime': now - 7200000,
                  'endTime': now - 5400000,
                  'playUrlHigh': 'https://record.example.com/c.m4a',
                  'enableStatus': 0,
                },
                <String, dynamic>{
                  'id': '1004',
                  'programName': '没有音频',
                  'startTime': now - 7200000,
                  'endTime': now - 5400000,
                  'enableStatus': 1,
                },
              ],
            }),
          );
        }
        return jsonResponse('{"code":1,"message":"未知接口"}', statusCode: 404);
      });
      final CnRadioSource source = CnRadioSource(httpClient: client);
      final Book book = Book.create(
        sourceId: 'cnradio',
        rawId: '639',
        title: '中国之声',
        extra: <String, dynamic>{'provinceCode': 0},
      );

      final Book detailed = await source.detail(book);

      expect(detailed.chapters, hasLength(2));
      expect(detailed.chapters.first.extra['live'], isTrue);
      final Chapter replay = detailed.chapters[1];
      expect(replay.extra['live'], isFalse);
      expect(replay.url, 'https://record.example.com/a.m4a');
      expect(replay.duration, const Duration(minutes: 30));
      expect(replay.title, contains('档案揭秘'));
    });

    test('回听取不到时仍返回直播，并在简介里说明', () async {
      final AppHttpClient client = fakeHttp(
        (http.Request request) async => jsonResponse(
          jsonEncode(<String, dynamic>{'code': 1, 'message': '服务不可用'}),
        ),
      );
      final CnRadioSource source = CnRadioSource(httpClient: client);
      final Book book = Book.create(
        sourceId: 'cnradio',
        rawId: '639',
        title: '中国之声',
        description: '正在播：新闻进行时',
        extra: <String, dynamic>{'provinceCode': 0},
      );

      final Book detailed = await source.detail(book);

      expect(detailed.chapters, hasLength(1));
      expect(detailed.chapters.single.extra['live'], isTrue);
      expect(detailed.description, contains('回听节目暂时取不到'));
    });

    test('搜索在本地过滤各省电台', () async {
      final AppHttpClient client = fakeHttp((http.Request request) async {
        final String code = request.url.queryParameters['provinceCode'] ?? '';
        return jsonResponse(
          jsonEncode(<String, dynamic>{
            'code': 0,
            'data': code == '0'
                ? <dynamic>[
                    radioStation('639', '中国之声'),
                    radioStation('640', '经济之声'),
                  ]
                : <dynamic>[],
          }),
        );
      });
      final CnRadioSource source = CnRadioSource(httpClient: client);

      final List<Book> hits = await source.search('经济');
      expect(hits, hasLength(1));
      expect(hits.single.rawId, '640');
      expect(await source.search('经济', page: 2), isEmpty);
    });

    test('所有地区都取不到时搜索抛异常', () async {
      final AppHttpClient client = fakeHttp(
        (http.Request request) async => jsonResponse('{}', statusCode: 404),
      );
      final CnRadioSource source = CnRadioSource(httpClient: client);

      expect(
        () => source.search('中国之声'),
        throwsA(predicate((Object error) => '$error'.contains('云听电台目录取不到'))),
      );
    });
  });

  group('听听FM', () {
    String catalogHtml() {
      return '''
<html><body>
<div class="list">
  <div class="card">
    <img src="https://cover.example.com/program.png" alt="财经对对碰">
    <div class="card-content">
      <h3 class="card-title"><a href="https://mobile.tingtingfm.com/v3/program/eLoAny1aGm">财经对对碰</a></h3>
      <p class="card-description">财经节目简介</p>
    </div>
  </div>
  <div class="card">
    <img src="https://cover.example.com/album.png" alt="一个播客专辑">
    <div class="card-content">
      <h3 class="card-title"><a href="https://mobile.tingtingfm.com/v3/album/3zJ05kpdLN">一个播客专辑</a></h3>
      <p class="card-description">专辑简介</p>
    </div>
  </div>
</div>
</body></html>
''';
    }

    String radioProgramsBody() {
      return fmBody(<String, dynamic>{
        'info': <String, dynamic>{
          'h_radio_id': 'EOAonLJy7G',
          'name': '北京交通广播',
          'fm': 'FM103.9',
          'list_cover': 'https://cover.example.com/radio.png',
          'play_urls': <String, dynamic>{
            'hls': 'https://live.example.com/fm1039.m3u8',
            'mp3': 'https://live.example.com/fm1039.mp3',
          },
        },
        'list': <String, dynamic>{
          'today': <dynamic>[
            <String, dynamic>{
              'h_audio_id': 'A1',
              'audio_name': '20261228期：欢乐正前方',
              's_time': '00:00',
              'e_time': '01:00',
              'play_url': 'https://audio.example.com/A1.m4a',
            },
            <String, dynamic>{'h_audio_id': '', 'title': '停机检修'},
          ],
          'yesterday': <dynamic>[
            <String, dynamic>{
              'h_audio_id': 'A2',
              'audio_name': '20261227期：一路畅通',
              's_time': '06:00',
              'e_time': '07:00',
              'play_url': 'https://audio.example.com/A2.m4a',
            },
          ],
        },
      });
    }

    test('北京电台列表：每台一本书，带直播章节', () async {
      final List<http.Request> requests = <http.Request>[];
      final AppHttpClient client = fakeHttp((http.Request request) async {
        requests.add(request);
        if (request.url.path == '/recommend/index_v3_6') {
          return jsonResponse(
            fmBody(<String, dynamic>{
              'bj_radio': <dynamic>[
                <String, dynamic>{
                  'content': 'EOAonLJy7G',
                  'radio_name': '北京交通广播',
                  'program_name': '1039汽车天下',
                  'file_url': 'https://cover.example.com/radio.png',
                  'fm': 'FM103.9',
                },
              ],
            }),
          );
        }
        return jsonResponse(fmBody(null, errno: 404, error: '未知接口'));
      });
      final TingTingFmSource source = TingTingFmSource(
        httpClient: client,
        clientId: 'h5_0000000000000000000000000000000a',
      );
      final List<Book> books = await source.catalog(category: '北京电台');

      expect(books, hasLength(1));
      expect(books.single.rawId, 'radio:EOAonLJy7G');
      expect(books.single.title, '北京交通广播');
      expect(books.single.category, '北京电台');
      expect(books.single.chapters.single.extra['live'], isTrue);

      final http.Request request = requests.single;
      expect(request.method, 'POST');
      expect(request.url.queryParameters['version'], 'h5_6.6.3.4');
      expect(
        request.url.queryParameters['client'],
        'h5_0000000000000000000000000000000a',
      );
      expect(
        request.url.queryParameters['api_sign'],
        matches(RegExp(r'^[0-9a-f]{32}$')),
      );
      expect(request.headers['Referer'], '${TingTingFmSource.site}/');
    });

    test('广播节目列表解析 HTML，跳过播客专辑', () async {
      final AppHttpClient client = fakeHttp((http.Request request) async {
        if (request.url.host == 'mobile.tingtingfm.com') {
          return htmlResponse(catalogHtml());
        }
        return jsonResponse(fmBody(null, errno: 404));
      });
      final TingTingFmSource source = TingTingFmSource(httpClient: client);

      final List<Book> books = await source.catalog(category: '广播节目');

      expect(books, hasLength(1));
      expect(books.single.rawId, 'program:eLoAny1aGm');
      expect(books.single.title, '财经对对碰');
      expect(books.single.category, '广播节目');
      expect(books.single.coverUrl, 'https://cover.example.com/program.png');
      expect(books.single.description, '财经节目简介');
    });

    test('节目页结构变化时抛异常', () async {
      final AppHttpClient client = fakeHttp(
        (http.Request request) async =>
            htmlResponse('<html><body></body></html>'),
      );
      final TingTingFmSource source = TingTingFmSource(httpClient: client);

      expect(
        () => source.catalog(category: '广播节目'),
        throwsA(predicate((Object error) => '$error'.contains('页面结构变化'))),
      );
    });

    test('搜索返回电台与节目两种结果', () async {
      final AppHttpClient client = fakeHttp((http.Request request) async {
        final String type = request.url.queryParameters['type'] ?? '';
        if (request.url.path != '/search/search_row_v4') {
          return jsonResponse(fmBody(null, errno: 404));
        }
        if (type == '3') {
          return jsonResponse(
            fmBody(<String, dynamic>{
              'list': <dynamic>[
                <String, dynamic>{
                  'type': 3,
                  'data': <String, dynamic>{
                    'id': 'EOAonLJy7G',
                    'title': '北京交通广播',
                    'cover': 'https://cover.example.com/radio.png',
                    'sub_title': '1039汽车天下',
                  },
                },
              ],
            }),
          );
        }
        return jsonResponse(
          fmBody(<String, dynamic>{
            'list': <dynamic>[
              <String, dynamic>{
                'type': 4,
                'data': <String, dynamic>{
                  'id': 'GydzyrwJKA',
                  'title': '欢乐正前方·他俩能成',
                  'cover': 'https://cover.example.com/program.png',
                  'sub_title': '北京交通广播FM103.9',
                },
              },
            ],
          }),
        );
      });
      final TingTingFmSource source = TingTingFmSource(httpClient: client);

      final List<Book> books = await source.search('欢乐');

      expect(books, hasLength(2));
      expect(books.first.rawId, 'radio:EOAonLJy7G');
      expect(books.first.category, '北京电台');
      expect(books.last.rawId, 'program:GydzyrwJKA');
      expect(books.last.category, '广播节目');
      expect(await source.search('欢乐', page: 2), isEmpty);
    });

    test('搜索接口返回结构变化时抛异常', () async {
      final AppHttpClient client = fakeHttp(
        (http.Request request) async =>
            jsonResponse(fmBody(<String, dynamic>{'list': 'oops'})),
      );
      final TingTingFmSource source = TingTingFmSource(httpClient: client);

      expect(
        () => source.search('欢乐'),
        throwsA(predicate((Object error) => '$error'.contains('结构异常'))),
      );
    });

    test('接口 errno 非 0 时抛可读异常', () async {
      final AppHttpClient client = fakeHttp(
        (http.Request request) async =>
            jsonResponse(fmBody(null, errno: 10001, error: '签名错误')),
      );
      final TingTingFmSource source = TingTingFmSource(httpClient: client);

      expect(
        () => source.catalog(category: '北京电台'),
        throwsA(predicate((Object error) => '$error'.contains('签名错误'))),
      );
    });

    test('电台详情：直播在前，回听只列已有音频的节目', () async {
      final AppHttpClient client = fakeHttp(
        (http.Request request) async => jsonResponse(radioProgramsBody()),
      );
      final TingTingFmSource source = TingTingFmSource(httpClient: client);
      final Book book = Book.create(
        sourceId: 'tingtingfm',
        rawId: 'radio:EOAonLJy7G',
        title: '北京交通广播',
      );

      final Book detailed = await source.detail(book);

      expect(detailed.title, '北京交通广播');
      expect(detailed.coverUrl, 'https://cover.example.com/radio.png');
      expect(detailed.chapters, hasLength(3));
      expect(detailed.chapters.first.extra['live'], isTrue);
      expect(detailed.chapters[1].url, 'ttfm:audio:A1');
      expect(detailed.chapters[1].title, contains('00:00 欢乐正前方'));
      expect(detailed.chapters[2].url, 'ttfm:audio:A2');
      expect(detailed.chapters[2].extra['live'], isFalse);
    });

    test('节目详情：按网页节目目录生成章节', () async {
      final AppHttpClient client = fakeHttp((http.Request request) async {
        if (request.url.path == '/broadcast/get_program_v3_8') {
          return jsonResponse(
            fmBody(<String, dynamic>{
              'info': <String, dynamic>{
                'h_program_id': 'GydzyrwJKA',
                'title': '欢乐正前方·他俩能成',
                'cover': 'https://cover.example.com/program.png',
                'description': '节目简介',
                'anchor': <dynamic>['郭炜', '甘雨沛'],
                'belong_radio': '北京交通广播',
              },
            }),
          );
        }
        if (request.url.path == '/broadcast/get_program_audio_list') {
          return jsonResponse(
            fmBody(<dynamic>[
              <String, dynamic>{
                'h_audio_id': 'ndKes84m5a',
                'title': '20241017期：幸福传承',
                'duration': 3862,
                'apt': 'GGeEvUg8911n',
              },
              <String, dynamic>{
                'h_audio_id': 'PorqsNwwDd',
                'title': '20241016期：共筑爱巢',
                'duration': 3809,
                'apt': 'eYNN6u9qYeB3',
              },
            ]),
          );
        }
        return jsonResponse(fmBody(null, errno: 404));
      });
      final TingTingFmSource source = TingTingFmSource(httpClient: client);
      final Book book = Book.create(
        sourceId: 'tingtingfm',
        rawId: 'program:GydzyrwJKA',
        title: '欢乐正前方',
      );

      final Book detailed = await source.detail(book);

      expect(detailed.title, '欢乐正前方·他俩能成');
      expect(detailed.author, '郭炜 · 甘雨沛');
      expect(detailed.description, '节目简介');
      expect(detailed.chapters, hasLength(2));
      expect(detailed.chapters.first.title, '幸福传承');
      expect(detailed.chapters.first.url, 'ttfm:audio:ndKes84m5a');
    });

    test('resolve 直播返回 HLS 流并带 Referer', () async {
      final AppHttpClient client = fakeHttp(
        (http.Request request) async => jsonResponse(radioProgramsBody()),
      );
      final TingTingFmSource source = TingTingFmSource(httpClient: client);
      final Book book = Book.create(
        sourceId: 'tingtingfm',
        rawId: 'radio:EOAonLJy7G',
        title: '北京交通广播',
      );
      final Chapter live = Chapter(
        id: 'live:EOAonLJy7G',
        title: '直播',
        extra: <String, dynamic>{'live': true, 'radioId': 'EOAonLJy7G'},
      );

      final Playable playable = await source.resolve(book, live);

      expect(playable.live, isTrue);
      expect(playable.url, 'https://live.example.com/fm1039.m3u8');
      expect(playable.headers['Referer'], '${TingTingFmSource.site}/');
      expect(playable.headers['X-Media-Type'], 'hls');
    });

    test('resolve 直播没有地址时抛异常', () async {
      final AppHttpClient client = fakeHttp(
        (http.Request request) async => jsonResponse(
          fmBody(<String, dynamic>{
            'info': <String, dynamic>{
              'h_radio_id': 'EOAonLJy7G',
              'play_urls': <String, dynamic>{
                'rtmp': 'rtmp://live.example.com/fm1039',
              },
            },
            'list': <String, dynamic>{},
          }),
        ),
      );
      final TingTingFmSource source = TingTingFmSource(httpClient: client);

      expect(
        () => source.resolve(
          Book.create(
            sourceId: 'tingtingfm',
            rawId: 'radio:EOAonLJy7G',
            title: '北京交通广播',
          ),
          Chapter(
            id: 'live:EOAonLJy7G',
            title: '直播',
            extra: <String, dynamic>{'live': true, 'radioId': 'EOAonLJy7G'},
          ),
        ),
        throwsA(
          predicate((Object error) => '$error'.contains('暂未提供这个电台的直播地址')),
        ),
      );
    });

    test('resolve 回听每期现取带签名的播放地址', () async {
      final AppHttpClient client = fakeHttp((http.Request request) async {
        if (request.url.path == '/albumaudio/play_audio') {
          return jsonResponse(
            fmBody(<String, dynamic>{
              'info': <String, dynamic>{
                'is_free': 1,
                'is_buy': 0,
                'h_radio_id': 'EOAonLJy7G',
              },
              'list': <dynamic>[
                <String, dynamic>{
                  'h_audio_id': 'A1',
                  'play_url': 'https://audio.example.com/A1.m4a?auth_key=1',
                },
              ],
            }),
          );
        }
        return jsonResponse(fmBody(null, errno: 404));
      });
      final TingTingFmSource source = TingTingFmSource(httpClient: client);
      final Chapter chapter = Chapter(
        id: 'audio:A1',
        title: '回听',
        extra: <String, dynamic>{'live': false, 'audioId': 'A1'},
      );

      final Playable playable = await source.resolve(
        Book.create(
          sourceId: 'tingtingfm',
          rawId: 'radio:EOAonLJy7G',
          title: '北京交通广播',
        ),
        chapter,
      );

      expect(playable.live, isFalse);
      expect(playable.url, 'https://audio.example.com/A1.m4a?auth_key=1');
      expect(playable.headers['Referer'], '${TingTingFmSource.site}/');
    });

    test('付费回听给出可读提示', () async {
      final AppHttpClient client = fakeHttp(
        (http.Request request) async => jsonResponse(
          fmBody(<String, dynamic>{
            'info': <String, dynamic>{'is_free': 0, 'is_buy': 0},
            'list': <dynamic>[],
          }),
        ),
      );
      final TingTingFmSource source = TingTingFmSource(httpClient: client);

      expect(
        () => source.resolve(
          Book.create(
            sourceId: 'tingtingfm',
            rawId: 'radio:EOAonLJy7G',
            title: '北京交通广播',
          ),
          Chapter(
            id: 'audio:A1',
            title: '回听',
            extra: <String, dynamic>{'live': false, 'audioId': 'A1'},
          ),
        ),
        throwsA(predicate((Object error) => '$error'.contains('购买'))),
      );
    });
  });
}
