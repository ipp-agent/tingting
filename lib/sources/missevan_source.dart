import '../models.dart';
import '../services/http_client.dart';
import '../services/text_utils.dart';
import 'source.dart';

/// 猫耳FM（Missevan）数据源。
///
/// 使用站点公开的 `dramaapi` JSON 接口做搜索与分集目录；
/// 播放时调用 `sound/getsound`，免费音轨返回公开 HLS 地址（带时效签名），
/// 付费音轨只返回官方页面，不做任何绕过。
class MissevanSource extends ContentSource {
  MissevanSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  final AppHttpClient _http;

  static const String _site = 'https://www.missevan.com';

  Map<String, String> get _headers => <String, String>{'Referer': '$_site/'};

  @override
  String get id => 'missevan';

  @override
  String get name => '猫耳FM';

  @override
  String get description => '广播剧/有声书公开搜索与分集目录，免费音轨可直接播放。';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => const <String>[
    '广播剧',
    '有声书',
    '相声',
    '评书',
    '儿童故事',
  ];

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final kw = keyword.trim();
    if (kw.isEmpty) return <Book>[];
    final json = await _http.getJson(
      Uri.parse(
        '$_site/dramaapi/search?s=${Uri.encodeQueryComponent(kw)}&page=$page',
      ),
      extraHeaders: _headers,
    );
    final info = json['info'];
    final datas = info is Map ? info['Datas'] : null;
    if (datas is! List) return <Book>[];
    return datas
        .whereType<Map<String, dynamic>>()
        .map((Map<String, dynamic> item) => _bookFromItem(item))
        .where((Book book) => book.rawId.isNotEmpty && book.title.isNotEmpty)
        .toList();
  }

  Book _bookFromItem(Map<String, dynamic> item) {
    final rawId = '${item['id'] ?? ''}';
    final typeName = '${item['type_name'] ?? ''}';
    final catalogName = '${item['catalog_name'] ?? ''}';
    final episodes = item['episodes'];
    final count = item['catalog'] ?? (episodes is List ? episodes.length : '');
    final payType = item['pay_type'];
    final price = item['price'];
    final desc = StringBuffer(TextUtils.stripHtml('${item['abstract'] ?? ''}'));
    if ('$count'.isNotEmpty) {
      if (desc.length > 0) desc.write('\n');
      desc.write('共 $count 集');
    }
    if (typeName.isNotEmpty) {
      if (desc.length > 0) desc.write('  ');
      desc.write('[$typeName]');
    }
    if (payType == 1 || payType == '1') {
      desc.write('  [付费${'$price'.isEmpty ? '' : ' $price'}]');
    }
    return Book.create(
      sourceId: id,
      rawId: rawId,
      title: '${item['name'] ?? ''}',
      author: typeName,
      coverUrl: TextUtils.fixUrl('${item['cover'] ?? ''}'),
      description: desc.toString(),
      sourceUrl: '$_site/mdrama/$rawId',
      category: catalogName.isEmpty ? typeName : catalogName,
      extra: <String, dynamic>{
        'payType': payType,
        'price': price,
        'catalog': count,
      },
    );
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) {
    final keyword = category.trim().isEmpty ? '广播剧' : category.trim();
    return search(keyword, page: page);
  }

  @override
  Future<Book> detail(Book book) async {
    if (book.chapters.isNotEmpty) return book;
    final json = await _http.getJson(
      Uri.parse('$_site/dramaapi/getdrama?drama_id=${book.rawId}'),
      extraHeaders: _headers,
    );
    final info = json['info'];
    if (info is! Map) return book;

    final chapters = <Chapter>[];
    final episodes = info['episodes'];
    if (episodes is Map) {
      for (final key in const <String>['episode', 'music', 'ft']) {
        final list = episodes[key];
        if (list is! List) continue;
        for (final raw in list.whereType<Map<String, dynamic>>()) {
          final soundId = '${raw['sound_id'] ?? ''}';
          if (soundId.isEmpty) continue;
          final durationMs = int.tryParse('${raw['duration'] ?? ''}') ?? 0;
          final needPay =
              raw['need_pay'] == 1 || raw['vip'] == 1 || raw['pay_type'] == 1;
          final title = '${raw['name'] ?? ''}';
          chapters.add(
            Chapter(
              id: soundId,
              title: needPay && title.isNotEmpty ? '$title [付费]' : title,
              url: '$_site/sound/$soundId',
              duration: durationMs > 0
                  ? Duration(milliseconds: durationMs)
                  : null,
              extra: <String, dynamic>{
                'soundId': soundId,
                'episodeId': raw['id'],
                'needPay': needPay,
              },
            ),
          );
        }
      }
    }

    final drama = info['drama'];
    String title = book.title;
    String cover = book.coverUrl;
    String description = book.description;
    if (drama is Map) {
      final name = '${drama['name'] ?? ''}';
      if (name.isNotEmpty) title = name;
      final dramaCover = '${drama['cover'] ?? ''}';
      if (dramaCover.isNotEmpty) cover = TextUtils.fixUrl(dramaCover);
      final intro = '${drama['abstract'] ?? ''}';
      if (intro.isNotEmpty) description = TextUtils.stripHtml(intro);
    }

    return book.copyWith(
      title: title,
      coverUrl: cover,
      description: description,
      chapters: chapters,
    );
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final soundId = '${chapter.extra['soundId'] ?? chapter.id}';
    final pageUrl = '$_site/sound/$soundId';
    try {
      final json = await _http.getJson(
        Uri.parse('$_site/sound/getsound?soundid=$soundId'),
        extraHeaders: _headers,
      );
      final info = json['info'];
      final sound = info is Map ? info['sound'] : null;
      if (sound is Map) {
        final payType = sound['pay_type'];
        final url = '${sound['soundurl_128'] ?? sound['soundurl'] ?? ''}';
        final free = payType == 0 || payType == '0';
        if (url.isNotEmpty && free) {
          return Playable(
            kind: PlayableKind.audio,
            url: url,
            mimeType: 'application/vnd.apple.mpegurl',
            headers: <String, String>{
              'Referer': '$_site/',
              'User-Agent': AppHttpClient.userAgent,
            },
          );
        }
      }
    } catch (_) {
      // 付费/失效音轨回退到官方页。
    }
    return Playable(kind: PlayableKind.external, url: pageUrl);
  }
}
