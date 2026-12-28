import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../../models.dart';
import '../../services/http_client.dart';
import '../source.dart';

class ShunPingshu5Source extends ContentSource {
  ShunPingshu5Source({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  static const String _site = 'http://www.pingshu5.net/';
  static const Map<String, String> _categoryPaths = <String, String>{
    '单田芳': 'pbook/',
    '袁阔成': 'ykc/',
    '刘兰芳': 'llf/',
    '连丽如': 'llr/',
  };

  final AppHttpClient _http;

  @override
  String get id => 'shun_pingshu5';

  @override
  String get name => '单田芳评书网';

  @override
  String get description => '单田芳、袁阔成、刘兰芳、连丽如评书分类目录。';

  @override
  String get group => '评书';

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
    final Uri uri = Uri.parse('$_site$path');
    final dom.Document document = html_parser.parse(await _get(uri));
    final List<Book> books = <Book>[];
    final Set<String> seen = <String>{};
    for (final dom.Element item in document.querySelectorAll(
      '.pop-books2 > ul > li',
    )) {
      final dom.Element? titleLink = item.querySelector('.caption > a[href]');
      final String title = titleLink?.text.trim() ?? '';
      final String href = titleLink?.attributes['href'] ?? '';
      if (title.isEmpty || href.isEmpty) continue;
      final Uri bookUri = uri.resolve(href);
      if (!seen.add(bookUri.toString())) continue;
      final String image = item.querySelector('img')?.attributes['src'] ?? '';
      books.add(
        Book.create(
          sourceId: id,
          rawId: bookUri.toString(),
          title: title,
          coverUrl: image.isEmpty ? '' : uri.resolve(image).toString(),
          description:
              item.querySelector('.caption > span')?.text.trim() ?? '',
          sourceUrl: bookUri.toString(),
          category: categoryName,
        ),
      );
    }
    return books;
  }

  @override
  Future<Book> detail(Book book) async {
    final Uri uri = Uri.parse(
      book.sourceUrl.isEmpty ? book.rawId : book.sourceUrl,
    );
    final dom.Document document = html_parser.parse(await _get(uri));
    final List<Chapter> chapters = <Chapter>[];
    for (final dom.Element anchor in document.querySelectorAll(
      '.book-list > ul > li > a[href]',
    )) {
      final String title = anchor.text.trim();
      final String href = anchor.attributes['href'] ?? '';
      if (title.isEmpty || href.isEmpty) continue;
      final Uri chapterUri = uri.resolve(href);
      chapters.add(
        Chapter(
          id: chapterUri.toString(),
          title: title,
          url: chapterUri.toString(),
        ),
      );
    }
    if (chapters.isEmpty) throw Exception('$name 没有解析到章节');
    return book.copyWith(chapters: chapters);
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final Uri uri = Uri.parse(chapter.url ?? '');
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
    return _http.getText(
      uri,
      extraHeaders: <String, String>{'Referer': _site},
    );
  }
}
