import 'package:html/parser.dart' show parse;

import '../../models.dart';
import '../../services/http_client.dart';
import '../../services/text_utils.dart';
import '../source.dart';

/// CCTv's "听音" album source from ShunSources.
class ShunCctvAudioSource extends ContentSource {
  ShunCctvAudioSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  static const String _site = 'https://tv.cctv.com';
  static const String _listApi =
      'https://api.cntv.cn/newVideoset/getVideoAlbumListByPageIdTvty';
  static const String _searchApi =
      'https://search.cctv.com/m/if3g_search.php';
  static const String _service = 'https://api.cntv.cn';
  final AppHttpClient _http;

  @override
  String get id => 'shun_cctv_audio';

  @override
  String get name => '央视听音';

  @override
  String get description =>
      '央视网“听音”专辑与节目；播放节目视频的音频流，可能受版权限制。';

  @override
  String get group => '听书';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => const <String>['全部'];

  Map<String, String> get _headers => const <String, String>{
    'Referer': 'https://tv.cctv.com/ty/m/index.shtml',
  };

  static String _text(Object? value) => value == null ? '' : '$value'.trim();

  static int _int(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse('$value') ?? 0;
  }

  static dynamic _path(dynamic value, String path) {
    dynamic current = value;
    for (final String segment in path.split('.')) {
      if (current is Map) {
        current = current[segment];
      } else {
        return null;
      }
    }
    return current;
  }

  static List<dynamic> _list(dynamic json, String path) {
    final dynamic value = _path(json, path);
    return value is List ? value : const <dynamic>[];
  }

  String _albumId(Book book) {
    final String url = book.sourceUrl.isEmpty ? book.rawId : book.sourceUrl;
    final Match? match = RegExp(r'(VIDA[0-9A-Za-z]+)').firstMatch(url);
    if (match == null) throw Exception('无法识别央视听音专辑地址：$url');
    return match.group(1)!;
  }

  Book? _book(Map<dynamic, dynamic> item) {
    final String rawUrl = _text(item['PAGELINK']).isEmpty
        ? _text(item['url'])
        : _text(item['PAGELINK']);
    final String rawId = _text(item['ALBUMID']).isEmpty
        ? _text(item['id'])
        : _text(item['ALBUMID']);
    final String albumId = rawId.isEmpty
        ? RegExp(r'(VIDA[0-9A-Za-z]+)').firstMatch(rawUrl)?.group(1) ?? ''
        : rawId;
    String url = rawUrl
        .split('?')
        .first
        .replaceFirst('//tv.cctv.cn/', '//tv.cctv.com/');
    if (url.startsWith('//')) url = 'https:$url';
    final String bookUrl = url.isEmpty && albumId.isNotEmpty
        ? '$_site/$albumId.shtml'
        : url;
    final String rawTitle = _text(item['DRETITLE']).isEmpty
        ? _text(item['title'])
        : _text(item['DRETITLE']);
    final String title = TextUtils.stripHtml(rawTitle).trim();
    if (albumId.isEmpty || title.isEmpty || bookUrl.isEmpty) return null;
    final String rawCover = _text(item['IMAGELINK']).isEmpty
        ? _text(item['image']).isEmpty
              ? _text(item['image2'])
              : _text(item['image'])
        : _text(item['IMAGELINK']);
    final Uri? coverUri = Uri.tryParse(rawCover);
    return Book.create(
      sourceId: id,
      rawId: albumId,
      title: title,
      coverUrl: rawCover.isEmpty
          ? ''
          : coverUri != null && coverUri.hasScheme
          ? rawCover
          : Uri.parse(_site).resolve(rawCover).toString(),
      description: TextUtils.stripHtml(
        _text(item['DRECONTENT']).isEmpty
            ? _text(item['brief'])
            : _text(item['DRECONTENT']),
      ),
      sourceUrl: bookUrl,
      category: _text(item['CHANNEL']).isEmpty
          ? _text(item['sc'])
          : _text(item['CHANNEL']),
      extra: <String, dynamic>{
        'status': _text(item['CHANNEL']).isEmpty
            ? _text(item['sc'])
            : _text(item['CHANNEL']),
        'albumId': albumId,
      },
    );
  }

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String query = keyword.trim();
    if (query.isEmpty) return <Book>[];
    final Uri uri = Uri.parse(
      '$_searchApi?page=${page < 1 ? 1 : page}'
      '&qtext=${Uri.encodeQueryComponent(query)}'
      '&type=audio&sort=SCORE&pageSize=20&channel=',
    );
    final Map<String, dynamic> json = await _http.getJson(
      uri,
      extraHeaders: <String, String>{
        'Referer': 'https://search.cctv.com/m/search.php?type=audio',
      },
    );
    final Set<String> seen = <String>{};
    final List<Book> books = <Book>[];
    for (final dynamic raw in _list(json, 'list')) {
      if (raw is! Map) continue;
      final Book? book = _book(raw);
      if (book != null && seen.add(book.rawId)) books.add(book);
    }
    return books;
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final Uri uri = Uri.parse(
      '$_listApi?serviceId=tvty&n=20&p=${page < 1 ? 1 : page}',
    );
    final Map<String, dynamic> json = await _http.getJson(
      uri,
      extraHeaders: _headers,
    );
    return _list(json, 'data.list')
        .whereType<Map<dynamic, dynamic>>()
        .map(_book)
        .whereType<Book>()
        .toList();
  }

  @override
  Future<Book> detail(Book book) async {
    final String albumId = _albumId(book);
    final Uri infoUri = Uri.parse(
      '$_service/NewVideoset/getVideoAlbumInfo'
      '?id=${Uri.encodeQueryComponent(albumId)}&serviceId=tvcctv',
    );
    final Map<String, dynamic> infoJson = await _http.getJson(
      infoUri,
      extraHeaders: _headers,
    );
    final dynamic info = _path(infoJson, 'data');
    final List<Chapter> chapters = <Chapter>[];
    for (int mode = 0; mode <= 1 && chapters.isEmpty; mode++) {
      final String base =
          '$_service/NewVideo/getVideoListByAlbumIdNew'
          '?id=${Uri.encodeQueryComponent(albumId)}'
          '&serviceId=tvcctv&mode=$mode&pub=1&n=100&sort=asc&p=';
      for (int page = 1; page <= 50; page++) {
        final Map<String, dynamic> json = await _http.getJson(
          Uri.parse('$base$page'),
          extraHeaders: _headers,
        );
        final List<dynamic> episodes = _list(json, 'data.list');
        for (final dynamic raw in episodes) {
          if (raw is! Map) continue;
          final String guid = _text(raw['guid']);
          if (guid.isEmpty) continue;
          chapters.add(
            Chapter(
              id: guid,
              title: _text(raw['title']).isEmpty ? guid : _text(raw['title']),
              url: '${book.sourceUrl.split('?').first}?guid=$guid',
            ),
          );
        }
        final int total = _int(_path(json, 'data.total'));
        if (episodes.length < 100 || (total > 0 && chapters.length >= total)) {
          break;
        }
      }
    }
    if (info is! Map) throw Exception('央视听音没有返回专辑信息');
    return book.copyWith(
      title: _text(info['title']).isEmpty ? book.title : _text(info['title']),
      description: _text(info['brief']).isEmpty
          ? book.description
          : _text(info['brief']),
      coverUrl: _text(info['image']).isEmpty
          ? book.coverUrl
          : _text(info['image']),
      chapters: chapters,
      extra: <String, dynamic>{
        ...book.extra,
        if (chapters.isNotEmpty) 'status': '${chapters.length} 期',
      },
    );
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final Match? match = RegExp(
      r'[?&]guid=([0-9a-fA-F]+)',
    ).firstMatch(chapter.url ?? '');
    if (match == null) throw Exception('无法识别央视听音节目地址');
    final Map<String, dynamic> json = await _http.getJson(
      Uri.parse(
        'https://vdn.apps.cntv.cn/api/getHttpVideoInfo.do?pid=${match.group(1)}',
      ),
      extraHeaders: const <String, String>{'Referer': '$_site/'},
    );
    final String stream = _text(json['hls_url']);
    if (stream.isEmpty) {
      final String tip = _text(json['tip_msg']);
      throw Exception(
        '央视网没有提供这期节目的播放地址'
        '${tip.isEmpty ? '（可能有版权限制）' : '：$tip'}',
      );
    }
    return Playable(
      kind: PlayableKind.audio,
      url: stream,
      headers: const <String, String>{
        'Referer': '$_site/',
        'X-Media-Type': 'hls',
      },
      mimeType: 'application/vnd.apple.mpegurl',
    );
  }
}
