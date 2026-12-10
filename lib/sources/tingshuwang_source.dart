import '../models.dart';
import '../services/http_client.dart';
import '../services/text_utils.dart';
import 'source.dart';

/// 听书网（`m.tingshuwang.cc`）数据源。
///
/// 站点是 EmpireCMS 模板，结构与 MacCMS 站不同：
/// - 列表：`/book/{分类}/`（分页 `index_2.html`）、搜索 `/plus/search.php?q=`
/// - 详情：`/book/{Slug}/`，章节链接 `/book/{Slug}/{id}.html`
/// - 播放：单集页里由播放器注入 `videourl:'https://…mp3'`
///
/// 章节按上传顺序分配自增 id，且列表是从新到旧排的，所以解析后按 id 升序重排。
class TingshuwangSource extends ContentSource {
  @override
  String get group => '网页听书';

  TingshuwangSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  final AppHttpClient _http;

  /// 页面在移动站，静态资源（封面、音频）只挂在主站上。
  static const String host = 'https://m.tingshuwang.cc';
  static const String assetHost = 'https://www.tingshuwang.cc';
  static const String searchPath = '/plus/search.php';

  /// 分类名 → 分类列表页路径。
  static const Map<String, String> siteCategories = <String, String>{
    '玄幻武侠': '/book/xuanhuanwuxia/',
    '都市言情': '/book/dushiyanqing/',
    '军事历史': '/book/junshilishi/',
    '恐怖悬疑': '/book/kongbuxuanyi/',
    '推理小说': '/book/tuilixiaoshuo/',
    '网游竞技': '/book/wangyoujingji/',
    '职场商战': '/book/zhichangshangzhan/',
    '综艺娱乐': '/book/zongyiyule/',
    '完结': '/book/wanjie/',
  };

  /// 分类路径同样长成 `/book/xxx/`，导入链接时要排除掉。
  static const Set<String> _reservedSlugs = <String>{
    'xuanhuanwuxia',
    'dushiyanqing',
    'junshilishi',
    'kongbuxuanyi',
    'tuilixiaoshuo',
    'wangyoujingji',
    'zhichangshangzhan',
    'zongyiyule',
    'wanjie',
  };

  static const Set<String> _ignoredTitles = <String>{
    '立即播放',
    '开始收听',
    '查看详情',
    '播放',
    '详情',
    '更多',
  };

  static const String _desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  Map<String, String> get _headers => <String, String>{
    'User-Agent': _desktopUserAgent,
    'Referer': '$host/',
  };

  @override
  String get id => 'tingshuwang';

  @override
  String get name => '听书网';

  @override
  String get description => '搜索或分类浏览有声小说，直接播放站点提供的 mp3 音频。';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => true;

  @override
  List<String> get categories => siteCategories.keys.toList(growable: false);

  @override
  void configure(SourceContext context) {}

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String word = keyword.trim();
    if (word.isEmpty || page > 1) return <Book>[];
    final Uri uri = Uri.parse('$host$searchPath')
        .replace(queryParameters: <String, String>{'q': word});
    final String html = await _http.getText(uri, extraHeaders: _headers);
    return parseListing(html, category: '搜索：$word');
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    if (page > 1) return <Book>[];
    final String name = siteCategories.containsKey(category)
        ? category
        : siteCategories.keys.first;
    final String html = await _http.getText(
      Uri.parse('$host${siteCategories[name]!}'),
      extraHeaders: _headers,
    );
    return parseListing(html, category: name);
  }

  @override
  Future<Book> detail(Book book) async {
    final String url = book.sourceUrl.isNotEmpty
        ? book.sourceUrl
        : '$host/book/${book.rawId}/';
    final String html = await _http.getText(
      Uri.parse(url),
      extraHeaders: _headers,
    );
    return book.copyWith(
      title: _detailTitle(html) ?? book.title,
      author: _detailAuthor(html) ?? book.author,
      coverUrl: _detailCover(html) ?? book.coverUrl,
      description: _detailDescription(html) ?? book.description,
      sourceUrl: url,
      chapters: parseChapters(html, slug: book.rawId),
    );
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final String? direct = chapter.extra['audio'] as String?;
    final String pageUrl = chapter.url ?? book.sourceUrl;
    if (direct != null && direct.isNotEmpty) {
      return Playable(
        kind: PlayableKind.audio,
        url: direct,
        headers: _headers,
        mimeType: _mimeOf(direct),
      );
    }
    if (pageUrl.isEmpty) {
      throw Exception('没有可解析的播放页地址');
    }
    final String html = await _http.getText(
      Uri.parse(pageUrl),
      extraHeaders: _headers,
    );
    final String? audio = extractAudioUrl(html);
    if (audio == null) {
      throw Exception('页面里没有找到音频地址，站点可能已改版');
    }
    return Playable(
      kind: PlayableKind.audio,
      url: audio,
      headers: <String, String>{..._headers, 'Referer': pageUrl},
      mimeType: _mimeOf(audio),
    );
  }

  @override
  Future<Book?> importLink(String input) async {
    final String text = input.trim();
    final String extracted = TextUtils.extractUrl(text) ?? text;
    return parseLink(extracted);
  }

  // ---------------------------------------------------------------------------
  // 解析（静态方法便于单元测试直接喂 HTML）
  // ---------------------------------------------------------------------------

  /// 解析列表页（分类页或搜索结果页）。
  ///
  /// 每个条目是 `<li>`，里面有一个 `class="full-link"` 的整块链接，
  /// 书名在它的 `title` 属性上，封面是紧随其后的 `<img src>`。
  static List<Book> parseListing(String html, {required String category}) {
    if (html.trim().isEmpty) return <Book>[];
    final Map<String, Book> books = <String, Book>{};
    final RegExp item = RegExp(r'<li\b[\s\S]*?</li>', caseSensitive: false);
    for (final RegExpMatch block in item.allMatches(html)) {
      final String body = block.group(0)!;
      final RegExpMatch? fullLink = RegExp(
        r'''<a\b[^>]*class="[^"]*\bfull-link\b[^"]*"[^>]*>''',
        caseSensitive: false,
      ).firstMatch(body);
      if (fullLink == null) continue;
      final String tag = fullLink.group(0)!;
      final String? slug = _slugOf(tag);
      if (slug == null || _reservedSlugs.contains(slug)) continue;
      if (books.containsKey(slug)) continue;
      final String? title = _pickTitle(<String>[
        ..._attr(tag, 'title'),
        ..._headingTexts(body, slug),
        ..._imageAlt(body),
      ]);
      if (title == null) continue;
      books[slug] = Book.create(
        sourceId: 'tingshuwang',
        rawId: slug,
        title: title,
        coverUrl: _blockCover(body),
        sourceUrl: '$host/book/$slug/',
        category: category,
      );
    }
    return books.values.toList(growable: false);
  }

  /// 解析详情页的章节列表，按章节 id 升序重排。
  ///
  /// 详情页把最新章节排在最前，id 越大越新；直接按页面顺序展示会让整本书倒着播。
  static List<Chapter> parseChapters(String html, {required String slug}) {
    final RegExp anchor = RegExp(
      '<a\\b[^>]*href="(?:https?://[^"/]+)?/book/'
      '${RegExp.escape(slug)}/(\\d+)\\.html"[^>]*>([\\s\\S]*?)</a>',
      caseSensitive: false,
      dotAll: true,
    );
    final Map<int, Chapter> chapters = <int, Chapter>{};
    for (final RegExpMatch match in anchor.allMatches(html)) {
      final int index = int.tryParse(match.group(1)!) ?? -1;
      if (index < 0 || chapters.containsKey(index)) continue;
      final String visible = TextUtils.stripHtml(match.group(2)!).trim();
      // 可见文本是干净的分集名，`title` 属性里常重复一遍书名，所以先取可见文本。
      final List<String> candidates = <String>[
        visible,
        ..._attr(match.group(0)!, 'title'),
      ];
      final String title = _pickChapterTitle(candidates) ?? '第 ${index + 1} 集';
      chapters[index] = Chapter(
        id: '${match.group(1)}',
        title: title,
        url: '$host/book/$slug/${match.group(1)}.html',
        extra: <String, dynamic>{
          'playPage': '$host/book/$slug/${match.group(1)}.html',
        },
      );
    }
    final List<int> indexes = chapters.keys.toList()..sort();
    return <Chapter>[for (final int index in indexes) chapters[index]!];
  }

  /// 从单集页提取音频直链。
  ///
  /// 页面用 jplayer，配置里写着 `videourl:'https://…mp3'`；
  /// 兜底再扫一遍页面上的 mp3 / m4a / m3u8 地址。
  static String? extractAudioUrl(String html) {
    final RegExpMatch? config = RegExp(
      r'''videourl\s*:\s*['"]([^'"]+)['"]''',
      caseSensitive: false,
    ).firstMatch(html);
    if (config != null) {
      final String url = TextUtils.fixUrl(_unescape(config.group(1)!));
      if (url.isNotEmpty) return url;
    }
    final RegExpMatch? any = RegExp(
      r'''(?:https?:)?//[^"'\s<>]+\.(?:m4a|mp3|m3u8)[^"'\s<>]*''',
      caseSensitive: false,
    ).firstMatch(html);
    if (any == null) return null;
    return TextUtils.fixUrl(_unescape(any.group(0)!));
  }

  /// 把详情页或单集页链接解析成书。
  ///
  /// 单集链接也按整本导入：拿到的 slug 足够拼出详情页，详情页里才有完整目录。
  static Book? parseLink(String input) {
    final Uri? uri = Uri.tryParse(input.trim());
    if (uri == null || uri.host.isEmpty) return null;
    if (!uri.host.toLowerCase().contains('tingshuwang.cc')) return null;
    final RegExpMatch? match = RegExp(r'/book/([A-Za-z0-9_]+)(?:/|$)')
        .firstMatch(uri.path);
    if (match == null) return null;
    final String slug = match.group(1)!;
    if (_reservedSlugs.contains(slug)) return null;
    return Book.create(
      sourceId: 'tingshuwang',
      rawId: slug,
      title: '听书网 $slug',
      sourceUrl: '$host/book/$slug/',
      category: '导入',
    );
  }

  static String? _slugOf(String tag) {
    final RegExpMatch? match = RegExp(
      r'''href="(?:https?://[^"/]+)?/book/([A-Za-z0-9_]+)/"''',
      caseSensitive: false,
    ).firstMatch(tag);
    return match?.group(1);
  }

  static List<String> _attr(String tag, String name) {
    return <String>[
      for (final RegExpMatch match in RegExp(
        '\\b$name\\s*=\\s*["\']([^"\']+)["\']',
        caseSensitive: false,
      ).allMatches(tag))
        match.group(1)!,
    ];
  }

  static List<String> _imageAlt(String block) {
    return <String>[
      for (final RegExpMatch match in RegExp(
        r'''<img\b[^>]*\balt\s*=\s*["']([^"']+)["']''',
        caseSensitive: false,
        dotAll: true,
      ).allMatches(block))
        match.group(1)!,
    ];
  }

  static List<String> _headingTexts(String block, String slug) {
    final RegExp heading = RegExp(
      '<a\\b[^>]*href="(?:https?://[^"/]+)?/book/'
      '${RegExp.escape(slug)}/"[^>]*>([\\s\\S]*?)</a>',
      caseSensitive: false,
      dotAll: true,
    );
    return <String>[
      for (final RegExpMatch match in heading.allMatches(block))
        TextUtils.stripHtml(match.group(1)!),
    ];
  }

  static String _blockCover(String block) {
    final RegExpMatch? match = RegExp(
      r'''<img\b[^>]*\bsrc\s*=\s*["']([^"']+)["']''',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(block);
    if (match == null) return '';
    final String url = match.group(1)!.trim();
    if (url.isEmpty || url.startsWith('data:')) return '';
    if (url.startsWith('http')) return url;
    return TextUtils.fixUrl('$assetHost$url');
  }

  static String? _pickTitle(List<String> candidates) {
    final List<String> valid = <String>[];
    for (final String raw in candidates) {
      final String title = TextUtils.stripHtml(raw).trim();
      if (title.isEmpty || _ignoredTitles.contains(title)) continue;
      if (RegExp(r'^\d+$').hasMatch(title)) continue;
      if (!RegExp(r'[A-Za-z\u4e00-\u9fa5]').hasMatch(title)) continue;
      valid.add(title);
    }
    if (valid.isEmpty) return null;
    // 列表里的书名优先看整块链接的 `title` 属性（完整且不带「完结,262集」这类后缀），
    // 只有它缺失或被截断时才退到可见文本，所以这里按候选顺序取第一个完整的。
    for (final String title in valid) {
      if (!title.endsWith('..') && !title.endsWith('…')) return title;
    }
    return valid.first;
  }

  static String? _pickChapterTitle(List<String> candidates) {
    for (final String raw in candidates) {
      final String title = TextUtils.stripHtml(raw).trim();
      if (title.isEmpty || _ignoredTitles.contains(title)) continue;
      if (!RegExp(r'[\u4e00-\u9fa5A-Za-z0-9]').hasMatch(title)) continue;
      return title;
    }
    return null;
  }

  static String? _detailTitle(String html) {
    final RegExpMatch? match = RegExp(
      r'''<h1[^>]*class="[^"]*bookname[^"]*"[^>]*>([\s\S]*?)</h1>''',
      caseSensitive: false,
    ).firstMatch(html);
    if (match == null) return null;
    final String title = TextUtils.stripHtml(match.group(1)!).trim();
    return title.isEmpty ? null : title;
  }

  static String? _detailAuthor(String html) {
    final RegExpMatch? match = RegExp(
      r'''<span[^>]*class="[^"]*author[^"]*"[^>]*>[\s\S]{0,120}?<a[^>]*>([^<]{1,40})</a>''',
      caseSensitive: false,
    ).firstMatch(html);
    if (match == null) return null;
    final String author = TextUtils.stripHtml(match.group(1)!).trim();
    return author.isEmpty ? null : author;
  }

  static String? _detailCover(String html) {
    final RegExpMatch? match = RegExp(
      r'''<div[^>]*class="[^"]*cover[^"]*"[^>]*>\s*<img[^>]+src="([^"]+)"''',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(html);
    if (match == null) return null;
    final String url = match.group(1)!.trim();
    if (url.isEmpty) return null;
    return url.startsWith('http') ? url : TextUtils.fixUrl('$assetHost$url');
  }

  static String? _detailDescription(String html) {
    final RegExpMatch? intro = RegExp(
      r'''<div[^>]*class="[^"]*book-intro[^"]*"[^>]*>([\s\S]*?)</div>''',
      caseSensitive: false,
    ).firstMatch(html);
    if (intro != null) {
      final String text = TextUtils.stripHtml(intro.group(1)!).trim();
      if (text.isNotEmpty) return text;
    }
    final RegExpMatch? meta = RegExp(
      r'''<meta[^>]+name="description"[^>]+content="([^"]+)"''',
      caseSensitive: false,
    ).firstMatch(html);
    return meta == null ? null : TextUtils.stripHtml(meta.group(1)!).trim();
  }

  static String _unescape(String value) => value
      .replaceAll('&amp;', '&')
      .replaceAll('&#38;', '&')
      .replaceAll('&quot;', '"');

  static String _mimeOf(String url) {
    final String lower = url.toLowerCase();
    if (lower.contains('.m3u8')) return 'application/vnd.apple.mpegurl';
    if (lower.contains('.m4a')) return 'audio/mp4';
    return 'audio/mpeg';
  }
}
