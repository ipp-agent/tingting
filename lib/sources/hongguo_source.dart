import 'dart:convert';

import '../models.dart';
import '../services/text_utils.dart';
import 'source.dart';

class HongguoIds {
  final String? seriesId;
  final String? chapterId;
  final String url;

  const HongguoIds({this.seriesId, this.chapterId, required this.url});
}

/// 红果数据源。
///
/// 红果没有面向开发者的公开 API，单集音视频还存在加密；
/// 本数据源只解析用户粘贴的公开分享链接，然后跳转官方页面播放。
/// 不解密、不绕过 VIP / DRM、不批量抓取。
class HongguoSource extends ContentSource {
  @override
  String get id => 'hongguo';

  @override
  String get name => '红果短剧';

  @override
  String get description => '解析公开分享链接并在红果官网打开；不解密、不绕过限制。';

  @override
  bool get supportsSearch => false;

  @override
  bool get supportsCatalog => false;

  @override
  bool get supportsImport => true;

  static HongguoIds parseLink(String input) {
    final text = input.trim();
    final url = TextUtils.extractUrl(text) ?? text;
    final uri = Uri.tryParse(url);
    if (uri == null) return HongguoIds(url: url);

    String? seriesId;
    String? chapterId;

    String? first(List<String> keys) {
      for (final key in keys) {
        final value = uri.queryParameters[key];
        if (value != null &&
            value.isNotEmpty &&
            RegExp(r'^\d{4,30}$').hasMatch(value)) {
          return value;
        }
      }
      return null;
    }

    seriesId = first(<String>['video_series_id', 'series_id']);
    chapterId = first(<String>[
      'vid',
      'share_toast_vid',
      'item_id',
      'chapter_id',
    ]);

    final playerMatch = RegExp(r'^/player/(\d{4,30})(?:/(\d{4,30}))?')
        .firstMatch(uri.path);
    if (playerMatch != null) {
      seriesId ??= playerMatch.group(1);
      chapterId ??= playerMatch.group(2);
    }

    final zlink = uri.queryParameters['zlink'];
    if (zlink != null && zlink.isNotEmpty) {
      final embedded = Uri.tryParse(Uri.decodeFull(zlink));
      if (embedded != null) {
        seriesId ??=
            _digits(embedded.queryParameters['video_series_id']) ??
            _digits(embedded.queryParameters['series_id']);
        chapterId ??=
            _digits(embedded.queryParameters['vid']) ??
            _digits(embedded.queryParameters['share_toast_vid']);
        final scheme = embedded.queryParameters['schemeParams'];
        if (scheme != null && scheme.isNotEmpty) {
          _readSchemeParams(scheme, (String? s, String? c) {
            seriesId ??= s;
            chapterId ??= c;
          });
        }
      }
    }

    final scheme = uri.queryParameters['schemeParams'];
    if (scheme != null && scheme.isNotEmpty) {
      _readSchemeParams(scheme, (String? s, String? c) {
        seriesId ??= s;
        chapterId ??= c;
      });
    }

    if ((chapterId ?? '').isEmpty) {
      final report = uri.queryParameters['report_params'];
      if (report != null && report.isNotEmpty) {
        try {
          final decoded = jsonDecode(Uri.decodeFull(report)) as Map;
          chapterId = _digits('${decoded['content_id'] ?? ''}');
        } catch (_) {
          // 分享链格式变化，保持空即可。
        }
      }
    }

    return HongguoIds(
      seriesId: seriesId?.isEmpty == true ? null : seriesId,
      chapterId: chapterId?.isEmpty == true ? null : chapterId,
      url: url,
    );
  }

  static String? _digits(String? value) {
    if (value == null) return null;
    final clean = value.trim();
    return RegExp(r'^\d{4,30}$').hasMatch(clean) ? clean : null;
  }

  static void _readSchemeParams(
    String raw,
    void Function(String? series, String? chapter) assign,
  ) {
    try {
      final decoded = jsonDecode(Uri.decodeFull(raw)) as Map;
      assign(
        _digits('${decoded['video_id'] ?? decoded['video_series_id'] ?? ''}'),
        _digits('${decoded['vid'] ?? decoded['share_toast_vid'] ?? ''}'),
      );
    } catch (_) {
      // 忽略非法 JSON。
    }
  }

  /// 只有红果官方域名（host 含 hongguo / hongduanju）才允许被当作红果链接导入，
  /// 避免任意带 vid/item_id 或 /player/ 路径的链接被本数据源抢走。
  static bool _isOfficialHost(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    if (host.isEmpty) return false;
    return host.contains('hongguo') || host.contains('hongduanju');
  }

  String _officialUrl(HongguoIds ids) {
    if (ids.seriesId != null && ids.chapterId != null) {
      return 'https://hongguoduanju.com/player/${ids.seriesId}/${ids.chapterId}';
    }
    if (ids.seriesId != null) {
      return 'https://hongguoduanju.com/detail?series_id=${ids.seriesId}';
    }
    return ids.url;
  }

  @override
  Future<Book?> importLink(String input) async {
    final ids = parseLink(input);
    if (!_isOfficialHost(ids.url)) return null;
    if (ids.seriesId == null && ids.chapterId == null) return null;
    final official = _officialUrl(ids);
    final rawId = ids.seriesId ?? ids.chapterId ?? official;
    final label = ids.seriesId ?? ids.chapterId ?? '';
    return Book.create(
      sourceId: id,
      rawId: rawId,
      title: '红果短剧 $label',
      author: '红果短剧官网',
      description: '这是从你粘贴的公开分享链接导入的条目。点击播放会在浏览器打开红果官网。',
      sourceUrl: official,
      category: '短剧',
      chapters: <Chapter>[
        Chapter(
          id: ids.chapterId ?? 'official',
          title: '在红果官网打开（试看）',
          url: official,
          extra: <String, dynamic>{
            'seriesId': ids.seriesId,
            'chapterId': ids.chapterId,
          },
        ),
      ],
      extra: <String, dynamic>{
        'seriesId': ids.seriesId,
        'chapterId': ids.chapterId,
        'originalUrl': ids.url,
      },
    );
  }

  @override
  Future<Book> detail(Book book) async => book;

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final url = chapter.url ?? book.sourceUrl;
    if (url.isEmpty) throw Exception('没有可打开的红果链接');
    return Playable(kind: PlayableKind.external, url: url);
  }
}
