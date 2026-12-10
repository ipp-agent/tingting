import 'dart:convert';

import '../../models.dart';
import '../../services/http_client.dart';
import '../../services/text_utils.dart';
import '../source.dart';
import 'rule_engine.dart';
import 'source_rule.dart';

/// 由 JSON 规则驱动的书源。
///
/// 软件本身不带内容，用户可以在「自定义书源」里粘贴一份规则，
/// 由它来描述搜索、目录、详情与音频地址怎么取。
class DynamicSource extends ContentSource {
  DynamicSource(this.rule, {AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  final SourceRule rule;
  final AppHttpClient _http;

  /// 加前缀，避免和内置源 id 撞车。
  @override
  String get id => 'custom_${rule.id}';

  @override
  String get name => rule.name;

  @override
  String get description =>
      rule.description.isEmpty ? '自定义书源（JSON 规则）' : rule.description;

  @override
  String get group => rule.group;

  @override
  bool get supportsSearch => rule.search != null;

  @override
  bool get supportsCatalog => rule.supportsCatalog;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => rule.categories.keys.toList(growable: false);

  @override
  void configure(SourceContext context) {}

  Map<String, String> get _headers => <String, String>{
    'User-Agent':
        'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36',
    ...rule.headers,
  };

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final ListRule? searchRule = rule.search;
    if (searchRule == null) return <Book>[];
    final String word = keyword.trim();
    if (word.isEmpty) return <Book>[];
    final Map<String, String> vars = <String, String>{
      'keyword': Uri.encodeQueryComponent(word),
      'keyword|raw': word,
      'page': '$page',
    };
    final String url = RuleEngine.absolute(
      rule.home,
      RuleEngine.fill(searchRule.url, vars),
    );
    final String text = await _http.getText(
      Uri.parse(url),
      extraHeaders: _headers,
    );
    return _booksFrom(text, searchRule, '搜索：$word', vars: vars);
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    if (!rule.supportsCatalog || page > 1) return <Book>[];
    final String name = rule.categories.containsKey(category)
        ? category
        : rule.categories.keys.first;
    final String path = rule.categories[name]!;
    final Map<String, String> vars = <String, String>{
      'category': Uri.encodeQueryComponent(name),
      'category|raw': name,
      'page': '$page',
    };
    final String url = RuleEngine.absolute(
      rule.home,
      RuleEngine.fill(path, vars),
    );
    final String text = await _http.getText(
      Uri.parse(url),
      extraHeaders: _headers,
    );
    return _booksFrom(text, rule.catalog!, name, vars: vars);
  }

  List<Book> _booksFrom(
    String text,
    ListRule listRule,
    String category, {
    required Map<String, String> vars,
  }) {
    final List<dynamic> blocks = RuleEngine.items(text, listRule.items);
    final List<Book> books = <Book>[];
    for (int index = 0; index < blocks.length; index++) {
      final dynamic block = blocks[index];
      final String? title = RuleEngine.extract(
        block,
        listRule.title,
        vars: vars,
      );
      if (title == null || title.trim().isEmpty) continue;
      final String? extractedId = RuleEngine.extract(
        block,
        listRule.id,
        vars: vars,
      );
      final String rawId =
          (extractedId != null && extractedId.trim().isNotEmpty)
          ? extractedId.trim()
          : '${title.hashCode.abs()}-$index';
      final String cover =
          RuleEngine.extract(block, listRule.cover, vars: vars) ?? '';
      final String author =
          RuleEngine.extract(block, listRule.author, vars: vars) ?? '';
      final String description =
          RuleEngine.extract(block, listRule.description, vars: vars) ?? '';
      books.add(
        Book.create(
          sourceId: id,
          rawId: rawId,
          title: TextUtils.stripHtml(title).trim(),
          author: TextUtils.stripHtml(author).trim(),
          coverUrl: RuleEngine.absolute(rule.home, cover),
          description: TextUtils.stripHtml(description).trim(),
          category: category,
          sourceUrl: rule.home,
        ),
      );
    }
    return books;
  }

  @override
  Future<Book> detail(Book book) async {
    final DetailRule? detailRule = rule.detail;
    if (detailRule == null) return book;
    final Map<String, String> vars = <String, String>{
      'id': book.rawId,
      'bookId': book.rawId,
      'keyword': Uri.encodeQueryComponent(book.title),
      'keyword|raw': book.title,
    };
    final String url = RuleEngine.absolute(
      rule.home,
      RuleEngine.fill(detailRule.url, vars),
    );
    final String text = await _http.getText(
      Uri.parse(url),
      extraHeaders: _headers,
    );

    dynamic decoded;
    try {
      decoded = jsonDecode(text);
    } catch (_) {
      decoded = text;
    }
    String? pick(String field) {
      if (field.isEmpty) return null;
      if (field.startsWith(r'$')) {
        final dynamic value = RuleEngine.path(decoded, field);
        return value == null ? null : RuleEngine.stringify(value);
      }
      if (field.startsWith('regex:')) return RuleEngine.regex(text, field);
      return field;
    }

    final List<dynamic> blocks = RuleEngine.items(text, detailRule.chapters);
    final List<Chapter> chapters = <Chapter>[];
    for (int index = 0; index < blocks.length; index++) {
      final dynamic block = blocks[index];
      final String chapterId =
          RuleEngine.extract(block, detailRule.chapterId, vars: vars) ??
          '$index';
      final String chapterTitle =
          RuleEngine.extract(block, detailRule.chapterTitle, vars: vars) ??
          '第 ${index + 1} 集';
      final String chapterUrlRaw =
          RuleEngine.extract(block, detailRule.chapterUrl, vars: vars) ?? '';
      final String chapterUrl = chapterUrlRaw.isEmpty
          ? url
          : RuleEngine.absolute(rule.home, chapterUrlRaw);
      chapters.add(
        Chapter(
          id: chapterId,
          title: TextUtils.stripHtml(chapterTitle).trim(),
          url: chapterUrl,
          extra: <String, dynamic>{'playPage': chapterUrl},
        ),
      );
    }

    return book.copyWith(
      title: pick(detailRule.title) ?? book.title,
      author: pick(detailRule.author) ?? book.author,
      coverUrl: RuleEngine.absolute(
        rule.home,
        pick(detailRule.cover) ?? book.coverUrl,
      ),
      description: pick(detailRule.description) ?? book.description,
      sourceUrl: url,
      chapters: chapters,
    );
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final PlayRule? playRule = rule.play;
    if (playRule == null) throw Exception('这个书源没有配置播放规则');
    final Map<String, String> vars = <String, String>{
      'id': book.rawId,
      'bookId': book.rawId,
      'chapterId': chapter.id,
      'chapterUrl': chapter.url ?? '',
      'keyword': Uri.encodeQueryComponent(book.title),
      'keyword|raw': book.title,
    };
    final String pageUrl = playRule.url.isEmpty
        ? (chapter.url ?? book.sourceUrl)
        : RuleEngine.absolute(rule.home, RuleEngine.fill(playRule.url, vars));
    if (pageUrl.isEmpty) throw Exception('没有可请求的播放页地址');

    final String text = await _http.getText(
      Uri.parse(pageUrl),
      extraHeaders: <String, String>{..._headers, 'Referer': pageUrl},
    );

    String? audio;
    if (playRule.audio.startsWith(r'$')) {
      try {
        final dynamic value = RuleEngine.path(jsonDecode(text), playRule.audio);
        // 路径落在数组上时取第一个，避免把整个数组拼成地址。
        if (value is List) {
          audio = value.isEmpty ? null : RuleEngine.stringify(value.first);
        } else {
          audio = value == null ? null : RuleEngine.stringify(value);
        }
      } catch (_) {
        audio = null;
      }
    } else {
      audio = RuleEngine.extract(text, playRule.audio, vars: vars);
    }
    if (audio == null || audio.trim().isEmpty) {
      throw Exception('按规则没有取到音频地址，检查 play.audio');
    }
    final String url = RuleEngine.absolute(rule.home, audio.trim());
    return Playable(
      kind: PlayableKind.audio,
      url: url,
      headers: <String, String>{..._headers, 'Referer': pageUrl},
      mimeType: url.contains('.m3u8')
          ? 'application/vnd.apple.mpegurl'
          : url.contains('.mp3')
          ? 'audio/mpeg'
          : 'audio/mp4',
    );
  }
}
