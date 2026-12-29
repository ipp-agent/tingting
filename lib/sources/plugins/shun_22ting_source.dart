import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../../models.dart';
import '../../services/http_client.dart';
import '../source.dart';

class Shun22TingSource extends ContentSource {
  Shun22TingSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  static const String _site = 'https://22ting.com/';
  final AppHttpClient _http;

  @override
  String get id => 'shun_22ting';

  @override
  String get name => '一夜幻听';

  @override
  String get description => '有声书搜索与播放；站点可能要求人工验证码，遇到验证页时暂不能继续。';

  @override
  String get group => '听书';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => const <String>['首页'];

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String query = keyword.trim();
    if (query.isEmpty) return <Book>[];
    final Uri uri = Uri.parse(_site).replace(
      queryParameters: <String, String>{
        'page': '${page < 1 ? 1 : page}',
        'searchword': query,
        'searchtype': '',
      },
      path: '/search.php',
    );
    return _parseBooks(html_parser.parse(await _get(uri)), uri);
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    if (category.trim().isNotEmpty && category.trim() != '首页') {
      throw Exception('$name 暂不支持分类：${category.trim()}');
    }
    Uri uri = Uri.parse(_site);
    final int targetPage = page < 1 ? 1 : page;
    for (int currentPage = 1; currentPage < targetPage; currentPage++) {
      final dom.Document previous = html_parser.parse(await _get(uri));
      final String href = _nextPage(previous)?.attributes['href'] ?? '';
      if (href.isEmpty) return <Book>[];
      uri = uri.resolve(href);
    }
    return _parseBooks(html_parser.parse(await _get(uri)), uri);
  }

  List<Book> _parseBooks(dom.Document document, Uri page) {
    final List<Book> books = <Book>[];
    final Set<String> seen = <String>{};
    for (final dom.Element item in document.querySelectorAll('.row-b > li')) {
      final dom.Element? link = item.querySelector(
        '.clearfix > section > .mb5 > a[href]',
      );
      final String title = link?.text.trim() ?? '';
      final String href = link?.attributes['href'] ?? '';
      if (title.isEmpty || href.isEmpty) continue;
      final Uri bookUri = page.resolve(href);
      if (!seen.add(bookUri.toString())) continue;
      final String image =
          item.querySelector('.clearfix > a > span > img')?.attributes['src'] ??
          item
              .querySelector('.clearfix > a > .img-box > img')
              ?.attributes['src'] ??
          '';
      books.add(
        Book.create(
          sourceId: id,
          rawId: bookUri.toString(),
          title: title,
          author:
              item
                  .querySelector('.clearfix > section > .mb5 > .f-gray')
                  ?.text
                  .trim() ??
              '',
          coverUrl: image.isEmpty ? '' : page.resolve(image).toString(),
          description:
              item
                  .querySelector('.clearfix > section > .mb5 > .f-12')
                  ?.text
                  .trim() ??
              '',
          sourceUrl: bookUri.toString(),
        ),
      );
    }
    return books;
  }

  dom.Element? _nextPage(dom.Document document) {
    for (final dom.Element link in document.querySelectorAll(
      '.mb15 > span a[href]',
    )) {
      if (link.text.trim() == '››' || link.text.trim() == '下一页') {
        return link;
      }
    }
    return null;
  }

  @override
  Future<Book> detail(Book book) async {
    final Uri uri = Uri.parse(
      book.sourceUrl.isEmpty ? book.rawId : book.sourceUrl,
    );
    final dom.Document document = html_parser.parse(await _get(uri));
    final List<Chapter> chapters = <Chapter>[];
    for (final dom.Element anchor in document.querySelectorAll(
      '#yuedu .clearfix > li a[href]',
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
    final List<dom.Element> paragraphs = document.querySelectorAll(
      '.pd10 > section p',
    );
    final String intro = paragraphs.length > 4
        ? paragraphs[4].text.trim()
        : book.description;
    return book.copyWith(description: intro, chapters: chapters);
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final Uri uri = Uri.parse(chapter.url ?? '');
    final String html = await _get(uri);
    final Match? match = RegExp(
      r'''var\s+now\s*=\s*['"]([^'"]+)['"]''',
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
      final dom.Document document = html_parser.parse(html);
      audioUrl =
          document.querySelector('audio[src]')?.attributes['src'] ??
          document.querySelector('audio source[src]')?.attributes['src'] ??
          '';
    }
    final Uri? parsed = Uri.tryParse(audioUrl);
    final Uri? resolved = parsed == null ? null : uri.resolveUri(parsed);
    if (resolved == null ||
        (resolved.scheme != 'http' && resolved.scheme != 'https')) {
      throw Exception('$name 没有解析到音频地址');
    }
    return Playable(
      kind: PlayableKind.audio,
      url: resolved.toString(),
      mimeType: 'audio/mpeg',
      headers: <String, String>{'Referer': _site},
    );
  }

  Future<String> _get(Uri uri) async {
    return _http.getText(uri, extraHeaders: <String, String>{'Referer': _site});
  }
}
