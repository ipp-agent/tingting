import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../models.dart';
import '../services/http_client.dart';
import '../services/text_utils.dart';
import 'source.dart';

/// 哔哩哔哩「高级源」：把视频 / 合集 / 收藏夹变成可听的书。
///
/// 只取 DASH 里的音频轨播放，不下载视频画面。公开视频的搜索、详情、
/// 播放都不需要登录；读取「我的收藏夹 / 我收藏的合集」以及播放会员专享、
/// 付费课程才需要自己的账号，缺登录态时抛 [LoginRequiredException]。
class BilibiliSource extends ContentSource {
  BilibiliSource({AppHttpClient? httpClient, this.sourceId = 'bilibili'})
      : _http = httpClient ?? AppHttpClient();

  final AppHttpClient _http;
  final String sourceId;
  SourceContext _context = const SourceContext();

  @override
  void configure(SourceContext context) {
    _context = context;
    // 换了账号或退出登录后 WBI 密钥要重新取，避免沿用旧会话。
    _wbiKey = null;
    _wbiKeyAt = null;
  }

  @override
  String get id => sourceId;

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
  List<String> get categories => const <String>['我的收藏夹', '我收藏的合集'];

  @override
  Future<List<SourceCategoryGroup>> categoryGroups() async =>
      const <SourceCategoryGroup>[
        SourceCategoryGroup(
          title: '推荐',
          tabs: <SourceCategoryTab>[
            SourceCategoryTab(title: '有声小说', value: 'search:有声小说'),
            SourceCategoryTab(title: '广播剧', value: 'search:广播剧'),
            SourceCategoryTab(title: '评书', value: 'search:评书'),
            SourceCategoryTab(title: '相声', value: 'search:相声'),
            SourceCategoryTab(title: '有声漫画', value: 'search:有声漫画'),
            SourceCategoryTab(title: '英文有声书', value: 'search:audiobooks'),
            SourceCategoryTab(title: '经典老歌', value: 'search:经典老歌'),
            SourceCategoryTab(title: '音乐推荐', value: 'search:音乐推荐'),
            SourceCategoryTab(title: '同人音声', value: 'search:同人音声'),
          ],
        ),
        SourceCategoryGroup(
          title: '我的',
          tabs: <SourceCategoryTab>[
            SourceCategoryTab(title: '收藏夹', value: 'account:favorites'),
            SourceCategoryTab(title: '订阅合集', value: 'account:collections'),
          ],
        ),
      ];

  @override
  String get loginUrl => 'https://passport.bilibili.com/login';

  /// 登录成功后 B 站一定会种 `SESSDATA`，命中即说明账号会话已建立。
  @override
  List<String> get loginCookieKeys => const <String>['SESSDATA'];

  static const String _referer = 'https://www.bilibili.com/';
  static const String _origin = 'https://www.bilibili.com';

  /// DASH(16) + HDR(64) + 4K(128) + 杜比音频(256) + 杜比视界(512)
  /// + 8K(1024) + AV1(2048)。只有带 DASH 位才返回 `dash.audio` 音轨。
  static const int _dashFnval = 16 | 64 | 128 | 256 | 512 | 1024 | 2048;

  /// 官方 WBI mixinKey 置换表（前端 `wbi.js` 里的固定数组）。
  static const List<int> _mixinKeyEncTab = <int>[
    46,
    47,
    18,
    2,
    53,
    8,
    23,
    32,
    15,
    50,
    10,
    31,
    58,
    3,
    45,
    35,
    27,
    43,
    5,
    49,
    33,
    9,
    42,
    19,
    29,
    28,
    14,
    39,
    12,
    38,
    41,
    13,
    37,
    48,
    7,
    16,
    24,
    55,
    40,
    61,
    26,
    17,
    0,
    1,
    60,
    51,
    30,
    4,
    22,
    25,
    54,
    21,
    56,
    59,
    6,
    63,
    57,
    62,
    11,
    36,
    20,
    34,
    44,
    52,
  ];

  String? _wbiKey;
  DateTime? _wbiKeyAt;

  SourceLogin get _login => _context.loginFor(id);

  Map<String, String> get _headers => <String, String>{
        'Referer': _referer,
        'Origin': _origin,
        if (_login.cookies.isNotEmpty) 'Cookie': _login.cookies,
        ..._login.headers,
      };

  /// 播放地址走的是 `*.bilivideo.com` CDN，缺 Referer / UA 会直接 403。
  Map<String, String> get _playbackHeaders => <String, String>{
        'Referer': _referer,
        'Origin': _origin,
        'User-Agent': AppHttpClient.userAgent,
        if (_login.cookies.isNotEmpty) 'Cookie': _login.cookies,
      };

  String get _loginHint => '哔哩哔哩登录状态已失效，请在应用内重新登录 B 站账号';

  /// 统一处理 B 站业务码：未登录 → 回环登录页；风控 / 其它错误给可读文案。
  Future<Map<String, dynamic>> _api(Uri uri, {String? loginMessage}) async {
    final Map<String, dynamic> json = await _http.getJson(
      uri,
      extraHeaders: _headers,
    );
    final int code = json['code'] as int? ?? 0;
    if (code == -101 || code == -403) {
      throw LoginRequiredException(id, message: loginMessage ?? _loginHint);
    }
    if (code == -412) {
      throw Exception('哔哩哔哩返回 -412（请求被风控拦截），请稍后再试或换个网络');
    }
    if (code != 0) {
      throw Exception('哔哩哔哩接口错误 $code：${json['message'] ?? ''}');
    }
    final Object? data = json['data'];
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  /// `nav` 在未登录时返回 `code: -101`，但 `data` 里仍带着 `wbi_img`，
  /// 所以这里不看业务码，只取 data 供登录判定与 WBI 取密钥使用。
  Future<Map<String, dynamic>> _nav() async {
    final Map<String, dynamic> json = await _http.getJson(
      Uri.https('api.bilibili.com', '/x/web-interface/nav'),
      extraHeaders: _headers,
    );
    final Object? data = json['data'];
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  /// 取（并缓存 30 分钟）WBI mixinKey；接口没有给出 `wbi_img` 时返回 null。
  Future<String?> _mixinKey() async {
    final String? cached = _wbiKey;
    final DateTime? fetchedAt = _wbiKeyAt;
    if (cached != null &&
        fetchedAt != null &&
        DateTime.now().difference(fetchedAt) < const Duration(minutes: 30)) {
      return cached;
    }
    final Map<String, dynamic> nav = await _nav();
    final Object? img = nav['wbi_img'];
    if (img is! Map) return null;
    final String imgKey = _fileStem('${img['img_url'] ?? ''}');
    final String subKey = _fileStem('${img['sub_url'] ?? ''}');
    if (imgKey.length < 32 || subKey.length < 32) return null;
    final String raw = '$imgKey$subKey';
    final StringBuffer buffer = StringBuffer();
    for (final int index in _mixinKeyEncTab) {
      if (index < raw.length) buffer.write(raw[index]);
    }
    final String mixed = buffer.toString();
    if (mixed.length < 32) return null;
    _wbiKey = mixed.substring(0, 32);
    _wbiKeyAt = DateTime.now();
    return _wbiKey;
  }

  /// `https://i0.hdslb.com/bfs/wbi/7cd0....png` → `7cd0...`
  static String _fileStem(String url) {
    final int slash = url.lastIndexOf('/');
    final String name = slash >= 0 ? url.substring(slash + 1) : url;
    final int dot = name.indexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  /// 标准 WBI 签名：参数按 key 升序拼查询串，追加 `wts`，再 md5(query + mixinKey)。
  static Map<String, String> _sign(
    Map<String, String> params,
    String mixinKey,
  ) {
    final Map<String, String> signed = <String, String>{
      ...params,
      'wts': '${DateTime.now().millisecondsSinceEpoch ~/ 1000}',
    };
    final List<String> keys = signed.keys.toList()..sort();
    final String query = keys
        .map((String key) => '$key=${_encodeQueryValue(signed[key]!)}')
        .join('&');
    final String wRid = md5.convert(utf8.encode('$query$mixinKey')).toString();
    return <String, String>{...signed, 'w_rid': wRid};
  }

  /// 前端用的是 `encodeURIComponent`，它不编码 `!'()*`。
  static String _encodeQueryValue(String value) =>
      Uri.encodeComponent(value).replaceAll(RegExp(r"[!'()*]"), '');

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

  /// 推荐分类复用公开搜索；账号分类读取收藏夹或订阅合集。
  /// 旧的「我的收藏夹 / 我收藏的合集」分类字符串仍然兼容。
  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    if (category.startsWith('search:')) {
      return search(category.substring('search:'.length), page: page);
    }
    final bool collected =
        category == 'account:collections' || category.contains('合集');
    final Map<String, dynamic> nav = await _nav();
    final String mid = '${nav['mid'] ?? ''}';
    if (nav['isLogin'] != true || mid.isEmpty) {
      throw LoginRequiredException(
        id,
        message: collected
            ? '读取自己收藏的合集需要登录哔哩哔哩：在应用内登录一次 B 站账号即可'
            : '读取自己的收藏夹需要登录哔哩哔哩：在应用内登录一次 B 站账号即可',
      );
    }
    if (collected) return _collectedFolders(mid, page);
    return _createdFolders(mid);
  }

  /// 自己创建的收藏夹。
  Future<List<Book>> _createdFolders(String mid) async {
    final Map<String, dynamic> data = await _api(
      Uri.https('api.bilibili.com', '/x/v3/fav/folder/created/list-all', {
        'up_mid': mid,
      }),
      loginMessage: '读取自己的收藏夹需要登录哔哩哔哩：在应用内登录一次 B 站账号即可',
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
          'mid': mid,
        },
      );
    }).toList();
  }

  /// 订阅（收藏）别人的收藏夹与视频合集。`type == 21` 是视频合集。
  Future<List<Book>> _collectedFolders(String mid, int page) async {
    final Map<String, dynamic> data = await _api(
      Uri.https('api.bilibili.com', '/x/v3/fav/folder/collected/list', {
        'up_mid': mid,
        'ps': '20',
        'pn': '$page',
        'platform': 'web',
      }),
      loginMessage: '读取自己收藏的合集需要登录哔哩哔哩：在应用内登录一次 B 站账号即可',
    );
    final List<dynamic> list = data['list'] as List<dynamic>? ?? <dynamic>[];
    final List<Book> books = <Book>[];
    for (final dynamic raw in list) {
      if (raw is! Map) continue;
      final Object? fid = raw['id'];
      if (fid == null) continue;
      final bool isSeason = '${raw['type'] ?? ''}' == '21';
      final dynamic upper = raw['upper'];
      final String upperMid =
          upper is Map ? '${upper['mid'] ?? mid}' : '${raw['mid'] ?? mid}';
      books.add(
        Book.create(
          sourceId: id,
          rawId: isSeason ? 'season_$fid' : 'fav_$fid',
          title: '${raw['title'] ?? (isSeason ? '合集' : '收藏夹')}',
          author: upper is Map ? '${upper['name'] ?? '收藏的合集'}' : '收藏的合集',
          coverUrl: TextUtils.fixUrl('${raw['cover'] ?? ''}'),
          description: '${raw['intro'] ?? ''}',
          sourceUrl: isSeason
              ? 'https://space.bilibili.com/$upperMid/channel/collectiondetail?sid=$fid'
              : 'https://www.bilibili.com/medialist/play/$upperMid/$fid',
          category: isSeason ? '合集' : '收藏夹',
          extra: <String, dynamic>{
            'mediaId': '$fid',
            'mid': upperMid,
            'count': raw['media_count'],
            'isSeason': isSeason,
          },
        ),
      );
    }
    return books;
  }

  @override
  Future<Book> detail(Book book) async {
    if (book.rawId.startsWith('fav_')) return _folderDetail(book);
    if (book.rawId.startsWith('season_')) return _seasonDetail(book);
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
    final String author =
        owner is Map ? '${owner['name'] ?? book.author}' : book.author;
    return book.copyWith(
      title: '${data['title'] ?? book.title}',
      author: author,
      coverUrl: TextUtils.fixUrl('${data['pic'] ?? book.coverUrl}'),
      description: '${data['desc'] ?? book.description}',
      chapters: chapters,
    );
  }

  /// 收藏夹内容。`data` 为 null 说明当前账号读不到（未登录 / 已删除）。
  ///
  /// 注意：`fav/resource/list` 的 medias 只带 `bvid` 不带 `cid`，
  /// 所以这里只把 bvid 存进章节，cid 在 resolve 时再补取。
  Future<Book> _folderDetail(Book book) async {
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
          'platform': 'web',
        },
      ),
      loginMessage: '读取收藏夹里的视频需要登录哔哩哔哩：在应用内登录一次 B 站账号即可',
    );
    if (data.isEmpty) {
      throw LoginRequiredException(
        id,
        message: '读取收藏夹里的视频需要登录哔哩哔哩：在应用内登录一次 B 站账号即可',
      );
    }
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
              // 收藏夹接口不返回 cid；类型 2 是普通视频，先存空再在 resolve 补取。
              'cid': '${item['cid'] ?? ''}',
            },
          );
        })
        .where((Chapter chapter) => chapter.id.isNotEmpty)
        .toList();
    return book.copyWith(chapters: chapters);
  }

  /// 视频合集（订阅合集）。归档列表是公开接口，但合集本身要先在账号里订阅。
  Future<Book> _seasonDetail(Book book) async {
    final String seasonId = book.rawId.substring('season_'.length);
    final String mid = '${book.extra['mid'] ?? ''}';
    if (mid.isEmpty) throw Exception('合集 $seasonId 缺少 UP 主 ID，请重新从目录打开');
    final Map<String, dynamic> data = await _api(
      Uri.https(
        'api.bilibili.com',
        '/x/polymer/web-space/seasons_archives_list',
        <String, dynamic>{
          'mid': mid,
          'season_id': seasonId,
          'page_num': '1',
          'page_size': '100',
        },
      ),
    );
    final List<dynamic> archives =
        data['archives'] as List<dynamic>? ?? <dynamic>[];
    final List<Chapter> chapters = archives
        .whereType<Map<dynamic, dynamic>>()
        .map((Map<dynamic, dynamic> item) {
          final String bvid = '${item['bvid'] ?? ''}';
          final Object? cid = item['cid'];
          return Chapter(
            id: bvid,
            title: TextUtils.stripHtml('${item['title'] ?? ''}'),
            extra: <String, dynamic>{
              'bvid': bvid,
              'cid': cid == null ? '' : '$cid',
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
    if (bvid.isEmpty) throw Exception('这一集缺少视频 ID（bvid），请重新打开这本书');
    String cid = '${chapter.extra['cid'] ?? ''}';
    if (cid.isEmpty) {
      // 收藏夹 / 合集章节只带 bvid；按分 P 序号取 cid，比 _firstCid 更准。
      cid = await _cidForChapter(bvid, book, chapter);
    }
    if (cid.isEmpty) throw Exception('拿不到视频 $bvid 的分P信息（cid），无法播放');
    final Map<String, String> params = <String, String>{
      'bvid': bvid,
      'cid': cid,
      'qn': '64',
      'fnval': '$_dashFnval',
      'fnver': '0',
      'fourk': '1',
    };
    final Map<String, dynamic> data = await _playUrl(params);
    final String url = _pickAudioUrl(data);
    if (url.isEmpty) {
      final int accept =
          (data['accept_quality'] as List<dynamic>?)?.length ?? 0;
      throw Exception(
        '这个视频没有可用的 DASH 音轨（可选清晰度 $accept 个）：'
        '可能需要大会员 / 已购，或在应用内登录 B 站账号后重试',
      );
    }
    return Playable(
      kind: PlayableKind.audio,
      url: url,
      headers: _playbackHeaders,
      mimeType: 'audio/mp4',
    );
  }

  /// 播放接口优先走 WBI 签名版；取不到密钥（或签名版失败）时退回老接口。
  Future<Map<String, dynamic>> _playUrl(Map<String, String> params) async {
    Object? wbiError;
    try {
      final String? mixinKey = await _mixinKey();
      if (mixinKey != null) {
        return await _api(
          Uri.https(
            'api.bilibili.com',
            '/x/player/wbi/playurl',
            _sign(params, mixinKey),
          ),
          loginMessage: _loginHint,
        );
      }
      wbiError = StateError('nav 接口没有返回 wbi_img');
    } on LoginRequiredException {
      rethrow;
    } catch (error) {
      // 取密钥失败不影响公开视频播放，继续尝试不带签名的接口。
      wbiError = error;
    }
    try {
      return await _api(
        Uri.https('api.bilibili.com', '/x/player/playurl', params),
        loginMessage: _loginHint,
      );
    } catch (error) {
      throw Exception('哔哩哔哩播放地址获取失败：$error（WBI 签名同样失败：$wbiError）');
    }
  }

  /// 从 `dash.audio` 里挑码率最高的一条。注意新版接口只给 `baseUrl`，
  /// 老版的 `url` 字段已经不再出现。
  String _pickAudioUrl(Map<String, dynamic> data) {
    final Object? dash = data['dash'];
    if (dash is Map) {
      final List<Map<String, dynamic>> tracks = _tracks(dash['audio']);
      tracks.sort((Map<String, dynamic> a, Map<String, dynamic> b) {
        final int left = a['bandwidth'] as int? ?? 0;
        final int right = b['bandwidth'] as int? ?? 0;
        return right.compareTo(left);
      });
      for (final Map<String, dynamic> track in tracks) {
        final String url = _streamUrl(track);
        if (url.isNotEmpty) return url;
      }
    }
    return '';
  }

  static List<Map<String, dynamic>> _tracks(Object? raw) {
    if (raw is! List) return <Map<String, dynamic>>[];
    return raw
        .whereType<Map<dynamic, dynamic>>()
        .map((Map<dynamic, dynamic> item) => Map<String, dynamic>.from(item))
        .toList();
  }

  /// 音频流地址：`baseUrl` → `base_url` → `url`，兜底用 `backupUrl`。
  static String _streamUrl(Map<String, dynamic> track) {
    for (final String key in <String>['baseUrl', 'base_url', 'url']) {
      final String value = '${track[key] ?? ''}';
      if (value.isNotEmpty) return value;
    }
    for (final String key in <String>['backupUrl', 'backup_url']) {
      final Object? value = track[key];
      if (value is List && value.isNotEmpty) return '${value.first}';
      if (value is String && value.isNotEmpty) return value;
    }
    return '';
  }

  /// 按章节在书里的位置取对应分 P 的 cid；位置取不到时回退到第一个分 P。
  Future<String> _cidForChapter(
    String bvid,
    Book book,
    Chapter chapter,
  ) async {
    final Map<String, dynamic> data = await _api(
      Uri.https('api.bilibili.com', '/x/web-interface/view', {'bvid': bvid}),
    );
    final List<dynamic> pages = data['pages'] as List<dynamic>? ?? <dynamic>[];
    if (pages.isEmpty) return '';
    final int index = book.chapters.indexWhere(
      (Chapter item) => item.id == chapter.id,
    );
    if (index > 0 && index < pages.length && pages[index] is Map) {
      final String cid = '${(pages[index] as Map)['cid'] ?? ''}';
      if (cid.isNotEmpty) return cid;
    }
    return '${(pages.first as Map)['cid'] ?? ''}';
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
