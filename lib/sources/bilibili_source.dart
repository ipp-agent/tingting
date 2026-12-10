import 'package:http/http.dart' as http;

import '../models.dart';
import '../services/http_client.dart';
import '../services/text_utils.dart';
import '../services/wbi.dart';
import 'source.dart';

/// B 站公开视频源：只读取公开视频信息与公开播放流。
/// 用户可自行填 SESSDATA 以访问自己账号已有的清晰度，不绕过大会员限制。
class BilibiliSource extends ContentSource {
  BilibiliSource({AppHttpClient? httpClient, WbiSigner? signer})
    : _http = httpClient ?? AppHttpClient(),
      _signer = signer ?? WbiSigner(httpClient: httpClient);

  final AppHttpClient _http;
  final WbiSigner _signer;
  SourceContext _context = const SourceContext();

  @override
  String get id => 'bilibili';

  @override
  String get name => '哔哩哔哩';

  @override
  String get description => '搜索公开视频，默认只取音频流或音视频混合流；可在设置里填自己的 SESSDATA。';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => true;

  @override
  List<String> get categories => const <String>[
    '有声小说',
    '评书',
    '相声',
    '广播剧',
    '白噪音',
  ];

  @override
  void configure(SourceContext context) {
    _context = context;
  }

  Map<String, String> get _headers {
    final headers = <String, String>{
      'Referer': 'https://www.bilibili.com/',
      'Origin': 'https://www.bilibili.com',
    };
    final cookie = _context.biliSessData.trim();
    if (cookie.isNotEmpty) {
      headers['Cookie'] = 'SESSDATA=$cookie';
    }
    return headers;
  }

  /// 交给播放器的请求头：不能带 Cookie（SESSDATA 会随请求打到 CDN 上）。
  Map<String, String> get _playHeaders => const <String, String>{
    'Referer': 'https://www.bilibili.com/',
    'Origin': 'https://www.bilibili.com',
  };

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    if (keyword.trim().isEmpty) return <Book>[];
    final uri = await _signer.signedUri(
      'api.bilibili.com',
      '/x/web-interface/search/type',
      <String, dynamic>{
        'search_type': 'video',
        'keyword': keyword.trim(),
        'page': page,
        'page_size': 20,
      },
    );
    final json = await _http.getJson(uri, extraHeaders: _headers);
    if (json['code'] != 0) {
      throw Exception(json['message']?.toString() ?? 'B 站搜索失败');
    }
    final results = json['data']?['result'];
    if (results is! List) return <Book>[];

    return results
        .map((dynamic raw) {
          final item = raw as Map;
          final bvid = '${item['bvid'] ?? ''}';
          final title = TextUtils.stripHtml('${item['title'] ?? ''}');
          final cover = TextUtils.fixUrl('${item['pic'] ?? ''}');
          final duration = int.tryParse('${item['duration'] ?? ''}') ?? 0;
          return Book.create(
            sourceId: id,
            rawId: bvid,
            title: title,
            author: '${item['author'] ?? ''}',
            coverUrl: cover,
            description: TextUtils.stripHtml('${item['description'] ?? ''}'),
            sourceUrl: 'https://www.bilibili.com/video/$bvid',
            category: '视频音频',
            extra: <String, dynamic>{
              'bvid': bvid,
              'aid': item['aid'],
              'duration': duration,
            },
          );
        })
        .where((Book book) => book.rawId.isNotEmpty)
        .toList();
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) {
    final keyword = category.trim().isEmpty ? '有声小说' : category.trim();
    return search(keyword, page: page);
  }

  @override
  Future<Book> detail(Book book) async {
    final bvid = '${book.extra['bvid'] ?? book.rawId}';
    final json = await _http.getJson(
      Uri.https('api.bilibili.com', '/x/web-interface/view', <String, dynamic>{
        'bvid': bvid,
      }),
      extraHeaders: _headers,
    );
    if (json['code'] != 0) {
      throw Exception(json['message']?.toString() ?? 'B 站详情获取失败');
    }
    final data = json['data'] as Map;
    final pages = data['pages'] as List? ?? <dynamic>[];
    final singleCid = '${data['cid'] ?? ''}';
    final chapters = pages.isEmpty
        ? <Chapter>[
            Chapter(
              id: singleCid.isEmpty ? '1' : singleCid,
              title: '正片',
              duration: Duration(
                seconds: int.tryParse('${data['duration']}') ?? 0,
              ),
              extra: <String, dynamic>{'cid': singleCid},
            ),
          ]
        : pages.map((dynamic raw) {
            final page = raw as Map;
            final cid = '${page['cid'] ?? ''}';
            return Chapter(
              id: cid,
              title: '${page['part'] ?? 'P${page['page']}'}',
              duration: Duration(
                seconds: int.tryParse('${page['duration'] ?? ''}') ?? 0,
              ),
              extra: <String, dynamic>{'cid': cid, 'page': page['page']},
            );
          }).toList();

    return book.copyWith(
      title: '${data['title'] ?? book.title}',
      author: '${data['owner']?['name'] ?? book.author}',
      coverUrl: TextUtils.fixUrl('${data['pic'] ?? book.coverUrl}'),
      description: TextUtils.stripHtml('${data['desc'] ?? book.description}'),
      sourceUrl: 'https://www.bilibili.com/video/$bvid',
      chapters: chapters,
      extra: <String, dynamic>{...book.extra, 'bvid': bvid, 'aid': data['aid']},
    );
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final bvid = '${book.extra['bvid'] ?? book.rawId}';
    String cid = '${chapter.extra['cid'] ?? ''}'.trim();
    if (cid.isEmpty) {
      final detailed = await detail(book);
      if (detailed.chapters.isNotEmpty) {
        cid = '${detailed.chapters.first.extra['cid'] ?? ''}'.trim();
      }
    }
    if (cid.isEmpty) {
      throw Exception('B 站返回的视频信息里没有 CID，无法解析播放地址');
    }

    final qn = _context.biliSessData.trim().isEmpty ? 32 : 64;
    Map<String, dynamic>? data;
    try {
      data = await _playUrlData(bvid: bvid, cid: cid, qn: qn, fnval: 1);
      if (_durl(data) == null) {
        data = await _playUrlData(bvid: bvid, cid: cid, qn: qn, fnval: 16);
      }
    } catch (_) {
      data = await _legacyPlayUrlData(bvid: bvid, cid: cid, qn: qn, fnval: 1);
    }

    final durl = _durl(data);
    if (durl != null && durl['url'] != null) {
      return Playable(
        kind: PlayableKind.audio,
        url: TextUtils.fixUrl('${durl['url']}'),
        headers: _playHeaders,
        mimeType: 'audio/mp4',
      );
    }

    final audioList = data['dash']?['audio'];
    if (audioList is List && audioList.isNotEmpty) {
      final sorted =
          List<Map<String, dynamic>>.from(
            audioList.map((dynamic e) => e as Map<String, dynamic>),
          )..sort((Map<String, dynamic> a, Map<String, dynamic> b) {
            final left = int.tryParse('${a['bandwidth'] ?? 0}') ?? 0;
            final right = int.tryParse('${b['bandwidth'] ?? 0}') ?? 0;
            return right.compareTo(left);
          });
      final first = sorted.first;
      final url = first['baseUrl'] ?? first['base_url'];
      if (url != null) {
        return Playable(
          kind: PlayableKind.dashAudio,
          url: TextUtils.fixUrl('$url'),
          headers: _playHeaders,
          mimeType: 'audio/mp4',
        );
      }
    }
    throw Exception('B 站未返回可播放的音频流（可能需要登录或地区限制）');
  }

  Future<Map<String, dynamic>> _playUrlData({
    required String bvid,
    required String cid,
    required int qn,
    required int fnval,
  }) async {
    final uri = await _signer.signedUri(
      'api.bilibili.com',
      '/x/player/wbi/playurl',
      <String, dynamic>{
        'bvid': bvid,
        'cid': cid,
        'qn': qn,
        'fnval': fnval,
        'fnver': 0,
        'fourk': 0,
        'platform': 'html5',
      },
    );
    final json = await _http.getJson(uri, extraHeaders: _headers);
    if (json['code'] != 0) {
      throw Exception(json['message']?.toString() ?? 'B 站播放地址获取失败');
    }
    return json['data'] as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> _legacyPlayUrlData({
    required String bvid,
    required String cid,
    required int qn,
    required int fnval,
  }) async {
    final json = await _http.getJson(
      Uri.https('api.bilibili.com', '/x/player/playurl', <String, dynamic>{
        'bvid': bvid,
        'cid': cid,
        'qn': qn,
        'fnval': fnval,
        'fnver': 0,
        'fourk': 0,
        'platform': 'html5',
      }),
      extraHeaders: _headers,
    );
    if (json['code'] != 0) {
      throw Exception(json['message']?.toString() ?? 'B 站播放地址获取失败');
    }
    return json['data'] as Map<String, dynamic>;
  }

  Map<String, dynamic>? _durl(Map<String, dynamic>? data) {
    final list = data?['durl'];
    if (list is List && list.isNotEmpty) {
      return list.first as Map<String, dynamic>;
    }
    return null;
  }

  /// 解析 b23.tv 短链：不跟随重定向，只读一次 Location 头拿到真实视频地址。
  Future<String?> _resolveShortLink(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    final host = uri.host.toLowerCase();
    if (host != 'b23.tv' && !host.endsWith('.b23.tv')) return null;
    final client = http.Client();
    try {
      final request = http.Request('GET', uri)
        ..followRedirects = false
        ..headers['User-Agent'] = AppHttpClient.userAgent;
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 12));
      await response.stream.drain<void>();
      final location = response.headers['location'];
      if (location == null || location.trim().isEmpty) return null;
      return uri.resolve(location.trim()).toString();
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  @override
  Future<Book?> importLink(String input) async {
    var text = input.trim();
    if (text.isEmpty) return null;
    var match = RegExp(r'(BV[0-9A-Za-z]{10})').firstMatch(text);
    if (match == null) {
      // b23.tv 短链先解析真实地址，再从中找 BV 号；失败就当作不匹配。
      final url = TextUtils.extractUrl(text);
      if (url != null) {
        final resolved = await _resolveShortLink(url);
        if (resolved != null) {
          text = resolved;
          match = RegExp(r'(BV[0-9A-Za-z]{10})').firstMatch(text);
        }
      }
    }
    if (match == null) return null;
    final bvid = match.group(1)!;
    final stub = Book.create(
      sourceId: id,
      rawId: bvid,
      title: 'B 站视频 $bvid',
      sourceUrl: 'https://www.bilibili.com/video/$bvid',
      extra: <String, dynamic>{'bvid': bvid},
    );
    return detail(stub);
  }
}
