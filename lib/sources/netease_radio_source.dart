import '../models.dart';
import '../services/http_client.dart';
import '../services/text_utils.dart';
import 'source.dart';

/// 网易云音乐「主播电台」数据源。
///
/// 搜索接口 `type=1009` 为公开 JSON，可发现有声书/相声/播客电台；
/// 分集列表接口需要私有加密，故目录暂不展开，播放跳网易云官方页。
class NeteaseRadioSource extends ContentSource {
  NeteaseRadioSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  final AppHttpClient _http;

  @override
  String get id => 'netease_radio';

  @override
  String get name => '网易云音乐电台';

  @override
  String get description => '用公开搜索接口发现主播电台与有声书，播放跳网易云官方页。';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => const <String>[
    '有声书',
    '相声评书',
    '播客',
    '人文',
    '历史',
  ];

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final kw = keyword.trim();
    if (kw.isEmpty) return <Book>[];
    final json = await _http.getJson(
      Uri.https('music.163.com', '/api/search/get/web', <String, String>{
        'csrf_token': '',
        's': kw,
        'type': '1009',
        'offset': '${(page - 1) * 30}',
        'total': 'true',
        'limit': '30',
      }),
      extraHeaders: <String, String>{'Referer': 'https://music.163.com/'},
    );
    final result = json['result'];
    final radios = result is Map ? result['djRadios'] : null;
    if (radios is! List) return <Book>[];
    return radios
        .whereType<Map<String, dynamic>>()
        .map((Map<String, dynamic> item) => _bookFromItem(item))
        .where((Book book) => book.rawId.isNotEmpty && book.title.isNotEmpty)
        .toList();
  }

  Book _bookFromItem(Map<String, dynamic> item) {
    final rawId = '${item['id'] ?? ''}';
    final dj = item['dj'];
    final author = dj is Map ? '${dj['nickname'] ?? ''}' : '';
    final count = item['programCount'] ?? '';
    final category = '${item['category'] ?? ''}';
    final second = '${item['secondCategory'] ?? ''}';
    final desc = StringBuffer(TextUtils.stripHtml('${item['desc'] ?? ''}'));
    if ('$count'.isNotEmpty) {
      if (desc.length > 0) desc.write('\n');
      desc.write('共 $count 期');
    }
    if (second.isNotEmpty) {
      if (desc.length > 0) desc.write('  ');
      desc.write('[$second]');
    }
    return Book.create(
      sourceId: id,
      rawId: rawId,
      title: '${item['name'] ?? ''}',
      author: author,
      coverUrl: TextUtils.fixUrl('${item['picUrl'] ?? ''}'),
      description: desc.toString(),
      sourceUrl: 'https://music.163.com/#/djradio?id=$rawId',
      category: category.isEmpty ? second : category,
      extra: <String, dynamic>{'programCount': count},
    );
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) {
    final keyword = category.trim().isEmpty ? '有声书' : category.trim();
    return search(keyword, page: page);
  }

  @override
  Future<Book> detail(Book book) async => book;

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final url = book.sourceUrl;
    if (url.isEmpty) throw Exception('没有可打开的网易云电台链接');
    return Playable(kind: PlayableKind.external, url: url);
  }
}
