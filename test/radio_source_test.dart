import 'package:flutter_test/flutter_test.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/sources/radio_source.dart';

/// 用 radio-browser 的真实字段样本验证电台解析。
void main() {
  const Map<String, dynamic> cnr = <String, dynamic>{
    'stationuuid': '961d1a8e-4d0b-11e8-8f5f-52543be04c81',
    'name': 'CNR-1 中国之声',
    'url': 'https://lhttp.qtfm.cn/live/15318317/64k.mp3',
    'url_resolved': 'https://lhttp.qtfm.cn/live/15318317/64k.mp3',
    'favicon': 'https://pic.qtfm.cn/sso/48/1678171152584',
    'tags': 'news,information',
    'codec': 'MP3',
    'bitrate': 64,
    'country': 'China',
  };

  group('RadioSource.parseStation', () {
    test('解析名称、封面、直播章节', () {
      final Book? book = RadioSource.parseStation(cnr, category: '新闻');
      expect(book, isNotNull);
      expect(book!.id, 'radio:961d1a8e-4d0b-11e8-8f5f-52543be04c81');
      expect(book.title, 'CNR-1 中国之声');
      expect(book.sourceId, 'radio');
      expect(book.category, '新闻');
      expect(book.coverUrl, 'https://pic.qtfm.cn/sso/48/1678171152584');
      expect(book.extra['live'], isTrue);
      expect(book.chapters, hasLength(1));
      expect(book.chapters.single.title, '正在直播');
      expect(
        book.chapters.single.url,
        'https://lhttp.qtfm.cn/live/15318317/64k.mp3',
      );
      expect(book.description, contains('news'));
      expect(book.description, contains('64kbps'));
    });

    test('没有 url_resolved 时回退到 url', () {
      final Book? book = RadioSource.parseStation(<String, dynamic>{
        ...cnr,
        'url_resolved': '',
      }, category: '新闻');
      expect(book, isNotNull);
      expect(book!.chapters.single.url, cnr['url']);
    });

    test('缺少 uuid 或流地址不合法时跳过', () {
      expect(
        RadioSource.parseStation(<String, dynamic>{
          ...cnr,
          'stationuuid': '',
        }, category: '新闻'),
        isNull,
      );
      expect(
        RadioSource.parseStation(<String, dynamic>{
          ...cnr,
          'url_resolved': 'javascript:void(0)',
          'url': '',
        }, category: '新闻'),
        isNull,
      );
    });

    test('HTML 实体在名称里会被解码', () {
      final Book? book = RadioSource.parseStation(<String, dynamic>{
        ...cnr,
        'name': 'Music &amp; Talk',
      }, category: '音乐');
      expect(book!.title, 'Music & Talk');
    });
  });

  test('resolve 返回直播 Playable', () async {
    final Book book = RadioSource.parseStation(cnr, category: '新闻')!;
    final Playable playable = await RadioSource().resolve(
      book,
      book.chapters.single,
    );
    expect(playable.kind, PlayableKind.audio);
    expect(playable.live, isTrue);
    expect(playable.url, 'https://lhttp.qtfm.cn/live/15318317/64k.mp3');
    expect(playable.mimeType, 'audio/mpeg');
  });

  test('Playable 的 live 标记能序列化', () {
    const Playable live = Playable(
      kind: PlayableKind.audio,
      url: 'https://example.com/live.mp3',
      live: true,
    );
    final Playable restored = Playable.fromJson(live.toJson());
    expect(restored.live, isTrue);
    expect(restored.url, live.url);
  });

  test('分类与静态目录对得上', () {
    expect(RadioSource.siteCategories.keys.first, '全部');
    expect(RadioSource.siteCategories['新闻'], 'news');
    expect(RadioSource.siteCategories['音乐'], 'music');
  });
}
