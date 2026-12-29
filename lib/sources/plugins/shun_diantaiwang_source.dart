import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import '../../models.dart';
import '../../services/http_client.dart';
import '../source.dart';

class ShunDiantaiwangSource extends ContentSource {
  ShunDiantaiwangSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  static const String _site = 'https://www.diantaiwang.com';
  static const List<(String, String)> _regions = <(String, String)>[
    ('央广', 'yangguang'),
    ('北京', 'beijing'),
    ('天津', 'tianjin'),
    ('上海', 'shanghai'),
    ('重庆', 'chongqing'),
    ('湖南', 'hunan'),
    ('湖北', 'hubei'),
    ('广东', 'guangdong'),
    ('广西', 'guangxi'),
    ('海南', 'hainan'),
    ('江苏', 'jiangsu'),
    ('浙江', 'zhejiang'),
    ('安徽', 'anhui'),
    ('福建', 'fujian'),
    ('江西', 'jiangxi'),
    ('河南', 'henan'),
    ('河北', 'hebei'),
    ('山西', 'shanxi'),
    ('山东', 'shandong'),
    ('内蒙古', 'neimenggu'),
    ('辽宁', 'liaoning'),
    ('吉林', 'jilin'),
    ('黑龙江', 'heilongjiang'),
    ('四川', 'sichuan'),
    ('贵州', 'guizhou'),
    ('云南', 'yunnan'),
    ('陕西', 'shan-xi'),
    ('甘肃', 'gansu'),
    ('宁夏', 'ningxia'),
    ('青海', 'qinghai'),
    ('新疆', 'xinjiang'),
    ('西藏', 'xizang'),
  ];
  static const List<(String, String)> _types = <(String, String)>[
    ('综合', 'zonghe'),
    ('新闻', 'xinwen'),
    ('经济', 'jingji'),
    ('音乐', 'yinyue'),
    ('交通', 'jiaotong'),
    ('都市', 'dushi'),
    ('生活', 'shenghuo'),
    ('文艺', 'wenyi'),
    ('戏曲', 'xiqu'),
    ('健康', 'jiankang'),
    ('娱乐', 'yule'),
    ('教育', 'jiaoyu'),
    ('资讯', 'zixun'),
    ('体育', 'tiyu'),
    ('旅游', 'luyou'),
    ('农村', 'nongcun'),
    ('故事', 'gushi'),
    ('评书', 'pingshu'),
    ('外语', 'waiyu'),
  ];

  final AppHttpClient _http;
  List<Book>? _stationIndex;
  DateTime? _indexLoadedAt;

  @override
  String get id => 'shun_diantaiwang';

  @override
  String get name => '电台网';

  @override
  String get description => '按地区和节目类型浏览网络电台直播。';

  @override
  String get group => '广播';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => <String>[
    ..._regions.map(((String, String) entry) => entry.$1),
    ..._types.map(((String, String) entry) => entry.$1),
  ];

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final String selected = category.trim().isEmpty
        ? _regions.first.$1
        : category.trim();
    final (String, String)? match = _lookup(selected);
    if (match == null) throw Exception('$name 不支持分类：$selected');
    final Uri uri = Uri.parse('$_site/${match.$2}/');
    final dom.Document document = html_parser.parse(await _get(uri));
    return _parseStations(document, match.$1);
  }

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String query = keyword.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    if (query.isEmpty || page > 1) return <Book>[];
    final List<Book> all = await _allStations();
    return all
        .where(
          (Book book) => book.title
              .toLowerCase()
              .replaceAll(RegExp(r'\s+'), '')
              .contains(query),
        )
        .take(80)
        .toList(growable: false);
  }

  @override
  Future<Book> detail(Book book) async {
    final String url = book.sourceUrl.isEmpty ? book.rawId : book.sourceUrl;
    return book.copyWith(
      description: '广播电台直播',
      chapters: <Chapter>[Chapter(id: url, title: '直播', url: url)],
    );
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final Uri page = Uri.parse(chapter.url ?? '');
    final Match? match = RegExp(r'/fm/([^/]+)\.html$').firstMatch(page.path);
    if (match == null) throw Exception('$name 无法识别电台页面地址');
    final Uri player = Uri.parse('$_site/radio/${match.group(1)}.html');
    final String html = await _get(player, referer: page.toString());
    final String? stream = _streamUrl(html);
    if (stream == null) throw Exception('$name 没有解析到直播地址');
    return Playable(
      kind: PlayableKind.stream,
      url: stream,
      mimeType: stream.toLowerCase().contains('.m3u8')
          ? 'application/vnd.apple.mpegurl'
          : null,
      live: true,
      headers: <String, String>{'Referer': page.toString()},
    );
  }

  List<Book> _parseStations(dom.Document document, String label) {
    final List<Book> books = <Book>[];
    final Set<String> seen = <String>{};
    for (final dom.Element anchor in document.querySelectorAll(
      'div.content li a[href*="/fm/"]',
    )) {
      final String title = anchor.text.trim();
      final String href = anchor.attributes['href'] ?? '';
      if (title.isEmpty || href.isEmpty) continue;
      final Uri station = Uri.parse(_site).resolve(href);
      if (!RegExp(r'/fm/[^/]+\.html$').hasMatch(station.path) ||
          !seen.add(station.toString())) {
        continue;
      }
      books.add(
        Book.create(
          sourceId: id,
          rawId: station.toString(),
          title: title,
          description: label.isEmpty ? '广播电台直播' : label,
          sourceUrl: station.toString(),
          category: label,
        ),
      );
    }
    return books;
  }

  Future<List<Book>> _allStations() async {
    final DateTime now = DateTime.now();
    if (_stationIndex != null &&
        _indexLoadedAt != null &&
        now.difference(_indexLoadedAt!) < const Duration(hours: 24)) {
      return _stationIndex!;
    }
    final List<Book> stations = <Book>[];
    final Set<String> seen = <String>{};
    for (int start = 0; start < _regions.length; start += 6) {
      final List<(String, String)> batch = _regions
          .skip(start)
          .take(6)
          .toList();
      final List<List<Book>> results = await Future.wait(
        batch.map((entry) async {
          final Uri uri = Uri.parse('$_site/${entry.$2}/');
          return _parseStations(html_parser.parse(await _get(uri)), entry.$1);
        }),
      );
      for (final List<Book> result in results) {
        for (final Book book in result) {
          if (seen.add(book.sourceUrl)) stations.add(book);
        }
      }
    }
    _stationIndex = stations;
    _indexLoadedAt = now;
    return stations;
  }

  (String, String)? _lookup(String category) {
    for (final (String, String) entry in <(String, String)>[
      ..._regions,
      ..._types,
    ]) {
      if (entry.$1 == category) return entry;
    }
    return null;
  }

  Future<String> _get(Uri uri, {String referer = '$_site/'}) async {
    final http.Response response = await _http.get(
      uri,
      extraHeaders: <String, String>{
        'Referer': referer,
        'Accept': 'text/html,application/xhtml+xml',
      },
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}: ${uri.host}');
    }
    return _http.decodeBody(
      response.bodyBytes,
      contentType: response.headers['content-type'] ?? 'text/html; charset=gbk',
    );
  }

  static String? _streamUrl(String html) {
    final Match? match =
        RegExp(
          r'''<audio[^>]+src\s*=\s*['"]([^'"]+)['"]''',
          caseSensitive: false,
        ).firstMatch(html) ??
        RegExp(r'''var\s+vvid\s*=\s*['"]([^'"]+)['"]''').firstMatch(html) ??
        RegExp(
          r'''var\s+video\s*=\s*\[\s*['"]([^'"]+)['"]''',
        ).firstMatch(html) ??
        RegExp(
          r'''['"](https?://[^'"\s]+\.(?:m3u8|mp3|aac|flv)[^'"\s]*)['"]''',
          caseSensitive: false,
        ).firstMatch(html);
    String url = match?.group(1)?.trim() ?? '';
    if (url.startsWith('//')) url = 'https:$url';
    if (!url.startsWith('http://') && !url.startsWith('https://')) return null;
    return html_parser.parseFragment(url).text;
  }
}
