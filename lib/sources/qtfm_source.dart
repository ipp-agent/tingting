import 'dart:convert';

import '../models.dart';
import '../services/http_client.dart';
import '../services/text_utils.dart';
import 'source.dart';

/// 蜻蜓FM数据源。
///
/// 网页端（m.qtfm.cn）会把搜索结果与专辑目录以 SSR 形式写进
/// `window.__initStores=` JSON，这里直接解析该 JSON，不依赖私有接口。
/// 播放：免费节目读取节目页里的公开 audioUrl；付费节目跳官方页。
class QtfmSource extends ContentSource {
  QtfmSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  final AppHttpClient _http;

  static const String _site = 'https://m.qtfm.cn';

  Map<String, String> get _headers => <String, String>{'Referer': '$_site/'};

  @override
  String get id => 'qtfm';

  @override
  String get name => '蜻蜓FM';

  @override
  String get description => '解析网页端公开的搜索/专辑数据，免费节目优先播放公开音频，付费内容跳官方页。';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => true;

  @override
  List<String> get categories => const <String>[
    '有声小说',
    '相声评书',
    '历史',
    '人文',
    '儿童故事',
  ];

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final kw = keyword.trim();
    if (kw.isEmpty || page > 1) return <Book>[];
    final html = await _http.getText(
      Uri.parse('$_site/search/all/${Uri.encodeComponent(kw)}/'),
      extraHeaders: _headers,
    );
    final stores = _extractInitStores(html);
    final searchStore = stores?['SearchStore'];
    if (searchStore is! Map) return <Book>[];
    final channels = searchStore['channels'];
    final data = channels is Map ? channels['data'] : null;
    if (data is! List) return <Book>[];
    return data
        .whereType<Map<String, dynamic>>()
        .map((Map<String, dynamic> item) => _bookFromItem(item))
        .where((Book book) => book.rawId.isNotEmpty && book.title.isNotEmpty)
        .toList();
  }

  Book _bookFromItem(Map<String, dynamic> item) {
    final rawId = '${item['id'] ?? ''}';
    final count = item['program_count'] ?? item['programCount'] ?? '';
    final desc = TextUtils.stripHtml('${item['description'] ?? ''}');
    final buffer = StringBuffer(desc);
    if ('$count'.isNotEmpty) {
      if (buffer.length > 0) buffer.write('\n');
      buffer.write('共 $count 集');
    }
    return Book.create(
      sourceId: id,
      rawId: rawId,
      title: '${item['title'] ?? ''}',
      author: '${item['podcaster'] ?? ''}',
      coverUrl: TextUtils.fixUrl('${item['cover'] ?? ''}'),
      description: buffer.toString(),
      sourceUrl: '$_site/vchannels/$rawId',
      category: '专辑',
      extra: <String, dynamic>{'programCount': count},
    );
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) {
    final keyword = category.trim().isEmpty ? '有声小说' : category.trim();
    return search(keyword, page: page);
  }

  @override
  Future<Book> detail(Book book) async {
    if (book.chapters.isNotEmpty) return book;
    final html = await _http.getText(
      Uri.parse('$_site/vchannels/${book.rawId}'),
      extraHeaders: _headers,
    );
    final stores = _extractInitStores(html);
    final store = stores?['VChannelStore'];
    if (store is! Map) return book;
    final channel = store['channel'];
    final programs = store['programs'];
    final items = programs is Map ? programs['items'] : null;

    final chapters = <Chapter>[];
    if (items is List) {
      for (final raw in items.whereType<Map<String, dynamic>>()) {
        final programId = '${raw['programId'] ?? ''}';
        if (programId.isEmpty) continue;
        final free = raw['isFree'] == true;
        final title = '${raw['title'] ?? ''}';
        chapters.add(
          Chapter(
            id: programId,
            title: free || title.isEmpty ? title : '$title [付费]',
            url: '$_site/vchannels/${book.rawId}/programs/$programId',
            duration: raw['duration'] == null
                ? null
                : Duration(seconds: int.tryParse('${raw['duration']}') ?? 0),
            extra: <String, dynamic>{'programId': programId, 'isFree': free},
          ),
        );
      }
    }

    String title = book.title;
    String cover = book.coverUrl;
    String description = book.description;
    if (channel is Map) {
      final channelTitle = '${channel['title'] ?? ''}';
      if (channelTitle.isNotEmpty) title = channelTitle;
      final channelCover = '${channel['cover'] ?? ''}';
      if (channelCover.isNotEmpty) cover = TextUtils.fixUrl(channelCover);
      final intro = '${channel['description'] ?? ''}';
      if (intro.isNotEmpty) description = TextUtils.stripHtml(intro);
    }

    return book.copyWith(
      title: title,
      coverUrl: cover,
      description: description,
      chapters: chapters,
    );
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final programId = '${chapter.extra['programId'] ?? chapter.id}';
    final pageUrl = '$_site/vchannels/${book.rawId}/programs/$programId';
    try {
      final html = await _http.getText(
        Uri.parse(pageUrl),
        extraHeaders: _headers,
      );
      final stores = _extractInitStores(html);
      final store = stores?['ProgramStore'];
      final info = store is Map ? store['programInfo'] : null;
      if (info is Map) {
        final audio = '${info['audioUrl'] ?? ''}';
        final sale = '${info['saleStatus'] ?? ''}'.toLowerCase();
        if (audio.isNotEmpty && (sale.isEmpty || sale == 'free')) {
          return Playable(kind: PlayableKind.audio, url: audio);
        }
      }
    } catch (_) {
      // 拿不到节目数据时回退到官方页。
    }
    return Playable(kind: PlayableKind.external, url: pageUrl);
  }

  @override
  Future<Book?> importLink(String input) async {
    final url = TextUtils.extractUrl(input);
    if (url == null) return null;
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.host.toLowerCase().endsWith('qtfm.cn')) return null;
    final match = RegExp(r'/vchannels/(\d+)').firstMatch(uri.path);
    if (match == null) return null;
    final rawId = match.group(1)!;
    return detail(
      Book.create(
        sourceId: id,
        rawId: rawId,
        title: '蜻蜓FM 专辑 $rawId',
        sourceUrl: '$_site/vchannels/$rawId',
      ),
    );
  }

  /// 从 SSR 页面提取 `window.__initStores=` 后面的 JSON 对象。
  static Map<String, dynamic>? _extractInitStores(String html) {
    const marker = 'window.__initStores=';
    final index = html.indexOf(marker);
    if (index < 0) return null;
    final start = index + marker.length;
    var depth = 0;
    var inString = false;
    var escaping = false;
    for (var i = start; i < html.length; i++) {
      final code = html.codeUnitAt(i);
      if (inString) {
        if (escaping) {
          escaping = false;
        } else if (code == 0x5C) {
          escaping = true;
        } else if (code == 0x22) {
          inString = false;
        }
        continue;
      }
      if (code == 0x22) {
        inString = true;
      } else if (code == 0x7B) {
        depth++;
      } else if (code == 0x7D) {
        depth--;
        if (depth == 0) {
          try {
            final decoded = jsonDecode(html.substring(start, i + 1));
            return decoded is Map<String, dynamic> ? decoded : null;
          } catch (_) {
            return null;
          }
        }
      }
    }
    return null;
  }
}
