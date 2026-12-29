import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;
import 'package:http/http.dart' as http;

import '../models.dart';
import '../services/http_client.dart';
import 'source.dart';

/// 听听FM（北京广播电视台）：电台直播、网页节目单回听、节目历史回听。
///
/// 接口来自 mobile.tingtingfm.com 的公开 H5 页面，不需要登录；
/// 不包含付费专辑与主播直播。
class TingTingFmSource extends ContentSource {
  TingTingFmSource({AppHttpClient? httpClient, String? clientId})
    : _http = httpClient ?? AppHttpClient(),
      _clientId = clientId ?? _newClientId();

  final AppHttpClient _http;
  final String _clientId;

  /// 网页 H5 站点，同时用作音频请求的 Referer。
  static const String site = 'https://mobile.tingtingfm.com';

  /// 公开 H5 接口域名。
  static const String api = 'https://api-v3.tingtingfm.com';

  /// H5 页面里写死的接口版本号。
  static const String apiVersion = 'h5_6.6.3.4';

  /// H5 页面里公开的接口签名密钥（页面上以字符码混淆存储，这里是等价的明文值）。
  static const String signKey = '1Ftjv0bfpVmqbE38';

  static const String radioCategory = '北京电台';
  static const String programCategory = '广播节目';

  static String _newClientId() {
    final Random random = Random();
    final StringBuffer buffer = StringBuffer('h5_');
    for (int index = 0; index < 32; index++) {
      buffer.write(random.nextInt(16).toRadixString(16));
    }
    return buffer.toString();
  }

  @override
  String get id => 'tingtingfm';

  @override
  String get name => '听听FM';

  @override
  double get rating => 4.0;

  @override
  String get description =>
      '北京广播电台直播与节目回听。电台页列出今天、昨天已有音频的节目，单个节目只列最新一页（约 20 期）。';

  @override
  String get group => '电台直播';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => const <String>[radioCategory, programCategory];

  static String _text(Object? value) => value == null ? '' : '$value'.trim();

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse('$value') ?? 0;
  }

  /// 与网页一致：先按组件编码，再把 `!'()*` 也转义，保证签名用的字符串一致。
  static String _encode(String value) {
    return Uri.encodeComponent(value).replaceAllMapped(
      RegExp(r"[!'()*]"),
      (Match match) =>
          '%${match.group(0)!.codeUnitAt(0).toRadixString(16).toUpperCase()}',
    );
  }

  /// 接口调用：参数按名字排序后拼 `_` 与公开密钥做 MD5（小写），作为 `api_sign`。
  Future<dynamic> _call(String path, Map<String, String> params) async {
    final Map<String, String> data = <String, String>{
      'version': apiVersion,
      'client': _clientId,
      ...params,
    };
    final List<String> pairs = data.entries
        .map(
          (MapEntry<String, String> entry) =>
              '${entry.key}=${_encode(entry.value)}',
        )
        .toList();
    pairs.sort();
    final String sign = md5
        .convert(utf8.encode('${pairs.join('&')}_$signKey'))
        .toString()
        .toLowerCase();
    final Uri uri = Uri.parse('$api$path?${pairs.join('&')}&api_sign=$sign');
    final http.Response response = await _http.request(
      'POST',
      uri,
      extraHeaders: <String, String>{'Referer': '$site/', 'Origin': site},
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('听听FM 接口返回 HTTP ${response.statusCode}');
    }
    final String body = await _http.decodeBody(
      response.bodyBytes,
      contentType: response.headers['content-type'],
    );
    final dynamic decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw Exception('听听FM 返回了无法识别的数据');
    }
    if (decoded is! Map<String, dynamic> || decoded['errno'] == null) {
      throw Exception('听听FM 返回了无法识别的数据');
    }
    final int errno = _asInt(decoded['errno']);
    if (errno != 0) {
      final String message = _text(decoded['error']);
      throw Exception('听听FM：${message.isEmpty ? '接口错误 $errno' : message}');
    }
    return decoded['data'];
  }

  static String _beijingDay(DateTime time) {
    final DateTime beijing = time.toUtc().add(const Duration(hours: 8));
    String two(int value) => value.toString().padLeft(2, '0');
    return '${beijing.year}-${two(beijing.month)}-${two(beijing.day)}';
  }

  Chapter _liveChapter(String radioId) => Chapter(
    id: 'live:$radioId',
    title: '直播',
    url: 'ttfm:live:$radioId',
    extra: <String, dynamic>{'live': true, 'radioId': radioId},
  );

  Chapter _audioChapter(Map<dynamic, dynamic> item, {String day = ''}) {
    final String audioId = _text(item['h_audio_id']);
    String title = _text(item['audio_name']);
    if (title.isEmpty) title = _text(item['title']);
    title = title.replaceFirst(RegExp(r'^\d{8}期[：:]?\s*'), '');
    final String startTime = _text(item['s_time']);
    final String prefix = <String>[
      day,
      startTime,
    ].where((String part) => part.isNotEmpty).join(' ');
    return Chapter(
      id: 'audio:$audioId',
      title: prefix.isEmpty ? title : '$prefix $title',
      url: 'ttfm:audio:$audioId',
      extra: <String, dynamic>{
        'live': false,
        'audioId': audioId,
        'broadcastDate': day,
      },
    );
  }

  Book _radioBook(Map<dynamic, dynamic> radio) {
    final String radioId = _text(radio['content']).isEmpty
        ? _text(radio['h_radio_id'])
        : _text(radio['content']);
    final String title = _text(radio['radio_name']).isEmpty
        ? _text(radio['name'])
        : _text(radio['radio_name']);
    if (radioId.isEmpty || title.isEmpty) {
      throw Exception('听听FM 返回的电台数据不完整');
    }
    final String cover = <String>[
      _text(radio['file_url']),
      _text(radio['list_cover']),
      _text(radio['cover']),
    ].firstWhere((String value) => value.isNotEmpty, orElse: () => '');
    final String program = _text(radio['program_name']);
    return Book.create(
      sourceId: id,
      rawId: 'radio:$radioId',
      title: title,
      author: _text(radio['fm']),
      coverUrl: cover,
      description: program.isEmpty ? '电台直播，可回听网页节目单里已播完的节目。' : '正在播：$program',
      sourceUrl: 'https://mobile.tingtingfm.com/',
      category: radioCategory,
      chapters: <Chapter>[_liveChapter(radioId)],
    );
  }

  static (String, String) _splitRef(String rawId) {
    final int index = rawId.indexOf(':');
    if (index <= 0 || index == rawId.length - 1) {
      throw Exception('无法识别的听听FM书籍地址：$rawId');
    }
    return (rawId.substring(0, index), rawId.substring(index + 1));
  }

  Future<Book> _radioDetail(Book book, String radioId) async {
    final dynamic data = await _call(
      '/broadcast/get_radio_programs',
      <String, String>{'h_radio_id': radioId},
    );
    if (data is! Map<dynamic, dynamic>) {
      throw Exception('听听FM 没有返回这个电台的信息');
    }
    final Object? info = data['info'];
    if (info is! Map<dynamic, dynamic>) {
      throw Exception('听听FM 没有返回这个电台的信息');
    }
    final List<Chapter> chapters = <Chapter>[_liveChapter(radioId)];
    final Set<String> seen = <String>{'live:$radioId'};
    final Object? list = data['list'];
    for (final String bucket in <String>['today', 'yesterday']) {
      final Object? raw = list is Map<dynamic, dynamic> ? list[bucket] : null;
      if (raw is! List) continue;
      final String day = _beijingDay(
        DateTime.now().subtract(Duration(days: bucket == 'today' ? 0 : 1)),
      );
      // 只列已有回听音频的已播节目，预告没有音频，不当作回听。
      final List<Map<dynamic, dynamic>> items =
          raw.whereType<Map<dynamic, dynamic>>().where((
            Map<dynamic, dynamic> item,
          ) {
            final String audioId = _text(item['h_audio_id']);
            return audioId.isNotEmpty &&
                audioId != '0' &&
                _text(item['play_url']).isNotEmpty;
          }).toList()..sort(
            (Map<dynamic, dynamic> a, Map<dynamic, dynamic> b) =>
                _text(a['s_time']).compareTo(_text(b['s_time'])),
          );
      for (final Map<dynamic, dynamic> item in items) {
        final Chapter chapter = _audioChapter(item, day: day);
        if (seen.add(chapter.id)) chapters.add(chapter);
      }
    }
    final String cover = <String>[
      _text(info['list_cover']),
      _text(info['cover']),
      book.coverUrl,
    ].firstWhere((String value) => value.isNotEmpty, orElse: () => '');
    return book.copyWith(
      title: _text(info['name']).isEmpty ? book.title : _text(info['name']),
      author: _text(info['fm']).isEmpty ? book.author : _text(info['fm']),
      coverUrl: cover,
      description: '电台直播；下面是今天和昨天网页节目单里已经播完、可以回听的节目。更多历史节目请搜索节目名称。',
      chapters: chapters,
    );
  }

  Future<Book> _programDetail(Book book, String programId) async {
    final dynamic data = await _call(
      '/broadcast/get_program_v3_8',
      <String, String>{'h_program_id': programId},
    );
    if (data is! Map<dynamic, dynamic>) {
      throw Exception('听听FM 没有返回这个节目的信息');
    }
    final Object? info = data['info'];
    if (info is! Map<dynamic, dynamic>) {
      throw Exception('听听FM 没有返回这个节目的信息');
    }
    final dynamic page = await _call(
      '/broadcast/get_program_audio_list',
      <String, String>{'h_program_id': programId},
    );
    if (page is! List) throw Exception('听听FM 节目目录格式不正确');
    final List<Chapter> chapters = page
        .whereType<Map<dynamic, dynamic>>()
        .where(
          (Map<dynamic, dynamic> item) => _text(item['h_audio_id']).isNotEmpty,
        )
        .map((Map<dynamic, dynamic> item) => _audioChapter(item))
        .toList();
    final List<String> anchors = <String>[
      if (info['anchor'] is List)
        ...(info['anchor'] as List)
            .map((dynamic e) => _text(e))
            .where((String value) => value.isNotEmpty),
    ];
    return book.copyWith(
      title: _text(info['title']).isEmpty ? book.title : _text(info['title']),
      author: anchors.isEmpty ? book.author : anchors.join(' · '),
      coverUrl: _text(info['cover']).isEmpty
          ? book.coverUrl
          : _text(info['cover']),
      description: _text(info['description']).isEmpty
          ? book.description
          : _text(info['description']),
      chapters: chapters,
      extra: <String, dynamic>{
        ...book.extra,
        'belongRadio': _text(info['belong_radio']),
      },
    );
  }

  Future<List<Book>> _radios() async {
    final dynamic data = await _call(
      '/recommend/index_v3_6',
      <String, String>{},
    );
    if (data is! Map<dynamic, dynamic>) {
      throw Exception('听听FM 首页接口返回结构异常');
    }
    final Object? radios = data['bj_radio'];
    if (radios is! List) throw Exception('听听FM 首页接口返回结构异常');
    return radios.whereType<Map<dynamic, dynamic>>().map(_radioBook).toList();
  }

  /// 节目目录是网页列表（`/sitemap/index.html`、`index_2.html`…），
  /// 页面里的 `/v3/album/` 是播客专辑，不在本源的支持范围内，跳过。
  Future<List<Book>> _programs(int page) async {
    final int current = page < 1 ? 1 : page;
    final String path = current == 1
        ? '/sitemap/index.html'
        : '/sitemap/index_$current.html';
    final String html = await _http.getText(
      Uri.parse('$site$path'),
      extraHeaders: <String, String>{'Referer': '$site/'},
    );
    final Document doc = parse(html);
    final List<Element> cards = doc.querySelectorAll('.card');
    if (cards.isEmpty) {
      throw Exception('听听FM 节目页面结构变化，找不到节目列表');
    }
    final List<Book> books = <Book>[];
    for (final Element card in cards) {
      final Element? link = card.querySelector('.card-title a');
      final String href = link?.attributes['href'] ?? '';
      final Match? match = RegExp(r'/program/([A-Za-z0-9]+)').firstMatch(href);
      if (match == null) continue;
      final String title = link?.text.trim() ?? '';
      if (title.isEmpty) continue;
      books.add(
        Book.create(
          sourceId: id,
          rawId: 'program:${match.group(1)}',
          title: title,
          author: '北京广播电视台',
          coverUrl: card.querySelector('img')?.attributes['src'] ?? '',
          description:
              card.querySelector('.card-description')?.text.trim() ?? '',
          sourceUrl: href,
          category: programCategory,
        ),
      );
    }
    return books;
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final String name = category.trim();
    if (name.isEmpty || name == radioCategory) return _radios();
    if (name == programCategory) return _programs(page);
    throw Exception('听听FM 没有这个分类：$name');
  }

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String word = keyword.trim();
    if (word.isEmpty) throw Exception('请输入要搜索的电台或节目名称');
    if (page > 1) return <Book>[];
    final List<Book> books = <Book>[];
    final Set<String> seen = <String>{};
    for (final String type in <String>['3', '4']) {
      final dynamic data = await _call(
        '/search/search_row_v4',
        <String, String>{'keyword': word, 'type': type},
      );
      if (data is! Map<dynamic, dynamic>) {
        throw Exception('听听FM 搜索接口返回结构异常');
      }
      final Object? list = data['list'];
      if (list is! List) throw Exception('听听FM 搜索接口返回结构异常');
      for (final Map<dynamic, dynamic> row
          in list.whereType<Map<dynamic, dynamic>>()) {
        final Object? rowData = row['data'];
        if (rowData is! Map<dynamic, dynamic>) continue;
        final String target = _text(rowData['id']);
        final String title = _text(rowData['title']);
        if (target.isEmpty || title.isEmpty) continue;
        final bool isRadio = type == '3';
        final String rawId = '${isRadio ? 'radio' : 'program'}:$target';
        if (!seen.add(rawId)) continue;
        books.add(
          Book.create(
            sourceId: id,
            rawId: rawId,
            title: title,
            author: _text(rowData['sub_title']),
            coverUrl: _text(rowData['cover']),
            description: isRadio ? '电台直播与节目单回听' : '节目历史回听',
            sourceUrl: 'https://mobile.tingtingfm.com/',
            category: isRadio ? radioCategory : programCategory,
            chapters: isRadio
                ? <Chapter>[_liveChapter(target)]
                : const <Chapter>[],
          ),
        );
      }
    }
    return books;
  }

  @override
  Future<Book> detail(Book book) async {
    final (String type, String target) = _splitRef(book.rawId);
    if (type == 'radio') return _radioDetail(book, target);
    if (type == 'program') return _programDetail(book, target);
    throw Exception('无法识别的听听FM书籍地址：${book.rawId}');
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final Map<String, String> headers = <String, String>{'Referer': '$site/'};
    if (chapter.extra['live'] == true) {
      final String radioId = _text(chapter.extra['radioId']);
      if (radioId.isEmpty) throw Exception('这条直播没有记录电台编号');
      final dynamic data = await _call(
        '/broadcast/get_radio_programs',
        <String, String>{'h_radio_id': radioId},
      );
      final Object? info = data is Map<dynamic, dynamic> ? data['info'] : null;
      final Object? urls = info is Map<dynamic, dynamic>
          ? info['play_urls']
          : null;
      if (urls is! Map<dynamic, dynamic>) {
        throw Exception('听听FM 暂未提供这个电台的直播地址');
      }
      final String hls = _text(urls['hls']);
      if (hls.startsWith('http')) {
        return Playable(
          kind: PlayableKind.audio,
          url: hls,
          live: true,
          headers: <String, String>{...headers, 'X-Media-Type': 'hls'},
          mimeType: 'application/vnd.apple.mpegurl',
        );
      }
      final String mp3 = _text(urls['mp3']);
      if (mp3.startsWith('http')) {
        return Playable(
          kind: PlayableKind.audio,
          url: mp3,
          live: true,
          headers: headers,
        );
      }
      throw Exception('听听FM 暂未提供这个电台的直播地址');
    }
    final String audioId = _text(chapter.extra['audioId']);
    if (audioId.isEmpty) throw Exception('这期节目没有记录音频编号');
    // 播放地址带 auth_key 时效签名，每次播放现取，不把它当作章节标识保存。
    final dynamic data = await _call('/albumaudio/play_audio', <String, String>{
      'type': '2',
      'sort': '-1',
      'audio_id': audioId,
    });
    if (data is! Map<dynamic, dynamic>) {
      throw Exception('听听FM 播放接口返回结构异常');
    }
    final Object? info = data['info'];
    if (info is Map<dynamic, dynamic> &&
        _asInt(info['is_free']) == 0 &&
        _asInt(info['is_buy']) != 1) {
      throw Exception('这期节目需要在听听FM登录或购买后收听');
    }
    final Object? list = data['list'];
    if (list is! List) throw Exception('听听FM 播放接口返回结构异常');
    for (final Map<dynamic, dynamic> item
        in list.whereType<Map<dynamic, dynamic>>()) {
      if (_text(item['h_audio_id']) != audioId) continue;
      final String url = _text(item['play_url']);
      if (url.startsWith('http')) {
        return Playable(kind: PlayableKind.audio, url: url, headers: headers);
      }
    }
    throw Exception('听听FM 没有返回这一期的播放地址，可能已下架');
  }
}
