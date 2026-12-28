import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

import '../../models.dart';
import '../../services/http_client.dart';
import '../source.dart';

/// Native implementation for the shared page-bar CMS used by ShunSources.
class ShunPageBarSource extends ContentSource {
  ShunPageBarSource({
    required this.id,
    required this.name,
    required this.site,
    required this.description,
    this.categoryPaths = const <String, String>{},
    AppHttpClient? httpClient,
  }) : _http = httpClient ?? AppHttpClient();

  final AppHttpClient _http;
  @override
  final String id;
  @override
  final String name;
  final String site;
  @override
  final String description;
  final Map<String, String> categoryPaths;

  @override
  String get group => '听书';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => categoryPaths.isEmpty
      ? const <String>['首页']
      : categoryPaths.keys.toList(growable: false);

  Map<String, String> _headers({String referer = ''}) => <String, String>{
    'User-Agent': AppHttpClient.userAgent,
    if (referer.isNotEmpty) 'Referer': referer,
  };

  Future<Document> _document(Uri uri, {String referer = ''}) async {
    final String html = await _http.getText(
      uri,
      extraHeaders: _headers(referer: referer),
    );
    if (html.trim().isEmpty) throw Exception('$name 返回了空页面');
    return parse(html);
  }

  Uri _absolute(Uri base, String href) {
    final Uri? value = Uri.tryParse(href.trim());
    if (value == null || href.trim().isEmpty) {
      throw Exception('$name 返回了无效链接');
    }
    return value.hasScheme ? value : base.resolveUri(value);
  }

  List<Book> _books(Document document, Uri page, {String category = ''}) {
    final List<Book> books = <Book>[];
    final Set<String> seen = <String>{};
    for (final Element item in document.querySelectorAll('.row3.row-b > li')) {
      final Element? link = item.querySelector(
        '.style-img.clearfix > section > h2 > a',
      );
      final String title = link?.text.trim() ?? '';
      final String href = link?.attributes['href'] ?? '';
      if (title.isEmpty || href.isEmpty) continue;
      final Uri bookUri = _absolute(page, href);
      if (!seen.add(bookUri.toString())) continue;
      final Element? cover = item.querySelector(
        '.style-img.clearfix > .img-80.fl.mr15 > span > img',
      );
      final Element? author = item.querySelector(
        '.style-img.clearfix > section > h2 > span',
      );
      final Element? intro = item.querySelector(
        '.style-img.clearfix > section > .f-gray.mb10.f-12',
      );
      final String imageUrl = _image(cover);
      books.add(
        Book.create(
          sourceId: id,
          rawId: bookUri.toString(),
          title: title,
          author: author?.text.trim() ?? '',
          coverUrl: imageUrl.isEmpty
              ? ''
              : _absolute(page, imageUrl).toString(),
          description: intro?.text.trim() ?? '',
          sourceUrl: bookUri.toString(),
          category: category,
        ),
      );
    }
    return books;
  }

  String _image(Element? image) {
    final String raw =
        image?.attributes['data-src'] ??
        image?.attributes['data-original'] ??
        image?.attributes['src'] ??
        '';
    return raw.trim();
  }

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String query = keyword.trim();
    if (query.isEmpty) return <Book>[];
    final Uri uri = Uri.parse(
      '${site}search.php?page=${page < 1 ? 1 : page}'
      '&searchword=${Uri.encodeQueryComponent(query)}&searchtype=',
    );
    final Document document = await _document(uri, referer: site);
    return _books(document, uri);
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final String path = categoryPaths[category.trim()] ?? '';
    if (category.trim().isNotEmpty &&
        category.trim() != '首页' &&
        path.isEmpty) {
      throw Exception('$name 不支持分类：${category.trim()}');
    }
    Uri uri = Uri.parse(path.isEmpty ? site : '$site$path');
    final int targetPage = page < 1 ? 1 : page;
    for (int currentPage = 1; currentPage < targetPage; currentPage++) {
      final Document previous = await _document(uri, referer: site);
      final Element? next = _nextPage(previous);
      final String href = next?.attributes['href'] ?? '';
      if (href.isEmpty) return <Book>[];
      uri = _absolute(uri, href);
    }
    final Document document = await _document(uri, referer: site);
    return _books(document, uri, category: category.trim());
  }

  Element? _nextPage(Document document) {
    for (final Element link in document.querySelectorAll(
      '.pagebar.ta-c.mb15 a',
    )) {
      final String text = link.text.trim();
      if (text == '››' || text == '下一页' || text == '下页') return link;
    }
    return null;
  }

  @override
  Future<Book> detail(Book book) async {
    final Uri uri = Uri.parse(
      book.sourceUrl.isEmpty ? book.rawId : book.sourceUrl,
    );
    final Document document = await _document(uri, referer: site);
    final List<Chapter> chapters = <Chapter>[];
    for (final Element link in document.querySelectorAll(
      '.ul-36.clearfix li a',
    )) {
      final String title = link.text.trim();
      final String href = link.attributes['href'] ?? '';
      if (title.isEmpty || href.isEmpty) continue;
      final Uri chapterUri = _absolute(uri, href);
      chapters.add(
        Chapter(
          id: chapterUri.toString(),
          title: title,
          url: chapterUri.toString(),
        ),
      );
    }
    if (chapters.isEmpty) throw Exception('$name 没有解析到章节');
    final List<Element> paragraphs = document.querySelectorAll(
      '.style-img.clearfix.pd10 > section p',
    );
    final String intro = paragraphs.length > 4 ? paragraphs[4].text.trim() : '';
    return book.copyWith(
      chapters: chapters,
      description: intro.isEmpty ? book.description : intro,
    );
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final String pageUrl = chapter.url ?? '';
    final Uri uri = Uri.parse(pageUrl);
    final String html = await _http.getText(
      uri,
      extraHeaders: _headers(referer: book.sourceUrl),
    );
    final Match? match = RegExp(
      r'''var\s+now\s*=\s*["']([^"']+)["']''',
    ).firstMatch(html);
    String audioUrl = '';
    if (match != null) {
      final String escaped = match.group(1)!;
      try {
        audioUrl = jsonDecode('"${escaped.replaceAll('"', r'\"')}"') as String;
      } on FormatException {
        audioUrl = escaped.replaceAll(r'\/', '/');
      }
    }
    if (audioUrl.isEmpty) {
      final Document document = parse(html);
      audioUrl =
          document
              .querySelector('audio[src], audio source[src]')
              ?.attributes['src'] ??
          '';
    }
    if (audioUrl.isEmpty) throw Exception('$name 没有解析到音频地址');
    final Uri absoluteAudio = _absolute(uri, audioUrl);
    return Playable(
      kind: PlayableKind.audio,
      url: absoluteAudio.toString(),
      mimeType: 'audio/mpeg',
      headers: _headers(referer: site),
    );
  }
}
