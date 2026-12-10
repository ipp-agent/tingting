import '../models.dart';
import '../services/http_client.dart';
import '../services/text_utils.dart';
import 'source.dart';

/// 哔哩哔哩「高级源」：把视频/合集/收藏夹变成可听的书。
///
/// 只取 DASH 里的音频轨播放，不下载视频画面。公开视频无需登录；
/// 读取「我的收藏夹」需要登录 Cookie，失效时抛 [LoginRequiredException]
/// 回环到应用内登录页。
class BilibiliSource extends ContentSource {
  BilibiliSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  final AppHttpClient _http;
  SourceContext _context = const SourceContext();

  @override
  void configure(SourceContext context) => _context = context;

  @override
  String get id => 'bilibili';

  @override
  String get name => '哔哩哔哩';

  @override
  String get description => '登录后可读收藏夹与合集，视频只取音频轨播放（省流量）。';

  @override
  String get group => '需要登录';

  @override
  bool get needsLogin => true;

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => true;

  @override
  List<String> get categories => const <String>['我的收藏夹'];

  @override
  String get loginUrl => 'https://passport.bilibili.com/login';

  @override
  List<String> get loginCookieKeys => const <String>['SESSDATA'];

  static const String _referer = 'https://www.bilibili.com/';

  SourceLogin get _login => _context.loginFor(id);

  Map<String, String> get _headers => <String, String>{
    'Referer': _referer,
    'Origin': 'https://www.bilibili.com',
    if (_login.cookies.isNotEmpty) 'Cookie': _login.cookies,
    ..._login.headers,
  };

  /// 统一处理 B 站业务码：登录失效 → 回环登录页。
  Future<Map<String, dynamic>> _api(
    Uri uri, {
    bool loginRequired = false,
  }) async {
    final Map<String, dynamic> json = await _http.getJson(
      uri,
      extraHeaders: _headers,
    );
    final int code = json['code'] as int? ?? 0;
    if (code == -101 || code == -403 || code == -412) {
      throw LoginRequiredException(id, message: '哔哩哔哩登录已失效，请在应用内重新登录');
    }
    if (code != 0) {
      throw Exception('哔哩哔哩接口错误 $code：${json['message'] ?? ''}');
    }
    final dynamic data = json['data'];
    if (data is! Map<String, dynamic>) return <String, dynamic>{};
    if (loginRequired && data['isLogin'] != true) {
      throw LoginRequiredException(id, message: '读取收藏夹需要先登录哔哩哔哩');
    }
    return data;
  }

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String term = keyword.trim();
    if (term.isEmpty) return <Book>[];
    final Map<String, dynamic> data = await _api(
      Uri.https('api.bilibili.com', '/x/web-interface/search/all/v2', {
        'keyword': term,
        'page': '$page',
      }),
    );
    final List<dynamic> blocks =
        data['result'] as List<dynamic>? ?? <dynamic>[];
    for (final dynamic block in blocks) {
      if (block is! Map) continue;
      if (block['result_type'] != 'video') continue;
      final List<dynamic> items =
          block['data'] as List<dynamic>? ?? <dynamic>[];
      return items
          .whereType<Map<dynamic, dynamic>>()
          .map(_bookFromSearch)
          .where((Book book) => book.rawId.isNotEmpty)
          .toList();
    }
    return <Book>[];
  }

  Book _bookFromSearch(Map<dynamic, dynamic> item) {
    final String bvid = '${item['bvid'] ?? ''}';
    return Book.create(
      sourceId: id,
      rawId: bvid,
      title: TextUtils.stripHtml('${item['title'] ?? ''}'),
      author: '${item['author'] ?? ''}',
      coverUrl: TextUtils.fixUrl('${item['pic'] ?? ''}'),
      description: TextUtils.stripHtml('${item['description'] ?? ''}'),
      sourceUrl: 'https://www.bilibili.com/video/$bvid',
      category: '${item['typename'] ?? ''}',
      extra: <String, dynamic>{'bvid': bvid, 'aid': item['aid']},
    );
  }

  /// 目录 = 登录后「我的收藏夹」。未登录抛 [LoginRequiredException]。
  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final Map<String, dynamic> nav = await _api(
      Uri.https('api.bilibili.com', '/x/web-interface/nav'),
      loginRequired: true,
    );
    final Object? mid = nav['mid'];
    if (mid == null) return <Book>[];
    final Map<String, dynamic> data = await _api(
      Uri.https(
        'api.bilibili.com',
        '/x/v3/fav/folder/created/list-all',
        <String, dynamic>{'up_mid': '$mid'},
      ),
    );
    final List<dynamic> list = data['list'] as List<dynamic>? ?? <dynamic>[];
    return list.whereType<Map<dynamic, dynamic>>().map((
      Map<dynamic, dynamic> item,
    ) {
      final Object? fid = item['id'];
      return Book.create(
        sourceId: id,
        rawId: 'fav_$fid',
        title: '${item['title'] ?? '收藏夹'}',
        author: '我的收藏夹',
        coverUrl: TextUtils.fixUrl('${item['cover'] ?? ''}'),
        description: '${item['intro'] ?? ''}',
        sourceUrl: 'https://www.bilibili.com/medialist/play/$mid/$fid',
        category: '收藏夹',
        extra: <String, dynamic>{
          'mediaId': '$fid',
          'count': item['media_count'],
        },
      );
    }).toList();
  }

  @override
  Future<Book> detail(Book book) async {
    if (book.rawId.startsWith('fav_')) return _favDetail(book);
    final Map<String, dynamic> data = await _api(
      Uri.https('api.bilibili.com', '/x/web-interface/view', {
        'bvid': book.rawId,
      }),
    );
    final List<dynamic> pages = data['pages'] as List<dynamic>? ?? <dynamic>[];
    final List<Chapter> chapters = pages.whereType<Map<dynamic, dynamic>>().map(
      (Map<dynamic, dynamic> page) {
        final Object? cid = page['cid'];
        return Chapter(
          id: '$cid',
          title: '${page['part'] ?? 'P${page['page'] ?? 1}'}',
          extra: <String, dynamic>{
            'cid': '$cid',
            'page': page['page'],
            'bvid': book.rawId,
          },
        );
      },
    ).toList();
    final dynamic owner = data['owner'];
    final String author = owner is Map
        ? '${owner['name'] ?? book.author}'
        : book.author;
    return book.copyWith(
      title: '${data['title'] ?? book.title}',
      author: author,
      coverUrl: TextUtils.fixUrl('${data['pic'] ?? book.coverUrl}'),
      description: '${data['desc'] ?? book.description}',
      chapters: chapters,
    );
  }

  Future<Book> _favDetail(Book book) async {
    final String mediaId = book.rawId.substring(4);
    final Map<String, dynamic> data = await _api(
      Uri.https(
        'api.bilibili.com',
        '/x/v3/fav/resource/list',
        <String, dynamic>{
          'media_id': mediaId,
          'pn': '1',
          'ps': '100',
          'order': 'mtime',
        },
      ),
    );
    final List<dynamic> medias =
        data['medias'] as List<dynamic>? ?? <dynamic>[];
    final List<Chapter> chapters = medias
        .whereType<Map<dynamic, dynamic>>()
        .map((Map<dynamic, dynamic> item) {
          final String bvid = '${item['bvid'] ?? ''}';
          return Chapter(
            id: bvid,
            title: TextUtils.stripHtml('${item['title'] ?? ''}'),
            extra: <String, dynamic>{
              'bvid': bvid,
              'cid': '${item['cid'] ?? ''}',
            },
          );
        })
        .where((Chapter chapter) => chapter.id.isNotEmpty)
        .toList();
    return book.copyWith(chapters: chapters);
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final String bvid =
        '${chapter.extra['bvid'] ?? book.extra['bvid'] ?? book.rawId}';
    final String cid = '${chapter.extra['cid'] ?? chapter.id}';
    final Map<String, dynamic> data = await _api(
      Uri.https('api.bilibili.com', '/x/player/playurl', <String, dynamic>{
        'bvid': bvid,
        'cid': cid,
        'qn': '64',
        'fnval': '16',
        'fourk': '1',
      }),
    );
    final Map<dynamic, dynamic>? dash = data['dash'] as Map<dynamic, dynamic>?;
    final List<dynamic>? audio = dash?['audio'] as List<dynamic>?;
    final Map<String, String> headers = <String, String>{
      'Referer': _referer,
      if (_login.cookies.isNotEmpty) 'Cookie': _login.cookies,
    };
    if (audio != null && audio.isNotEmpty) {
      final List<Map<dynamic, dynamic>> tracks = audio
          .whereType<Map<dynamic, dynamic>>()
          .toList();
      tracks.sort((Map<dynamic, dynamic> a, Map<dynamic, dynamic> b) {
        final int left = a['bandwidth'] as int? ?? 0;
        final int right = b['bandwidth'] as int? ?? 0;
        return right.compareTo(left);
      });
      final Map<dynamic, dynamic> best = tracks.first;
      final String url = '${best['url'] ?? ''}';
      if (url.isNotEmpty) {
        return Playable(
          kind: PlayableKind.audio,
          url: url,
          headers: headers,
          mimeType: 'audio/mp4',
        );
      }
    }
    // 没有 DASH 音轨时退回传统 durl（整段带视频的 flv/mp4，仍可只听声音）。
    final List<dynamic> durl = data['durl'] as List<dynamic>? ?? <dynamic>[];
    if (durl.isNotEmpty && durl.first is Map) {
      final String url = '${(durl.first as Map)['url'] ?? ''}';
      if (url.isNotEmpty) {
        return Playable(kind: PlayableKind.audio, url: url, headers: headers);
      }
    }
    throw Exception('这个视频没有可播放的音频轨');
  }

  @override
  Future<Book?> importLink(String input) async {
    final Match? match = RegExp(r'BV[0-9A-Za-z]{10}').firstMatch(input);
    if (match == null) return null;
    final String bvid = match.group(0)!;
    final Map<String, dynamic> data = await _api(
      Uri.https('api.bilibili.com', '/x/web-interface/view', {'bvid': bvid}),
    );
    final Book base = Book.create(
      sourceId: id,
      rawId: bvid,
      title: '${data['title'] ?? bvid}',
      sourceUrl: 'https://www.bilibili.com/video/$bvid',
      extra: <String, dynamic>{'bvid': bvid},
    );
    return detail(base);
  }
}
