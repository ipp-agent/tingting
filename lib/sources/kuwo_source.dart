import '../models.dart';
import '../services/http_client.dart';
import '../services/text_utils.dart';
import 'source.dart';

/// 酷我畅听数据源。
///
/// 使用酷我听书公开的搜索接口做「发现」。曲目列表接口近年频繁变动，
/// 因此不依赖它，而是把播放跳转到酷我官方专辑页，由官方处理版权与登录态。
/// 不抓会员 / 加密内容，不绕过限制。
class KuwoSource extends ContentSource {
  KuwoSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  final AppHttpClient _http;

  static const String _api = 'http://tingshu.kuwo.cn/tingshu/api/search/Search';
  static const String _site = 'https://www.kuwo.cn';

  @override
  String get id => 'kuwo';

  @override
  String get name => '酷我畅听';

  @override
  String get description => '用公开搜索接口发现有声专辑，播放跳酷我官方页。';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => const <String>[
    '有声小说',
    '相声评书',
    '历史',
    '人文',
    '健康养生',
  ];

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    if (keyword.trim().isEmpty) return <Book>[];
    final json = await _http.getJson(
      Uri.parse(_api).replace(
        queryParameters: <String, String>{
          'rn': '20',
          'type': 'album',
          'version': '8.5.6.1',
          'wd': keyword.trim(),
          'pn': '$page',
          'kweexVersion': '1.0.2',
        },
      ),
    );
    if (json['code'] != 200) return <Book>[];
    final data = json['data'];
    if (data is! Map || data['data'] is! List) return <Book>[];
    return (data['data'] as List)
        .whereType<Map<String, dynamic>>()
        .map((Map<String, dynamic> item) => _bookFromItem(item))
        .where((Book book) => book.rawId.isNotEmpty)
        .toList();
  }

  Book _bookFromItem(Map<String, dynamic> item) {
    final rawId = '${item['albumId'] ?? ''}';
    final cover = TextUtils.fixUrl('${item['coverImg'] ?? ''}');
    final count = item['songTotal'] ?? '';
    final vip = item['vip'] == 1 || item['vip'] == true;
    final desc = StringBuffer('${item['title'] ?? ''}');
    if ('$count'.isNotEmpty) desc.write('  共 $count 集');
    if (vip) desc.write('  [含VIP]');
    return Book.create(
      sourceId: id,
      rawId: rawId,
      title: '${item['albumName'] ?? ''}',
      author: '播音: ${item['artistName'] ?? ''}',
      coverUrl: cover,
      description: desc.toString(),
      sourceUrl: '$_site/album/$rawId',
      category: '有声书',
      extra: <String, dynamic>{'isVip': vip},
    );
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final keyword = category.trim().isEmpty ? '有声小说' : category.trim();
    return search(keyword, page: page);
  }

  @override
  Future<Book> detail(Book book) async => book;

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final url = book.sourceUrl;
    if (url.isEmpty) throw Exception('没有可打开的酷我链接');
    return Playable(kind: PlayableKind.external, url: url);
  }
}
