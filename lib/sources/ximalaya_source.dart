import 'dart:convert';

import '../models.dart';
import '../services/http_client.dart';
import '../services/text_utils.dart';
import 'source.dart';
import 'ximalaya_crypto.dart';

/// 喜马拉雅「高级源」：公开接口搜专辑与曲目，播放走网页公开接口 + 登录态。
///
/// 播放链路分三步，任何一步拿到地址就停：
/// 1. `m.ximalaya.com/tracks/{id}.json`：网页版公开接口，免登录就能拿到
///    免费音频的 `play_path_64/32`；带上自己的 Cookie 后会员 / 已购内容
///    也会在这里给出地址。
/// 2. 上一步为空时回环到 `/mobile-playpage/track/v3/baseInfo/{ts}`，这个
///    接口要求前端生成的 `xm-sign`（WebView 登录页里 Hook 捕获后随 Cookie
///    落盘），未登录或签名过期抛 [LoginRequiredException]。
/// 3. 两步都拿不到地址说明当前账号确实没有这一集的权限（会员专享 / 未购买），
///    给一句明说原因的提示，不做任何绕过。
class XimalayaSource extends ContentSource {
  XimalayaSource({AppHttpClient? httpClient, this.sourceId = 'ximalaya'})
    : _http = httpClient ?? AppHttpClient();

  final AppHttpClient _http;
  final String sourceId;
  SourceContext _context = const SourceContext();

  @override
  void configure(SourceContext context) => _context = context;

  @override
  String get id => sourceId;

  @override
  String get name => '喜马拉雅';

  @override
  String get description => '公开搜专辑目录；免费音频直接播，会员 / 已购内容需登录。';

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

  static const Map<String, String> _channelTitles = <String, String>{
    'youshengshu': '有声书',
    'guangbojv': '广播剧',
    'xiangsheng': '相声评书',
    'ertong': '儿童',
    'lishi': '历史',
    'renwen': '人文',
    'xiqu': '戏曲',
    'qinggan': '情感生活',
  };

  List<SourceCategoryGroup>? _categoryGroupsCache;

  @override
  List<String> get categories =>
      List<String>.unmodifiable(_channelTitles.values);

  /// 登录页必须用桌面版 `www.ximalaya.com/login`：
  /// 应用 WebView 的 UA 带 Android 且窗口宽度 ≤1024，打开 `www.ximalaya.com`
  /// 会被网页脚本强制跳到 `m.ximalaya.com` → `passport.ximalaya.com/page/m/login`，
  /// 而移动版 passport 在系统浏览器里经常进一步唤起喜马拉雅 App，登录回不来。
  /// 桌面版登录页（React）保持本页渲染，有扫码/手机号登录，登录成功后种
  /// `1&_token` 等 Cookie，能被 [LoginPage] 检测到并自动返回。
  @override
  String get loginUrl => 'https://www.ximalaya.com/login';

  /// 网页版登录后一定种 `1&_token`（值形如 `uid&token`，网页脚本的
  /// `TOKEN_LABEL` 也是这个名字）。`xmst` / `xmsu` 只是会话标记，
  /// 未登录时也可能存在，不能用来判定登录成功。
  @override
  List<String> get loginCookieKeys => const <String>['1&_token'];

  @override
  String get signatureHeader => 'xm-sign';

  /// 兜底接口的清晰度档位。1 是标准音质，最不容易因为账号等级被拒。
  static const String _fallbackQuality = '1';

  /// 免费音频的三档播放地址，从高到低取第一条可用的。
  static const List<String> _trackUrlKeys = <String>[
    'play_path_64',
    'play_path_32',
    'play_path',
  ];

  SourceLogin get _login => _context.loginFor(id);

  bool get _loggedIn => (_login.cookieMap['1&_token'] ?? '').isNotEmpty;

  Map<String, String> get _headers => <String, String>{
    'Referer': 'https://www.ximalaya.com/',
    if (_login.cookies.isNotEmpty) 'Cookie': _login.cookies,
    ..._login.headers,
  };

  Future<Map<String, dynamic>> _json(Uri uri) =>
      _http.getJson(uri, extraHeaders: _headers);

  /// 拉取网页频道树，只保留听书场景需要的频道，并按固定顺序展示。
  @override
  Future<List<SourceCategoryGroup>> categoryGroups() async {
    final List<SourceCategoryGroup>? cached = _categoryGroupsCache;
    if (cached != null) return cached;
    final Map<String, dynamic> json = await _json(
      Uri.https('www.ximalaya.com', '/revision/category/allCategoryInfo'),
    );
    _checkRet(json, action: '读取频道目录');
    final Object? data = json['data'];
    if (data is! List) {
      throw Exception('喜马拉雅频道目录格式无法识别，请稍后重试');
    }

    final Map<String, Map<String, dynamic>> channels =
        <String, Map<String, dynamic>>{};
    for (final dynamic section in data) {
      if (section is! Map) continue;
      final Object? rawChannels = section['categories'];
      if (rawChannels is! List) continue;
      for (final dynamic rawChannel in rawChannels) {
        if (rawChannel is! Map) continue;
        final String pinyin = '${rawChannel['pinyin'] ?? ''}';
        if (!_channelTitles.containsKey(pinyin)) continue;
        channels.putIfAbsent(
          pinyin,
          () => Map<String, dynamic>.from(rawChannel),
        );
      }
    }

    final List<SourceCategoryGroup> groups = <SourceCategoryGroup>[];
    for (final MapEntry<String, String> entry in _channelTitles.entries) {
      final Map<String, dynamic>? channel = channels[entry.key];
      if (channel == null) continue;
      final List<SourceCategoryTab> tabs = <SourceCategoryTab>[
        SourceCategoryTab(title: '全部', value: '${entry.key}:'),
      ];
      final Object? rawSubcategories = channel['subcategories'];
      if (rawSubcategories is List) {
        for (final dynamic rawSubcategory in rawSubcategories) {
          if (rawSubcategory is! Map) continue;
          final String code = '${rawSubcategory['code'] ?? ''}';
          if (code.isEmpty) continue;
          tabs.add(
            SourceCategoryTab(
              title: '${rawSubcategory['displayValue'] ?? code}',
              value: '${entry.key}:$code',
            ),
          );
        }
      }
      final String displayName = '${channel['displayName'] ?? ''}';
      groups.add(
        SourceCategoryGroup(
          title: displayName.isEmpty ? entry.value : displayName,
          tabs: tabs,
        ),
      );
    }
    if (groups.isEmpty) {
      throw Exception('喜马拉雅频道目录格式已变化，暂时没有可用频道');
    }
    _categoryGroupsCache = List<SourceCategoryGroup>.unmodifiable(groups);
    return _categoryGroupsCache!;
  }

  /// 分类值为「频道:子分类」；全部子分类时冒号后为空。
  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    String channel = 'youshengshu';
    String subcategory = '';
    final String requested = category.trim();
    if (requested.isNotEmpty) {
      final int separator = requested.indexOf(':');
      final String rawChannel = separator < 0
          ? requested
          : requested.substring(0, separator);
      if (separator >= 0) subcategory = requested.substring(separator + 1);
      channel = rawChannel;
      for (final MapEntry<String, String> entry in _channelTitles.entries) {
        if (rawChannel == entry.key || rawChannel == entry.value) {
          channel = entry.key;
          break;
        }
      }
    }
    final Map<String, dynamic> json = await _json(
      Uri.https(
        'www.ximalaya.com',
        '/revision/category/queryCategoryPageAlbums',
        <String, dynamic>{
          'category': channel,
          'subcategory': subcategory,
          'meta': '',
          'sort': '0',
          'page': '$page',
          'perPage': '30',
        },
      ),
    );
    _checkRet(json, action: '读取分类专辑');
    final Object? data = json['data'];
    if (data is! Map) {
      throw Exception('喜马拉雅分类专辑格式无法识别，请稍后重试');
    }
    final Object? rawAlbums = data['albums'];
    if (rawAlbums is! List) return <Book>[];
    return rawAlbums
        .whereType<Map<dynamic, dynamic>>()
        .map((Map<dynamic, dynamic> item) => _bookFromCatalog(item, channel))
        .where((Book book) => book.rawId.isNotEmpty && book.rawId != 'null')
        .toList();
  }

  Book _bookFromCatalog(Map<dynamic, dynamic> item, String channel) {
    final Object? albumId = item['albumId'];
    final Object? finished = item['isFinished'];
    final Object? trackCount = item['trackCount'];
    // 网页分类接口用 2 表示已完结；部分响应也可能直接给布尔值。
    final bool isFinished = finished == true || '$finished' == '2';
    return Book.create(
      sourceId: id,
      rawId: '$albumId',
      title: '${item['title'] ?? ''}',
      author: '${item['anchorName'] ?? ''}',
      coverUrl: TextUtils.fixUrl('${item['coverPath'] ?? ''}'),
      description: <String>[
        if (finished != null) isFinished ? '已完结' : '连载中',
        if (trackCount != null) '$trackCount 集',
      ].join(' · '),
      sourceUrl: 'https://www.ximalaya.com/album/$albumId',
      category: _channelTitles[channel] ?? channel,
      extra: <String, dynamic>{
        'albumId': '$albumId',
        'isPaid': item['isPaid'] ?? false,
      },
    );
  }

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
    _checkRet(json, action: '搜索');
    final dynamic docs =
        (((json['data'] as Map<dynamic, dynamic>?)?['result']
                as Map<dynamic, dynamic>?)?['response']
            as Map<dynamic, dynamic>?)?['docs'];
    if (docs is! List) return <Book>[];
    return docs
        .whereType<Map<dynamic, dynamic>>()
        .map(_bookFromSearch)
        .where((Book book) => book.rawId.isNotEmpty)
        .toList();
  }

  /// 喜马拉雅业务码：`ret` 不是 200 时给可读错误，未登录类错误回环登录页。
  void _checkRet(Map<String, dynamic> json, {required String action}) {
    final Object? raw = json['ret'];
    if (raw == null) return;
    final int ret = raw is int ? raw : int.tryParse('$raw') ?? 0;
    if (ret == 200 || ret == 0) return;
    if (ret == 401 || ret == 50 || json['isNeedLogin'] == true) {
      throw LoginRequiredException(id, message: '$action需要登录喜马拉雅账号：在应用内登录一次即可');
    }
    throw Exception('喜马拉雅$action失败（ret=$ret）：${json['msg'] ?? '接口没有给出原因'}');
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
    if (albumId.isEmpty) throw Exception('这本书缺少专辑 ID，请重新搜索或导入链接');
    final Map<String, dynamic> json = await _json(
      Uri.https('www.ximalaya.com', '/revision/album', {'albumId': albumId}),
    );
    _checkRet(json, action: '读取专辑目录');
    final Map<dynamic, dynamic>? data = json['data'] as Map<dynamic, dynamic>?;
    if (data == null) {
      throw Exception('喜马拉雅专辑 $albumId 没有返回数据，可能已下架或需要登录');
    }
    final Map<dynamic, dynamic>? main =
        data['mainInfo'] as Map<dynamic, dynamic>?;
    final Map<dynamic, dynamic>? tracksInfo =
        data['tracksInfo'] as Map<dynamic, dynamic>?;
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
              'albumId': albumId,
            },
          );
        })
        .where((Chapter chapter) => chapter.id.isNotEmpty)
        .toList();
    final dynamic anchor = data['anchorInfo'];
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
        'albumId': albumId,
        'isPaid': main?['isPaid'] ?? book.extra['isPaid'],
        'trackTotalCount': tracksInfo?['trackTotalCount'] ?? chapters.length,
      },
    );
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final String trackId = '${chapter.extra['trackId'] ?? chapter.id}';
    if (trackId.isEmpty || trackId == 'null') {
      throw Exception('这一集缺少 trackId，请重新打开专辑目录后再播放');
    }
    final Map<String, dynamic> info = await _trackInfo(trackId);
    if (info['needLogin'] == true) {
      throw LoginRequiredException(
        id,
        message: _loggedIn
            ? '这一集需要登录喜马拉雅账号才能播放：当前登录态可能已失效，请重新登录一次'
            : '这一集需要登录喜马拉雅账号才能播放：在应用内登录一次即可',
      );
    }
    final bool paid =
        info['is_paid'] == true || chapter.extra['isPaid'] == true;
    final String url = _pickTrackUrl(info);
    if (url.isNotEmpty) return _playable(url);
    // 公开接口没有给出地址：要么是会员 / 已购内容，要么需要网页签名。
    final String signed = await _signedTrackUrl(trackId, paid: paid);
    return _playable(signed);
  }

  /// `m.ximalaya.com/tracks/{id}.json`：网页版公开的音轨信息。
  Future<Map<String, dynamic>> _trackInfo(String trackId) async {
    final uri = Uri.https('m.ximalaya.com', '/tracks/$trackId.json');
    final response = await _http.get(uri, extraHeaders: _headers);
    final String body = await _http.decodeBody(
      response.bodyBytes,
      contentType: response.headers['content-type'],
    );
    Map<String, dynamic>? json;
    try {
      final Object? decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) json = decoded;
    } catch (_) {
      json = null;
    }
    if (json == null) {
      throw Exception(
        '喜马拉雅音轨 $trackId 返回了无法解析的数据（HTTP ${response.statusCode}）',
      );
    }
    if (json['needLogin'] == true) return json;
    if (json['res'] == false || json['id'] == null) {
      throw Exception(
        '喜马拉雅音轨 $trackId 读取失败：${json['msg'] ?? 'HTTP ${response.statusCode}'}',
      );
    }
    return json;
  }

  String _pickTrackUrl(Map<String, dynamic> info) {
    for (final String key in _trackUrlKeys) {
      final String url = _decodePlayUrl('${info[key] ?? ''}');
      if (url.isNotEmpty) return url;
    }
    return '';
  }

  /// 带登录态的兜底播放接口。`xm-sign` 由登录页里的 WebView 捕获，
  /// 没有它这个接口只会返回 1001（签名不合法）。
  Future<String> _signedTrackUrl(String trackId, {required bool paid}) async {
    final String sign = _login.headers['xm-sign'] ?? '';
    if (sign.isEmpty) {
      throw LoginRequiredException(
        id,
        message: paid
            ? '这一集是会员 / 付费内容，播放需要先登录喜马拉雅账号'
            : '播放这一集需要喜马拉雅网页签名：请在应用内登录喜马拉雅，'
                  '并在登录页里点开任意一个声音后再回来',
      );
    }
    final int timestamp = DateTime.now().millisecondsSinceEpoch;
    final Map<String, dynamic> json = await _json(
      Uri.https(
        'www.ximalaya.com',
        '/mobile-playpage/track/v3/baseInfo/$timestamp',
        <String, dynamic>{
          'device': 'web',
          'trackId': trackId,
          'trackQualityLevel': _fallbackQuality,
        },
      ),
    );
    final Object? rawRet = json['ret'];
    final int ret = rawRet is int ? rawRet : int.tryParse('$rawRet') ?? 0;
    if (ret == 1001 || ret == 407) {
      throw LoginRequiredException(
        id,
        message:
            '喜马拉雅网页签名已失效：请在应用内重新登录，'
            '并在登录页里点开任意一个声音',
      );
    }
    if (ret == 50 || ret == 401 || json['isNeedLogin'] == true) {
      throw LoginRequiredException(
        id,
        message: paid
            ? '这一集是会员 / 付费内容，播放需要先登录喜马拉雅账号'
            : '喜马拉雅要求登录后才能播放这一集：在应用内登录一次即可',
      );
    }
    if (ret != 0 && ret != 200) {
      throw Exception('喜马拉雅播放接口返回 $ret：${json['msg'] ?? '没有给出原因'}');
    }
    final Object? trackInfo = json['trackInfo'];
    final Object? list = trackInfo is Map ? trackInfo['playUrlList'] : null;
    if (list is List) {
      for (final dynamic raw in list) {
        if (raw is! Map) continue;
        final String url = _decodePlayUrl('${raw['url'] ?? ''}');
        if (url.isNotEmpty) return url;
      }
    }
    if (paid) {
      throw Exception(
        '这一集是会员 / 付费内容，当前喜马拉雅账号没有播放权限：'
        '请在官方客户端确认账号已开通会员或已购买后再试',
      );
    }
    throw Exception('没有拿到可播放的音频地址，这一集可能已下架或版权受限');
  }

  Playable _playable(String url) => Playable(
    kind: PlayableKind.audio,
    url: url,
    headers: <String, String>{
      'Referer': 'https://www.ximalaya.com/',
      'User-Agent': AppHttpClient.effectiveUserAgent,
    },
  );

  /// 接口给的地址可能是明文，也可能是 base64url 密文。
  String _decodePlayUrl(String raw) {
    final String value = raw.trim();
    if (value.isEmpty || value == 'null') return '';
    if (value.startsWith('http')) return value;
    final String legacy = decryptPlayUrl(value);
    if (legacy.startsWith('http')) return legacy;
    return _decryptPlayUrlAes(value);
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

/// 解密网页版 `playUrlList[].url`（AES-128-ECB + PKCS7，base64url 编码）。
///
/// 密钥 `aaad3e4fd540b0f79dca95606e72bf93` 是喜马拉雅网页播放器脚本里的
/// 明文常量（`AES.decrypt(..., enc.Hex.parse(key), {mode: ECB, padding: Pkcs7})`）。
/// 老版的 256 字节替换表（[decryptPlayUrl]）只适用于旧接口，新接口一律走 AES。
String _decryptPlayUrlAes(String cipherText) {
  final String normalized = cipherText
      .replaceAll('-', '+')
      .replaceAll('_', '/');
  final String padded = normalized + '=' * ((4 - normalized.length % 4) % 4);
  List<int> bytes;
  try {
    bytes = base64.decode(padded);
  } catch (_) {
    return '';
  }
  if (bytes.isEmpty || bytes.length % 16 != 0) return '';
  final List<int> expanded = _XmAesKey.expand(_aesPlayUrlKey);
  final List<int> plain = <int>[];
  for (int offset = 0; offset < bytes.length; offset += 16) {
    plain.addAll(
      _XmAesKey.decryptBlock(bytes.sublist(offset, offset + 16), expanded),
    );
  }
  final int pad = plain.isEmpty ? 0 : plain.last;
  if (pad >= 1 && pad <= 16 && pad <= plain.length) {
    plain.removeRange(plain.length - pad, plain.length);
  }
  try {
    return utf8.decode(plain);
  } catch (_) {
    return '';
  }
}

const List<int> _aesPlayUrlKey = <int>[
  0xaa,
  0xad,
  0x3e,
  0x4f,
  0xd5,
  0x40,
  0xb0,
  0xf7,
  0x9d,
  0xca,
  0x95,
  0x60,
  0x6e,
  0x72,
  0xbf,
  0x93,
];

/// 极简 AES-128 解密（只做 ECB 解密，够网页播放地址用）。
class _XmAesKey {
  const _XmAesKey._();

  static const List<int> _sbox = <int>[
    99,
    124,
    119,
    123,
    242,
    107,
    111,
    197,
    48,
    1,
    103,
    43,
    254,
    215,
    171,
    118,
    202,
    130,
    201,
    125,
    250,
    89,
    71,
    240,
    173,
    212,
    162,
    175,
    156,
    164,
    114,
    192,
    183,
    253,
    147,
    38,
    54,
    63,
    247,
    204,
    52,
    165,
    229,
    241,
    113,
    216,
    49,
    21,
    4,
    199,
    35,
    195,
    24,
    150,
    5,
    154,
    7,
    18,
    128,
    226,
    235,
    39,
    178,
    117,
    9,
    131,
    44,
    26,
    27,
    110,
    90,
    160,
    82,
    59,
    214,
    179,
    41,
    227,
    47,
    132,
    83,
    209,
    0,
    237,
    32,
    252,
    177,
    91,
    106,
    203,
    190,
    57,
    74,
    76,
    88,
    207,
    208,
    239,
    170,
    251,
    67,
    77,
    51,
    133,
    69,
    249,
    2,
    127,
    80,
    60,
    159,
    168,
    81,
    163,
    64,
    143,
    146,
    157,
    56,
    245,
    188,
    182,
    218,
    33,
    16,
    255,
    243,
    210,
    205,
    12,
    19,
    236,
    95,
    151,
    68,
    23,
    196,
    167,
    126,
    61,
    100,
    93,
    25,
    115,
    96,
    129,
    79,
    220,
    34,
    42,
    144,
    136,
    70,
    238,
    184,
    20,
    222,
    94,
    11,
    219,
    224,
    50,
    58,
    10,
    73,
    6,
    36,
    92,
    194,
    211,
    172,
    98,
    145,
    149,
    228,
    121,
    231,
    200,
    55,
    109,
    141,
    213,
    78,
    169,
    108,
    86,
    244,
    234,
    101,
    122,
    174,
    8,
    186,
    120,
    37,
    46,
    28,
    166,
    180,
    198,
    232,
    221,
    116,
    31,
    75,
    189,
    139,
    138,
    112,
    62,
    181,
    102,
    72,
    3,
    246,
    14,
    97,
    53,
    87,
    185,
    134,
    193,
    29,
    158,
    225,
    248,
    152,
    17,
    105,
    217,
    142,
    148,
    155,
    30,
    135,
    233,
    206,
    85,
    40,
    223,
    140,
    161,
    137,
    13,
    191,
    230,
    66,
    104,
    65,
    153,
    45,
    15,
    176,
    84,
    187,
    22,
  ];

  static const List<int> _invSbox = <int>[
    82,
    9,
    106,
    213,
    48,
    54,
    165,
    56,
    191,
    64,
    163,
    158,
    129,
    243,
    215,
    251,
    124,
    227,
    57,
    130,
    155,
    47,
    255,
    135,
    52,
    142,
    67,
    68,
    196,
    222,
    233,
    203,
    84,
    123,
    148,
    50,
    166,
    194,
    35,
    61,
    238,
    76,
    149,
    11,
    66,
    250,
    195,
    78,
    8,
    46,
    161,
    102,
    40,
    217,
    36,
    178,
    118,
    91,
    162,
    73,
    109,
    139,
    209,
    37,
    114,
    248,
    246,
    100,
    134,
    104,
    152,
    22,
    212,
    164,
    92,
    204,
    93,
    101,
    182,
    146,
    108,
    112,
    72,
    80,
    253,
    237,
    185,
    218,
    94,
    21,
    70,
    87,
    167,
    141,
    157,
    132,
    144,
    216,
    171,
    0,
    140,
    188,
    211,
    10,
    247,
    228,
    88,
    5,
    184,
    179,
    69,
    6,
    208,
    44,
    30,
    143,
    202,
    63,
    15,
    2,
    193,
    175,
    189,
    3,
    1,
    19,
    138,
    107,
    58,
    145,
    17,
    65,
    79,
    103,
    220,
    234,
    151,
    242,
    207,
    206,
    240,
    180,
    230,
    115,
    150,
    172,
    116,
    34,
    231,
    173,
    53,
    133,
    226,
    249,
    55,
    232,
    28,
    117,
    223,
    110,
    71,
    241,
    26,
    113,
    29,
    41,
    197,
    137,
    111,
    183,
    98,
    14,
    170,
    24,
    190,
    27,
    252,
    86,
    62,
    75,
    198,
    210,
    121,
    32,
    154,
    219,
    192,
    254,
    120,
    205,
    90,
    244,
    31,
    221,
    168,
    51,
    136,
    7,
    199,
    49,
    177,
    18,
    16,
    89,
    39,
    128,
    236,
    95,
    96,
    81,
    127,
    169,
    25,
    181,
    74,
    13,
    45,
    229,
    122,
    159,
    147,
    201,
    156,
    239,
    160,
    224,
    59,
    77,
    174,
    42,
    245,
    176,
    200,
    235,
    187,
    60,
    131,
    83,
    153,
    97,
    23,
    43,
    4,
    126,
    186,
    119,
    214,
    38,
    225,
    105,
    20,
    99,
    85,
    33,
    12,
    125,
  ];

  /// AES-128 只需要 11 组轮密钥（176 字节）。
  static List<int> expand(List<int> key) {
    final List<int> words = List<int>.filled(176, 0);
    words.setRange(0, 16, key);
    int rcon = 0x01;
    for (int i = 16; i < 176; i += 4) {
      int t0 = words[i - 4];
      int t1 = words[i - 3];
      int t2 = words[i - 2];
      int t3 = words[i - 1];
      if (i % 16 == 0) {
        final int first = t0;
        t0 = _sbox[t1] ^ rcon;
        t1 = _sbox[t2];
        t2 = _sbox[t3];
        t3 = _sbox[first];
        rcon = _xtime(rcon);
      }
      words[i] = words[i - 16] ^ t0;
      words[i + 1] = words[i - 15] ^ t1;
      words[i + 2] = words[i - 14] ^ t2;
      words[i + 3] = words[i - 13] ^ t3;
    }
    return words;
  }

  static List<int> decryptBlock(List<int> block, List<int> words) {
    final List<int> state = List<int>.from(block);
    _addRoundKey(state, words, 10);
    for (int round = 9; round >= 1; round--) {
      _invShiftRows(state);
      _invSubBytes(state);
      _addRoundKey(state, words, round);
      _invMixColumns(state);
    }
    _invShiftRows(state);
    _invSubBytes(state);
    _addRoundKey(state, words, 0);
    return state;
  }

  static void _addRoundKey(List<int> state, List<int> words, int round) {
    for (int i = 0; i < 16; i++) {
      state[i] ^= words[round * 16 + i];
    }
  }

  static void _invSubBytes(List<int> state) {
    for (int i = 0; i < 16; i++) {
      state[i] = _invSbox[state[i]];
    }
  }

  /// 第 r 行循环右移 r 位（state 按列优先排列：state[r + 4c]）。
  static void _invShiftRows(List<int> state) {
    for (int row = 1; row < 4; row++) {
      final List<int> line = <int>[
        state[row],
        state[row + 4],
        state[row + 8],
        state[row + 12],
      ];
      for (int column = 0; column < 4; column++) {
        state[row + 4 * column] = line[(column - row + 4) % 4];
      }
    }
  }

  static void _invMixColumns(List<int> state) {
    for (int column = 0; column < 4; column++) {
      final int base = column * 4;
      final int a0 = state[base];
      final int a1 = state[base + 1];
      final int a2 = state[base + 2];
      final int a3 = state[base + 3];
      state[base] = _mul(a0, 14) ^ _mul(a1, 11) ^ _mul(a2, 13) ^ _mul(a3, 9);
      state[base + 1] =
          _mul(a0, 9) ^ _mul(a1, 14) ^ _mul(a2, 11) ^ _mul(a3, 13);
      state[base + 2] =
          _mul(a0, 13) ^ _mul(a1, 9) ^ _mul(a2, 14) ^ _mul(a3, 11);
      state[base + 3] =
          _mul(a0, 11) ^ _mul(a1, 13) ^ _mul(a2, 9) ^ _mul(a3, 14);
    }
  }

  static int _xtime(int value) =>
      ((value << 1) ^ ((value & 0x80) != 0 ? 0x1b : 0)) & 0xff;

  /// GF(2^8) 乘法（AES 多项式 x^8 + x^4 + x^3 + x + 1）。
  static int _mul(int a, int b) {
    int result = 0;
    int left = a & 0xff;
    int right = b & 0xff;
    while (right != 0) {
      if (right & 1 != 0) result ^= left;
      final bool carry = (left & 0x80) != 0;
      left = (left << 1) & 0xff;
      if (carry) left ^= 0x1b;
      right >>= 1;
    }
    return result;
  }
}
