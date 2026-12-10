import '../models.dart';
import '../services/http_client.dart';
import '../services/text_utils.dart';
import 'source.dart';

/// LibriVox 公共领域有声书。
///
/// 官方公开 API：`/api/feed/audiobooks` 支持 q 关键词搜索，
/// `extended=1` 返回每本书的分段（sections）与可直接播放的 MP3 地址。
class LibriVoxSource extends ContentSource {
  LibriVoxSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  final AppHttpClient _http;

  static const String _api = 'https://librivox.org/api/feed/audiobooks';
  static const String _site = 'https://librivox.org';

  @override
  String get id => 'librivox';

  @override
  String get name => 'LibriVox 公共有声书';

  @override
  String get description => '公共领域英文有声书，可直接播放 MP3；无需登录。';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => const <String>[
    'fiction',
    'mystery',
    'poetry',
    'history',
    'children',
  ];

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final kw = keyword.trim();
    if (kw.isEmpty) return <Book>[];
    final json = await _http.getJson(
      Uri.parse(_api).replace(
        queryParameters: <String, String>{
          'q': kw,
          'format': 'json',
          'limit': '20',
          'offset': '${(page - 1) * 20}',
        },
      ),
    );
    final books = json['books'];
    if (books is! List) return <Book>[];
    return books
        .whereType<Map<String, dynamic>>()
        .map((Map<String, dynamic> item) => _bookFromItem(item))
        .where((Book book) => book.rawId.isNotEmpty && book.title.isNotEmpty)
        .toList();
  }

  Book _bookFromItem(Map<String, dynamic> item) {
    final rawId = '${item['id'] ?? ''}';
    final author = _authors(item['authors']);
    final language = '${item['language'] ?? ''}';
    final total = item['totaltimesecs'];
    final sections = item['num_sections'];
    final desc = StringBuffer(
      TextUtils.stripHtml('${item['description'] ?? ''}'),
    );
    if ('$sections'.isNotEmpty) {
      if (desc.length > 0) desc.write('\n');
      desc.write('共 $sections 段');
    }
    if (total != null && int.tryParse('$total') != null) {
      desc.write(
        '  时长 ${TextUtils.formatDuration(Duration(seconds: int.parse('$total')))}',
      );
    }
    return Book.create(
      sourceId: id,
      rawId: rawId,
      title: '${item['title'] ?? ''}',
      author: author,
      description: desc.toString(),
      sourceUrl: '${item['url_librivox'] ?? _site}',
      category: language.isEmpty ? '公共领域' : language,
      extra: <String, dynamic>{'sections': sections},
    );
  }

  static String _authors(dynamic raw) {
    if (raw is! List) return '';
    return raw
        .whereType<Map<String, dynamic>>()
        .map(
          (Map<String, dynamic> a) =>
              '${a['first_name'] ?? ''} ${a['last_name'] ?? ''}'.trim(),
        )
        .where((String name) => name.isNotEmpty)
        .join(', ');
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) {
    final keyword = category.trim().isEmpty ? 'fiction' : category.trim();
    return search(keyword, page: page);
  }

  @override
  Future<Book> detail(Book book) async {
    if (book.chapters.isNotEmpty) return book;
    final json = await _http.getJson(
      Uri.parse(_api).replace(
        queryParameters: <String, String>{
          'id': book.rawId,
          'format': 'json',
          'extended': '1',
        },
      ),
    );
    final books = json['books'];
    if (books is! List || books.isEmpty) return book;
    final raw = books.first;
    if (raw is! Map) return book;

    final chapters = <Chapter>[];
    final sections = raw['sections'];
    if (sections is List) {
      for (final section in sections.whereType<Map<String, dynamic>>()) {
        final listenUrl = '${section['listen_url'] ?? ''}';
        if (listenUrl.isEmpty) continue;
        final playtime = '${section['playtime'] ?? ''}';
        final seconds =
            int.tryParse(playtime) ??
            int.tryParse(TextUtils.parseDuration(playtime));
        final rawTitle = '${section['title'] ?? ''}';
        chapters.add(
          Chapter(
            id: '${section['id'] ?? chapters.length}',
            title: rawTitle.isEmpty
                ? 'Section ${chapters.length + 1}'
                : rawTitle,
            url: listenUrl,
            duration: seconds == null ? null : Duration(seconds: seconds),
            extra: <String, dynamic>{
              'sectionNumber': section['section_number'],
            },
          ),
        );
      }
    }

    String description = book.description;
    final intro = '${raw['description'] ?? ''}';
    if (intro.isNotEmpty) description = TextUtils.stripHtml(intro);
    final rawUrl = raw['url_librivox'];
    final sourceUrl = rawUrl is String && rawUrl.isNotEmpty
        ? rawUrl
        : book.sourceUrl;
    return book.copyWith(
      author: _authors(raw['authors']).isEmpty
          ? book.author
          : _authors(raw['authors']),
      description: description,
      sourceUrl: sourceUrl,
      chapters: chapters,
    );
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final url = chapter.url ?? '';
    if (url.isEmpty) throw Exception('该章节没有可播放的音频地址');
    return Playable(kind: PlayableKind.audio, url: url, mimeType: 'audio/mpeg');
  }
}
