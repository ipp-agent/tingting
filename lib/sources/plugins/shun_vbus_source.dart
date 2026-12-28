import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../../models.dart';
import '../../services/http_client.dart';
import '../source.dart';

class ShunVbusSource extends ContentSource {
  ShunVbusSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  static const String _site = 'https://vbus.cc/';
  static const Map<String, String> _categoryPaths = <String, String>{
    '推荐': 'recommend',
    '最新': 'new',
    '最热': 'hot',
  };

  final AppHttpClient _http;

  @override
  String get id => 'shun_vbus';

  @override
  String get name => '声音巴士';

  @override
  String get description => '声音巴士公开节目目录。';

  @override
  String get group => '播客';

  @override
  bool get supportsSearch => false;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => _categoryPaths.keys.toList(growable: false);

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final String categoryName = category.trim().isEmpty
        ? _categoryPaths.keys.first
        : category.trim();
    final String? path = _categoryPaths[categoryName];
    if (path == null) throw Exception('$name 不支持分类：$categoryName');
    final int targetPage = page < 1 ? 1 : page;
    Uri uri = Uri.parse('$_site$path/1');
    for (int currentPage = 1; currentPage < targetPage; currentPage++) {
      final dom.Document previous = html_parser.parse(await _get(uri));
      final dom.Element? next = _nextPage(previous);
      final String href = next?.attributes['href'] ?? '';
      if (href.isEmpty) return <Book>[];
      uri = uri.resolve(href);
    }
    return _books(html_parser.parse(await _get(uri)));
  }

  List<Book> _books(dom.Document document) {
    final List<Book> books = <Book>[];
    final Set<String> seen = <String>{};
    for (final dom.Element item in document.querySelectorAll(
      '.program-list > li',
    )) {
      final dom.Element? link = item.querySelector('h3 > a[href]');
      final String title = link?.text.trim() ?? '';
      final String href = link?.attributes['href'] ?? '';
      if (title.isEmpty || href.isEmpty) continue;
      final Uri bookUri = Uri.parse(_site).resolve(href);
      if (!seen.add(bookUri.toString())) continue;
      final dom.Element? meta = item.querySelector('.program-meta');
      final List<String> authors =
          meta
              ?.querySelectorAll('a')
              .map((dom.Element anchor) => anchor.text.trim())
              .where((String value) => value.isNotEmpty)
              .toList() ??
          <String>[];
      books.add(
        Book.create(
          sourceId: id,
          rawId: bookUri.toString(),
          title: title,
          author: authors.join(', '),
          description: '',
          sourceUrl: bookUri.toString(),
        ),
      );
    }
    return books;
  }

  dom.Element? _nextPage(dom.Document document) {
    for (final dom.Element link in document.querySelectorAll(
      '.page-item > a[href]',
    )) {
      if (link.text.trim() == '下一页') return link;
    }
    return null;
  }

  @override
  Future<Book> detail(Book book) async {
    final String url = book.sourceUrl.isEmpty ? book.rawId : book.sourceUrl;
    final Uri uri = Uri.parse(url.replaceFirst('://www.vbus.cc', '://vbus.cc'));
    return book.copyWith(
      chapters: <Chapter>[
        Chapter(id: uri.toString(), title: '音频', url: uri.toString()),
      ],
    );
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final Uri uri = Uri.parse(
      (chapter.url ?? '').replaceFirst('://www.vbus.cc', '://vbus.cc'),
    );
    final dom.Document document = html_parser.parse(await _get(uri));
    final String audioUrl =
        document.querySelector('audio > source[src]')?.attributes['src'] ??
        document.querySelector('audio[src]')?.attributes['src'] ??
        '';
    if (audioUrl.isEmpty) throw Exception('$name 没有解析到音频地址');
    return Playable(
      kind: PlayableKind.audio,
      url: uri.resolve(audioUrl).toString(),
      mimeType: 'audio/mpeg',
    );
  }

  Future<String> _get(Uri uri) async {
    return _http.getText(uri, extraHeaders: <String, String>{'Referer': _site});
  }
}
