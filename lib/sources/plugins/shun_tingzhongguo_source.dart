import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../../models.dart';
import '../../services/http_client.dart';
import '../source.dart';

class ShunTingZhongguoSource extends ContentSource {
  ShunTingZhongguoSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  static const String _site = 'https://m.i275.com';
  final AppHttpClient _http;
  final Map<String, String> _cookies = <String, String>{};

  @override
  String get id => 'shun_tingzhongguo';

  @override
  String get name => '听中国';

  @override
  String get description => '最近上架、站内搜索和章节目录；只播放页面可直接解析的音频地址。';

  @override
  String get group => '听书';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => true;

  @override
  List<String> get categories => const <String>['最近上架'];

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String query = keyword.trim();
    if (query.isEmpty) return <Book>[];
    final Uri uri = Uri.parse('$_site/search.php').replace(
      queryParameters: <String, String>{
        'q': query,
        'page': '${page < 1 ? 1 : page}',
      },
    );
    return _parseBooks(
      html_parser.parse(await _getText(uri)),
      uri,
      searchResults: true,
    );
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    if (page > 1) return <Book>[];
    if (category.trim().isNotEmpty && category.trim() != categories.single) {
      throw Exception('$name 不支持分类：${category.trim()}');
    }
    final Uri uri = Uri.parse('$_site/');
    return _parseBooks(html_parser.parse(await _getText(uri)), uri);
  }

  @override
  Future<Book?> importLink(String input) async {
    final Match? match = RegExp(
      r'https?://m\.i275\.com/book/(\d+)\.html',
    ).firstMatch(input);
    if (match == null) return null;
    final String bookId = match.group(1)!;
    return Book.create(
      sourceId: id,
      rawId: bookId,
      title: '听中国 $bookId',
      sourceUrl: '$_site/book/$bookId.html',
    );
  }

  @override
  Future<Book> detail(Book book) async {
    final Uri uri = Uri.parse(
      book.sourceUrl.isEmpty
          ? '$_site/book/${book.rawId}.html'
          : book.sourceUrl,
    );
    final dom.Document document = html_parser.parse(await _getText(uri));
    final List<Chapter> chapters = <Chapter>[];
    for (final dom.Element anchor in document.querySelectorAll(
      "a[id^='chapter-pos-'][href]",
    )) {
      final List<dom.Element> spans = anchor.querySelectorAll('span');
      final String title = spans.length > 1
          ? spans[1].text.trim()
          : anchor.text.trim();
      final String href = anchor.attributes['href'] ?? '';
      if (href.isEmpty) continue;
      final Uri chapterUri = uri.resolve(href);
      chapters.add(
        Chapter(
          id: chapterUri.toString(),
          title: title.isEmpty ? chapterUri.pathSegments.last : title,
          url: chapterUri.toString(),
        ),
      );
    }
    return book.copyWith(
      title: document.querySelector('h1')?.text.trim().isNotEmpty == true
          ? document.querySelector('h1')!.text.trim()
          : book.title,
      author: _field(document.body ?? document.documentElement!, '作者'),
      description:
          document.querySelector('p.leading-relaxed')?.text.trim() ??
          book.description,
      coverUrl: _absolute(
        uri,
        document.querySelector('.shadow-lg img')?.attributes['src'] ?? '',
      ),
      chapters: chapters,
    );
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final Uri playUri = Uri.parse(chapter.url ?? '');
    if (playUri.host != Uri.parse(_site).host) {
      throw Exception('$name 章节地址无效');
    }
    final Match? match = RegExp(r'/play/(\d+)/').firstMatch(playUri.path);
    final Uri bookUri = match == null
        ? Uri.parse(book.sourceUrl.isEmpty ? '$_site/' : book.sourceUrl)
        : Uri.parse('$_site/book/${match.group(1)}.html');
    await _getText(bookUri);
    final String html = await _getText(playUri, referer: bookUri);
    final Match? matchAudio = RegExp(
      r'audio\s*:\s*\[\s*\{[\s\S]*?url\s*:\s*"([^"]+)"',
    ).firstMatch(html);
    if (matchAudio == null) {
      throw Exception('$name 播放页没有公开音频地址，当前无法播放此章节');
    }
    final String audioUrl =
        html_parser.parseFragment(matchAudio.group(1)!).text?.trim() ?? '';
    if (audioUrl.startsWith('lrts\$')) {
      return _resolveLrts(audioUrl);
    }
    final Uri? audio = Uri.tryParse(audioUrl);
    if (audio == null ||
        (audio.scheme != 'http' && audio.scheme != 'https') ||
        audio.host.isEmpty) {
      throw Exception('$name 没有提供可直接播放的音频地址');
    }
    return Playable(
      kind: PlayableKind.audio,
      url: audio.toString(),
      headers: <String, String>{'Referer': bookUri.toString()},
    );
  }

  Future<Playable> _resolveLrts(String placeholder) async {
    final List<String> parts = placeholder.substring(5).split('#');
    if (parts.length < 3) throw Exception('$name 的懒人听书音频地址无效');
    final Uri uri = Uri.parse('https://m.lrts.me/ajax/getPlayPath').replace(
      queryParameters: <String, String>{
        'entityId': parts[0],
        'entityType': '3',
        'opType': '1',
        'sections': '[${parts[2]}]',
        'type': '0',
      },
    );
    final Map<String, dynamic> response = await _http.getJson(uri);
    final dynamic list = response['list'];
    final dynamic first = list is List && list.isNotEmpty ? list.first : null;
    final dynamic path = first is Map<dynamic, dynamic> ? first['path'] : null;
    final Uri? audio = Uri.tryParse(path?.toString() ?? '');
    if (audio == null ||
        (audio.scheme != 'http' && audio.scheme != 'https') ||
        audio.host.isEmpty) {
      throw Exception('$name 这集来自懒人听书，免费接口没有返回音频');
    }
    return Playable(kind: PlayableKind.audio, url: audio.toString());
  }

  List<Book> _parseBooks(
    dom.Document document,
    Uri page, {
    bool searchResults = false,
  }) {
    final String selector = searchResults
        ? ".divide-y > a[href*='/book/']"
        : ".grid > a[href*='/book/']";
    final List<Book> books = <Book>[];
    final Set<String> seen = <String>{};
    for (final dom.Element anchor in document.querySelectorAll(selector)) {
      final String href = anchor.attributes['href'] ?? '';
      final Uri bookUri = page.resolve(href);
      final Match? match = RegExp(
        r'/book/(\d+)\.html',
      ).firstMatch(bookUri.path);
      final String title = searchResults
          ? anchor.querySelector('h3')?.text.trim() ?? ''
          : anchor.querySelector('.p-2 > div')?.text.trim() ?? '';
      if (match == null || title.isEmpty || !seen.add(match.group(1)!)) {
        continue;
      }
      final String cover = _absolute(
        page,
        anchor.querySelector('img')?.attributes['src'] ?? '',
      );
      final List<dom.Element> paragraphs = anchor.querySelectorAll('p');
      final String intro = searchResults && paragraphs.isNotEmpty
          ? paragraphs.last.text.trim()
          : '';
      books.add(
        Book.create(
          sourceId: id,
          rawId: match.group(1)!,
          title: title,
          coverUrl: cover,
          author: _field(anchor, '作者'),
          description: intro,
          sourceUrl: bookUri.toString(),
        ),
      );
    }
    return books;
  }

  static String _field(dom.Element root, String label) {
    for (final dom.Element paragraph in root.querySelectorAll('p')) {
      if (!paragraph.text.trim().startsWith('$label：')) continue;
      return paragraph.querySelector('span')?.text.trim() ??
          paragraph.text.trim().replaceFirst('$label：', '').trim();
    }
    return '';
  }

  static String _absolute(Uri base, String value) =>
      value.isEmpty ? '' : base.resolve(value).toString();

  Future<String> _getText(Uri uri, {Uri? referer}) async {
    final Map<String, String> headers = <String, String>{
      'Referer': (referer ?? Uri.parse('$_site/')).toString(),
      if (_cookies.isNotEmpty)
        'Cookie': _cookies.entries
            .map(
              (MapEntry<String, String> entry) => '${entry.key}=${entry.value}',
            )
            .join('; '),
    };
    final response = await _http.get(uri, extraHeaders: headers);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}: ${uri.host}');
    }
    _captureCookies(response.headers['set-cookie']);
    return _http.decodeBody(
      response.bodyBytes,
      contentType: response.headers['content-type'],
    );
  }

  void _captureCookies(String? header) {
    if (header == null || header.isEmpty) return;
    for (final String cookie in header.split(
      RegExp(r',\s*(?=[^;,=\s]+=[^;,]+)'),
    )) {
      final String pair = cookie.split(';').first.trim();
      final int separator = pair.indexOf('=');
      if (separator <= 0) continue;
      _cookies[pair.substring(0, separator)] = pair.substring(separator + 1);
    }
  }
}
