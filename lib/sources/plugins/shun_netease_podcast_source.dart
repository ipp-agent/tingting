import '../../models.dart';
import '../../services/http_client.dart';
import '../source.dart';

class ShunNeteasePodcastSource extends ContentSource {
  ShunNeteasePodcastSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  static const String _site = 'https://music.163.com';
  static const List<(String, String)> _categories = <(String, String)>[
    ('有声书', '10001'),
    ('广播剧', '3088097'),
    ('相声曲艺', '3088098'),
    ('故事', '3080097'),
    ('人文历史', '3080098'),
    ('文学出版', '3148096'),
    ('知识', '11'),
    ('情感', '3'),
    ('脱口秀', '8'),
    ('亲子', '13'),
    ('生活', '6'),
    ('资讯', '3087096'),
    ('娱乐', '3083097'),
    ('二次元', '3001'),
    ('音乐播客', '2'),
    ('创作翻唱', '2001'),
    ('明星专区', '14'),
    ('其他', '3081098'),
  ];

  final AppHttpClient _http;

  @override
  String get id => 'shun_netease_podcast';

  @override
  String get name => '网易云播客';

  @override
  String get description => '网易云播客公开目录、搜索与免费节目播放；会员或付费节目需要账号，目前仅支持公开内容。';

  @override
  String get group => '播客';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => true;

  @override
  List<String> get categories => <String>[
    '热门',
    ..._categories.map(((String, String) item) => item.$1),
  ];

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String query = keyword.trim();
    if (query.isEmpty) return <Book>[];
    final Map<String, dynamic> response = await _api(
      '/search/get',
      <String, String>{
        's': query,
        'type': '1009',
        'limit': '30',
        'offset': '${((page < 1 ? 1 : page) - 1) * 30}',
      },
    );
    final Map<String, dynamic> result = _map(response['result']);
    return _list(result['djRadios']).map(_book).whereType<Book>().toList();
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final String selected = category.trim().isEmpty ? '热门' : category.trim();
    String? categoryId;
    for (final (String, String) item in _categories) {
      if (item.$1 == selected) {
        categoryId = item.$2;
        break;
      }
    }
    if (selected != '热门' && categoryId == null) {
      throw Exception('$name 不支持分类：$selected');
    }
    final int offset = ((page < 1 ? 1 : page) - 1) * 30;
    final Map<String, String> parameters = <String, String>{
      'limit': '30',
      'offset': '$offset',
    };
    if (categoryId != null) parameters['cateId'] = categoryId;
    final Map<String, dynamic> response = await _api(
      categoryId == null ? '/djradio/hot/v1' : '/djradio/hot',
      parameters,
    );
    return _list(response['djRadios']).map(_book).whereType<Book>().toList();
  }

  @override
  Future<Book?> importLink(String input) async {
    final String? radioId = _radioId(input);
    if (radioId == null) return null;
    return Book.create(
      sourceId: id,
      rawId: radioId,
      title: '网易云播客 $radioId',
      sourceUrl: _bookUrl(radioId),
    );
  }

  @override
  Future<Book> detail(Book book) async {
    final String radioId =
        _radioId(book.sourceUrl.isEmpty ? book.rawId : book.sourceUrl) ??
        (throw Exception('$name 播客地址无效'));
    final Map<String, dynamic> radioResponse = await _api(
      '/djradio/get',
      <String, String>{'id': radioId},
    );
    final Map<String, dynamic> radio = _map(radioResponse['djRadio']);
    final List<Chapter> chapters = <Chapter>[];
    for (int offset = 0; offset < 50000; offset += 500) {
      final Map<String, dynamic> page = await _api(
        '/dj/program/byradio',
        <String, String>{
          'radioId': radioId,
          'limit': '500',
          'offset': '$offset',
          'asc': 'true',
        },
      );
      final List<Map<String, dynamic>> programs = _list(page['programs']);
      for (final Map<String, dynamic> program in programs) {
        final String programId = _string(program['id']);
        final String songId = _string(
          _map(program['mainSong'])['id'] ?? program['mainTrackId'],
        );
        if (programId.isEmpty || songId.isEmpty) continue;
        final bool free =
            _integer(program['programFeeType']) == 0 ||
            program['buyed'] == true;
        chapters.add(
          Chapter(
            id: '$radioId:$programId',
            title: _string(program['name']).trim(),
            url: '$_site/program?id=$programId&song=$songId',
            extra: <String, dynamic>{'songId': songId, 'isFree': free},
          ),
        );
      }
      if (page['more'] != true || programs.isEmpty) break;
    }
    final Map<String, dynamic> dj = _map(radio['dj']);
    final String artwork = _cover(_string(radio['picUrl']));
    return book.copyWith(
      title: _string(radio['name']).trim().isEmpty
          ? book.title
          : _string(radio['name']).trim(),
      author: _string(dj['nickname']),
      coverUrl: artwork.isEmpty ? book.coverUrl : artwork,
      description: _string(radio['desc']),
      chapters: chapters,
    );
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    if (chapter.extra['isFree'] != true) {
      throw Exception('$name 该节目需要会员或购买，目前不支持账号登录播放');
    }
    final String songId = _string(chapter.extra['songId']);
    if (songId.isEmpty) throw Exception('$name 节目编号无效，请刷新章节列表');
    final Map<String, dynamic> response = await _api(
      '/song/enhance/player/url/v1',
      <String, String>{
        'ids': '[$songId]',
        'level': 'standard',
        'encodeType': 'mp3',
      },
    );
    final Map<String, dynamic> song = _map(_first(response['data']));
    final Uri? audio = Uri.tryParse(_string(song['url']));
    if (audio == null ||
        (audio.scheme != 'http' && audio.scheme != 'https') ||
        audio.host.isEmpty) {
      final bool restricted =
          _integer(song['fee']) > 0 || _integer(song['code']) == 404;
      throw Exception(
        restricted ? '$name 这一期需要会员或购买后才能听' : '$name 没有返回可播放音频，可能没有版权',
      );
    }
    return Playable(
      kind: PlayableKind.audio,
      url: audio.replace(scheme: 'https').toString(),
      headers: const <String, String>{'Referer': '$_site/'},
    );
  }

  Book? _book(Map<String, dynamic> radio) {
    final String radioId = _string(radio['id']);
    final String title = _string(radio['name']).trim();
    if (radioId.isEmpty || title.isEmpty) return null;
    final Map<String, dynamic> dj = _map(radio['dj']);
    final int programCount = _integer(radio['programCount']);
    final List<String> labels = <String>[
      _string(radio['category']),
      if (programCount > 0) '$programCount 期',
      if (_isPaid(radio)) '付费',
    ];
    return Book.create(
      sourceId: id,
      rawId: radioId,
      title: title,
      author: _string(dj['nickname']),
      coverUrl: _cover(_string(radio['picUrl'])),
      description: _string(radio['desc']).trim(),
      sourceUrl: _bookUrl(radioId),
      category: labels.where((String label) => label.isNotEmpty).join(' · '),
    );
  }

  Future<Map<String, dynamic>> _api(
    String path,
    Map<String, String> parameters,
  ) async {
    final Uri uri = Uri.parse('$_site/api$path')
        .replace(queryParameters: parameters);
    final Map<String, dynamic> response = await _http.getJson(
      uri,
      extraHeaders: <String, String>{
        'Referer': '$_site/',
        'User-Agent': AppHttpClient.effectiveUserAgent,
      },
    );
    final int code = _integer(response['code'], fallback: 200);
    if (code != 200) {
      final String message = _string(response['message']).isNotEmpty
          ? _string(response['message'])
          : _string(response['msg']);
      throw Exception(
        '$name：${code == 301
            ? '接口要求登录'
            : message.isEmpty
            ? '接口错误 $code'
            : message}',
      );
    }
    return response;
  }

  String? _radioId(String input) {
    final String value = input.trim();
    final Match? match = RegExp(r'[?&]id=(\d+)').firstMatch(value);
    if (match != null) return match.group(1);
    if (RegExp(r'^\d+$').hasMatch(value)) return value;
    return null;
  }

  static String _bookUrl(String radioId) => '$_site/djradio?id=$radioId';

  static bool _isPaid(Map<String, dynamic> radio) =>
      _integer(radio['radioFeeType']) != 0 || _integer(radio['price']) > 0;

  static String _cover(String url) {
    if (url.isEmpty) return '';
    final Uri? uri = Uri.tryParse(
      url.replaceFirst(RegExp(r'^http:'), 'https:'),
    );
    if (uri == null) return url;
    return uri
        .replace(queryParameters: <String, String>{'param': '300y300'})
        .toString();
  }

  static dynamic _first(dynamic value) =>
      value is List && value.isNotEmpty ? value.first : null;

  static Map<String, dynamic> _map(dynamic value) =>
      value is Map<dynamic, dynamic>
      ? Map<String, dynamic>.from(value)
      : <String, dynamic>{};

  static List<Map<String, dynamic>> _list(dynamic value) {
    if (value is! List) return <Map<String, dynamic>>[];
    return value.whereType<Map<dynamic, dynamic>>().map(_map).toList();
  }

  static String _string(dynamic value) => value?.toString() ?? '';

  static int _integer(dynamic value, {int fallback = 0}) =>
      int.tryParse(_string(value)) ?? fallback;
}
