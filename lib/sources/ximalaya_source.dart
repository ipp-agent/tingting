import '../models.dart';
import '../services/http_client.dart';
import '../services/text_utils.dart';
import 'source.dart';
import 'ximalaya_crypto.dart';

/// 喜马拉雅「高级源」：公开接口搜专辑与曲目，播放走登录页捕获的 xm-sign。
///
/// 专辑目录是免登录的公开数据；Web 播放接口强制要求前端生成的 `xm-sign`，
/// 因此首次播放会回环到应用内登录页——登录后用户在页内点开任意声音，
/// 页面注入的 Hook 捕获签名头，返回后即可直连播放。
class XimalayaSource extends ContentSource {
  XimalayaSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  final AppHttpClient _http;
  SourceContext _context = const SourceContext();

  @override
  void configure(SourceContext context) => _context = context;

  @override
  String get id => 'ximalaya';

  @override
  String get name => '喜马拉雅';

  @override
  String get description => '公开搜专辑目录；播放需在应用内登录并捕获网页签名。';

  @override
  String get group => '需要登录';

  @override
  bool get needsLogin => true;

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => false;

  @override
  bool get supportsImport => true;

  @override
  String get loginUrl => 'https://www.ximalaya.com/';

  @override
  List<String> get loginCookieKeys => const <String>['xmst', 'xmsu', '&_token'];

  @override
  String get signatureHeader => 'xm-sign';

  SourceLogin get _login => _context.loginFor(id);

  Map<String, String> get _headers => <String, String>{
    'Referer': 'https://www.ximalaya.com/',
    if (_login.cookies.isNotEmpty) 'Cookie': _login.cookies,
    ..._login.headers,
  };

  Future<Map<String, dynamic>> _json(Uri uri) =>
      _http.getJson(uri, extraHeaders: _headers);

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String term = keyword.trim();
    if (term.isEmpty) return <Book>[];
    final Map<String, dynamic> json = await _json(
      Uri.https('www.ximalaya.com', '/revision/search', <String, dynamic>{
        'core': 'album',
        'kw': term,
        'page': '$page',
        'rows': '20',
        'condition': 'relation',
      }),
    );
    if (json['ret'] != 200) return <Book>[];
    final dynamic response =
        (((json['data'] as Map<dynamic, dynamic>?)?['result']
                as Map<dynamic, dynamic>?)?['response']
            as Map<dynamic, dynamic>?)?['docs'];
    if (response is! List) return <Book>[];
    return response
        .whereType<Map<dynamic, dynamic>>()
        .map(_bookFromSearch)
        .where((Book book) => book.rawId.isNotEmpty)
        .toList();
  }

  Book _bookFromSearch(Map<dynamic, dynamic> item) {
    final Object? idValue = item['id'];
    final String cover = '${item['cover_path'] ?? ''}';
    return Book.create(
      sourceId: id,
      rawId: '$idValue',
      title: '${item['title'] ?? ''}',
      author: '${item['nickname'] ?? item['anchorName'] ?? ''}',
      coverUrl: TextUtils.fixUrl(cover),
      description: '${item['intro'] ?? ''}',
      sourceUrl: 'https://www.ximalaya.com/album/$idValue',
      category: '${item['category_name'] ?? ''}',
      extra: <String, dynamic>{
        'albumId': '$idValue',
        'isPaid': item['is_paid'] ?? false,
      },
    );
  }

  @override
  Future<Book> detail(Book book) async {
    final String albumId = '${book.extra['albumId'] ?? book.rawId}';
    final Map<String, dynamic> json = await _json(
      Uri.https('www.ximalaya.com', '/revision/album', {'albumId': albumId}),
    );
    if (json['ret'] != 200) return book;
    final Map<dynamic, dynamic>? data = json['data'] as Map<dynamic, dynamic>?;
    final Map<dynamic, dynamic>? main =
        data?['mainInfo'] as Map<dynamic, dynamic>?;
    final Map<dynamic, dynamic>? tracksInfo =
        data?['tracksInfo'] as Map<dynamic, dynamic>?;
    final List<dynamic> tracks =
        tracksInfo?['tracks'] as List<dynamic>? ?? <dynamic>[];
    final List<Chapter> chapters = tracks
        .whereType<Map<dynamic, dynamic>>()
        .map((Map<dynamic, dynamic> track) {
          final Object? trackId = track['trackId'];
          final Object? duration = track['duration'];
          return Chapter(
            id: '$trackId',
            title: '${track['title'] ?? ''}',
            duration: duration == null
                ? null
                : Duration(seconds: int.tryParse('$duration') ?? 0),
            extra: <String, dynamic>{
              'trackId': '$trackId',
              'isPaid': track['isPaid'] ?? false,
              'index': track['index'],
            },
          );
        })
        .where((Chapter chapter) => chapter.id.isNotEmpty)
        .toList();
    final dynamic anchor = data?['anchorInfo'];
    final String author = anchor is Map
        ? '${anchor['nickname'] ?? book.author}'
        : book.author;
    return book.copyWith(
      title: '${main?['albumTitle'] ?? book.title}',
      author: author,
      coverUrl: TextUtils.fixUrl('${main?['cover'] ?? book.coverUrl}'),
      description: '${main?['shortIntro'] ?? book.description}',
      chapters: chapters,
      extra: <String, dynamic>{
        ...book.extra,
        'trackTotalCount': tracksInfo?['trackTotalCount'] ?? chapters.length,
      },
    );
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final String trackId = '${chapter.extra['trackId'] ?? chapter.id}';
    final String sign = _login.headers['xm-sign'] ?? '';
    if (sign.isEmpty) {
      throw LoginRequiredException(
        id,
        message: '喜马拉雅播放需要网页签名，请在应用内登录并在页内点开任意声音',
      );
    }
    final int timestamp = DateTime.now().millisecondsSinceEpoch;
    final Map<String, dynamic> json = await _json(
      Uri.https(
        'www.ximalaya.com',
        '/mobile-playpage/track/v3/baseInfo/$timestamp',
        <String, dynamic>{
          'device': 'www2',
          'trackId': trackId,
          'trackQualityLevel': '2',
        },
      ),
    );
    final int ret = json['ret'] as int? ?? -1;
    if (ret == 1001 || ret == 407) {
      throw LoginRequiredException(id, message: '喜马拉雅签名已过期，请重新登录');
    }
    final Map<dynamic, dynamic>? info =
        json['trackInfo'] as Map<dynamic, dynamic>?;
    final List<dynamic> playUrlList =
        info?['playUrlList'] as List<dynamic>? ?? <dynamic>[];
    for (final dynamic raw in playUrlList) {
      if (raw is! Map) continue;
      String url = '${raw['url'] ?? ''}';
      if (url.isEmpty) continue;
      if (!url.startsWith('http')) url = decryptPlayUrl(url);
      if (!url.startsWith('http')) continue;
      return Playable(
        kind: PlayableKind.audio,
        url: url,
        headers: <String, String>{
          'Referer': 'https://www.ximalaya.com/',
          'User-Agent': AppHttpClient.userAgent,
        },
      );
    }
    throw Exception('没有拿到可播放的音频地址');
  }

  @override
  Future<Book?> importLink(String input) async {
    final Match? match = RegExp(r'/album/(\d+)').firstMatch(input);
    if (match == null) return null;
    final String albumId = match.group(1)!;
    final Book base = Book.create(
      sourceId: id,
      rawId: albumId,
      title: '喜马拉雅专辑 $albumId',
      sourceUrl: 'https://www.ximalaya.com/album/$albumId',
      extra: <String, dynamic>{'albumId': albumId},
    );
    return detail(base);
  }
}
