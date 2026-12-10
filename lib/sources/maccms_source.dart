import '../models.dart';
import '../services/http_client.dart';
import '../services/text_utils.dart';
import 'source.dart';

/// 一套 MacCMS/stui 模板听书站的配置。
///
/// 这类站点（酷书网、好看听书网、全民听书等）共用同一套模板：
/// - 搜索：`GET /search.php?searchword=关键词`
/// - 详情：`/detail/{id}.html`、`/ting/{id}.html` 或 `/show/{id}.html`
/// - 播放：`/play/{id}-0-{n}.html`，播放页里由 dmplayer 注入 `.m4a` 直链
///
/// 站点之间只有 URL 前缀和分类编号不同，所以用一个可配置的数据源实现。
class MacCmsSite {
  const MacCmsSite({
    required this.id,
    required this.name,
    required this.description,
    required this.host,
    required this.detailPrefix,
    this.searchPath,
    this.categories = const <String, String>{},
    this.importable = true,
  });

  final String id;
  final String name;
  final String description;
  final String host;

  /// 详情页前缀，例如 `/detail/`、`/ting/`、`/show/`。
  final String detailPrefix;

  /// 搜索页路径；为 null 表示站点搜索被安全验证拦截，不提供搜索。
  final String? searchPath;

  /// 分类名 → 分类列表页路径。
  final Map<String, String> categories;

  /// 是否支持从分享链接导入。
  final bool importable;

  bool get supportsSearch => searchPath != null;

  Uri url(String path) => Uri.parse(host).resolve(path);
}

/// 酷书网。搜索有百度云加速安全验证（`/search.php` 返回「系统安全验证」），
/// 所以只提供分类浏览；播放页里是喜马拉雅 CDN 的 m4a 直链。
const MacCmsSite tingvipSite = MacCmsSite(
  id: 'tingvip',
  name: '酷书网',
  description: '分类浏览有声小说，直接播放站点提供的 m4a 音频。',
  host: 'https://www.tingvip.com',
  detailPrefix: '/ting/',
  categories: <String, String>{
    '言情': '/kushu/5181.html',
    '武侠': '/kushu/5182.html',
    '悬疑': '/kushu/5183.html',
    '历史': '/kushu/5184.html',
  },
);

/// 好看听书网。搜索、分类浏览、播放都可用。
const MacCmsSite tongdianhuaSite = MacCmsSite(
  id: 'tongdianhua',
  name: '好看听书网',
  description: '搜索或分类浏览评书/有声小说，直接播放站点提供的 m4a 音频。',
  host: 'https://www.tongdianhua.com',
  detailPrefix: '/detail/',
  searchPath: '/search.php',
  categories: <String, String>{
    '言情': '/list/11.html',
    '武侠': '/list/12.html',
    '悬疑': '/list/13.html',
    '历史': '/list/14.html',
    '军事': '/list/15.html',
    '评书': '/list/16.html',
    '相声': '/list/17.html',
    '百家讲坛': '/list/18.html',
    '商业财经': '/list/19.html',
  },
);

/// 全民听书。搜索被安全验证拦截，分类浏览可用；播放页同样是 m4a 直链。
const MacCmsSite qmtswSite = MacCmsSite(
  id: 'qmtsw',
  name: '全民听书',
  description: '分类浏览有声小说，直接播放站点提供的 m4a 音频。',
  host: 'https://www.qmtsw.com',
  detailPrefix: '/show/',
  categories: <String, String>{
    '玄幻': '/book/1.html',
    '言情': '/book/2.html',
    '都市': '/book/3.html',
    '恐怖': '/book/4.html',
    '惊悚': '/book/5.html',
    '推理': '/book/6.html',
    '武侠': '/book/7.html',
    '历史': '/book/8.html',
    '军事': '/book/9.html',
    '穿越': '/book/10.html',
    '科幻': '/book/11.html',
    '网游': '/book/12.html',
  },
);

/// MacCMS/stui 模板听书站数据源。
///
/// 只解析站点公开页面上直接给出的音频地址；不登录、不绕过任何限制。
/// 站点改版或下线时，解析函数会返回空列表而不是抛异常，聚合层会提示该源不可用。
class MacCmsSource extends ContentSource {
  @override
  String get group => '网页听书';

  MacCmsSource(this.site, {AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  final MacCmsSite site;
  final AppHttpClient _http;

  static const String _desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  static const Set<String> _ignoredTitles = <String>{
    '立即播放',
    '开始收听',
    '查看详情',
    '播放',
    '详情',
    '更多',
  };

  Map<String, String> get _headers => <String, String>{
    'User-Agent': _desktopUserAgent,
    'Referer': '${site.host}/',
  };

  @override
  String get id => site.id;

  @override
  String get name => site.name;

  @override
  String get description => site.description;

  @override
  bool get supportsSearch => site.supportsSearch;

  @override
  bool get supportsCatalog => site.categories.isNotEmpty;

  @override
  bool get supportsImport => site.importable;

  @override
  List<String> get categories => site.categories.keys.toList(growable: false);

  @override
  void configure(SourceContext context) {}

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    if (!site.supportsSearch) return <Book>[];
    final String word = keyword.trim();
    if (word.isEmpty || page > 1) return <Book>[];
    final Uri uri = site
        .url(site.searchPath!)
        .replace(queryParameters: <String, String>{'searchword': word});
    final String html = await _http.getText(uri, extraHeaders: _headers);
    return parseListing(html, site: site, category: '搜索：$word');
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    if (site.categories.isEmpty || page > 1) return <Book>[];
    final String name = site.categories.containsKey(category)
        ? category
        : site.categories.keys.first;
    final String path = site.categories[name]!;
    final String html = await _http.getText(
      site.url(path),
      extraHeaders: _headers,
    );
    return parseListing(html, site: site, category: name);
  }

  @override
  Future<Book> detail(Book book) async {
    final String url = book.sourceUrl.isNotEmpty
        ? book.sourceUrl
        : site.url('${site.detailPrefix}${book.rawId}').toString();
    final String html = await _http.getText(
      Uri.parse(url),
      extraHeaders: _headers,
    );
    final List<Chapter> chapters = parseChapters(html, site: site);
    return book.copyWith(
      title: _detailTitle(html) ?? book.title,
      author: _detailAuthor(html) ?? book.author,
      coverUrl: _detailCover(html) ?? book.coverUrl,
      description: _detailDescription(html) ?? book.description,
      sourceUrl: url,
      chapters: chapters,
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
    if (!site.importable) return null;
    final String text = input.trim();
    final String extracted = TextUtils.extractUrl(text) ?? text;
    return parseLink(extracted, site: site);
  }

  // ---------------------------------------------------------------------------
  // 解析（静态方法便于单元测试直接喂 HTML）
  // ---------------------------------------------------------------------------

  /// 解析列表页（分类页或搜索结果页）里的书籍条目。
  ///
  /// 列表页里每个条目是一个 `<li>`，里面既有指向详情页的链接，也有封面
  /// （`data-original` 可能在 `<a>` 上，也可能是 `<img>` / `<mip-img>`）。
  /// 标题优先取 `title` 属性：列表里可见文本常被截断成「高官雪夜（官路..」。
  static List<Book> parseListing(
    String html, {
    required MacCmsSite site,
    required String category,
  }) {
    if (html.trim().isEmpty) return <Book>[];
    final String prefix = RegExp.escape(site.detailPrefix);
    final RegExp detailLink = RegExp(
      'href="([^"]*$prefix(\\d+)\\.html)"',
      caseSensitive: false,
    );

    final Map<String, Book> books = <String, Book>{};

    // 优先按 <li> 条目解析，这样标题和封面不会串到别的书上。
    final RegExp item = RegExp(r'<li\b[\s\S]*?</li>', caseSensitive: false);
    for (final RegExpMatch block in item.allMatches(html)) {
      final String body = block.group(0)!;
      final RegExpMatch? link = detailLink.firstMatch(body);
      if (link == null) continue;
      final String rawId = link.group(2)!;
      if (books.containsKey(rawId)) continue;
      final String? title = _pickTitle(_titleCandidates(body, site));
      if (title == null) continue;
      books[rawId] = Book.create(
        sourceId: site.id,
        rawId: rawId,
        title: title,
        coverUrl: _blockCover(body, site),
        sourceUrl: site.url('${site.detailPrefix}$rawId.html').toString(),
        category: category,
      );
    }
    if (books.isNotEmpty) return books.values.toList(growable: false);

    // 没有 <li> 包裹的片段（部分模板 / 搜索结果）退化成全页链接扫描。
    final RegExp anchor = RegExp(
      '<a[^>]+href="([^"]*$prefix(\\d+)\\.html)"[^>]*>([\\s\\S]*?)</a>',
      caseSensitive: false,
      dotAll: true,
    );
    for (final RegExpMatch match in anchor.allMatches(html)) {
      final String rawId = match.group(2)!;
      if (books.containsKey(rawId)) continue;
      final String? title = _pickTitle(<String>[
        ..._titleAttributes(match.group(0)!),
        TextUtils.stripHtml(match.group(3)!),
      ]);
      if (title == null) continue;
      books[rawId] = Book.create(
        sourceId: site.id,
        rawId: rawId,
        title: title,
        sourceUrl: site.url('${site.detailPrefix}$rawId.html').toString(),
        category: category,
      );
    }
    return books.values.toList(growable: false);
  }

  /// 解析详情页的章节列表：只取第一播放线路（`-0-`）的播放页链接。
  ///
  /// 同一集会出现两次：一次是「立即播放」按钮（无标题），一次是标题链接。
  /// 这里先记录集数，标题只用非占位的那个，最后按集数排序。
  static List<Chapter> parseChapters(String html, {required MacCmsSite site}) {
    final RegExp anchor = RegExp(
      r'<a[^>]+href="([^"]*?/play/[^"]*?-0-(\d+)\.html)"[^>]*>(.*?)</a>',
      caseSensitive: false,
      dotAll: true,
    );
    final Map<int, String> urls = <int, String>{};
    final Map<int, String> titles = <int, String>{};
    for (final RegExpMatch match in anchor.allMatches(html)) {
      final int index = int.tryParse(match.group(2)!) ?? -1;
      if (index < 0) continue;
      final String absolute = _absolute(site, match.group(1)!);
      urls.putIfAbsent(index, () => absolute);
      final String title = TextUtils.stripHtml(match.group(3)!).trim();
      if (title.isEmpty || _ignoredTitles.contains(title)) continue;
      titles.putIfAbsent(index, () => title);
    }
    final List<int> indexes = urls.keys.toList()..sort();
    return <Chapter>[
      for (final int index in indexes)
        Chapter(
          id: '$index',
          title: titles[index] ?? '第 ${index + 1} 集',
          url: urls[index]!,
          extra: <String, dynamic>{'playPage': urls[index]!},
        ),
    ];
  }

  /// 从播放页提取音频直链。
  ///
  /// stui 模板的 dmplayer 会把地址拼进
  /// `/js/player/dmplayer/player/index.php?url=https://...m4a`；
  /// 也有站点直接写 `<audio src>` / 播放器配置里。这里按优先级找：
  /// 1. `url=` 查询参数里的音频；
  /// 2. 页面任意位置的 `.m4a/.mp3` 绝对/协议相对地址。
  static String? extractAudioUrl(String html) {
    final RegExp playerUrl = RegExp(
      r'''[?&]url=((?:https?:)?//[^"'\s<>&]+\.(?:m4a|mp3|m3u8)[^"'\s<>]*)''',
      caseSensitive: false,
    );
    final RegExpMatch? match = playerUrl.firstMatch(html);
    if (match != null) return TextUtils.fixUrl(_unescape(match.group(1)!));
    final RegExp anyAudio = RegExp(
      r'''(?:https?:)?//[^"'\s<>]+\.(?:m4a|mp3|m3u8)[^"'\s<>]*''',
      caseSensitive: false,
    );
    final RegExpMatch? any = anyAudio.firstMatch(html);
    if (any == null) return null;
    return TextUtils.fixUrl(_unescape(any.group(0)!));
  }

  /// 把站点详情页或播放页链接解析成书。导入成功后 `detail()` 会补全章节。
  static Book? parseLink(String input, {required MacCmsSite site}) {
    final Uri? uri = Uri.tryParse(input.trim());
    if (uri == null || uri.host.isEmpty) return null;
    if (!uri.host.toLowerCase().contains(Uri.parse(site.host).host)) {
      return null;
    }
    final String prefix = site.detailPrefix.replaceAll('/', r'\/');
    final RegExpMatch? detail = RegExp('$prefix(\\d+)\\.html')
        .firstMatch(uri.path);
    if (detail != null) {
      final String rawId = detail.group(1)!;
      return Book.create(
        sourceId: site.id,
        rawId: rawId,
        title: '${site.name} $rawId',
        sourceUrl: site.url('${site.detailPrefix}$rawId.html').toString(),
        category: '导入',
      );
    }
    final RegExpMatch? play = RegExp(r'/play/[^/]*?-0-(\d+)\.html')
        .firstMatch(uri.path);
    final RegExpMatch? playId = RegExp(r'/play/([^-/]+)-').firstMatch(uri.path);
    if (play != null && playId != null) {
      final String rawId = playId.group(1)!;
      return Book.create(
        sourceId: site.id,
        rawId: rawId,
        title: '${site.name} $rawId',
        sourceUrl: uri.toString(),
        category: '导入',
        chapters: <Chapter>[
          Chapter(id: play.group(1)!, title: '从链接导入的章节', url: uri.toString()),
        ],
      );
    }
    return null;
  }

  static String _blockCover(String block, MacCmsSite site) {
    final List<String> candidates = <String>[
      for (final RegExpMatch match in RegExp(
        r'''\b(?:data-original|data-src)\s*=\s*["']([^"']+)["']''',
        caseSensitive: false,
      ).allMatches(block))
        match.group(1)!,
      for (final RegExpMatch match in RegExp(
        r'''<(?:mip-img|img)\b[^>]*?\bsrc\s*=\s*["']([^"']+)["']''',
        caseSensitive: false,
        dotAll: true,
      ).allMatches(block))
        match.group(1)!,
    ];
    for (final String raw in candidates) {
      final String url = raw.trim();
      if (url.isEmpty ||
          url.startsWith('data:') ||
          url.contains('loading/dot.gif')) {
        continue;
      }
      return _absolute(site, url);
    }
    return '';
  }

  /// 一个列表条目里指向详情页的链接的所有标题候选（`title` 属性 + 可见文本）。
  ///
  /// 只取详情页链接，避免把「主演：xxx」这类搜索链接的 title 当成书名。
  static List<String> _titleCandidates(String block, MacCmsSite site) {
    final String prefix = RegExp.escape(site.detailPrefix);
    final RegExp anchor = RegExp(
      '<a\\b[^>]*href="[^"]*$prefix(\\d+)\\.html"[^>]*>([\\s\\S]*?)</a>',
      caseSensitive: false,
      dotAll: true,
    );
    final List<String> titles = <String>[];
    for (final RegExpMatch match in anchor.allMatches(block)) {
      titles.addAll(_titleAttributes(match.group(0)!));
      titles.add(TextUtils.stripHtml(match.group(2)!));
    }
    return titles;
  }

  static List<String> _titleAttributes(String tag) {
    return <String>[
      for (final RegExpMatch match in RegExp(
        r'''\btitle\s*=\s*["']([^"']+)["']''',
        caseSensitive: false,
      ).allMatches(tag))
        match.group(1)!,
    ];
  }

  /// 从候选里挑一个像书名的：过滤状态标签、纯数字、截断文本优先取长标题。
  static String? _pickTitle(List<String> candidates) {
    final List<String> valid = <String>[];
    for (final String raw in candidates) {
      final String title = TextUtils.stripHtml(raw).trim();
      if (title.isEmpty || _ignoredTitles.contains(title)) continue;
      if (RegExp(r'^\d+$').hasMatch(title)) continue;
      if (!RegExp(r'[A-Za-z\u4e00-\u9fa5]').hasMatch(title)) continue;
      if (RegExp(r'^(完结|连载|全集|更新)[,，]?\s*\d*\s*集?$').hasMatch(title)) {
        continue;
      }
      valid.add(title);
    }
    if (valid.isEmpty) return null;
    valid.sort((String a, String b) {
      final bool aTruncated = a.endsWith('..') || a.endsWith('…');
      final bool bTruncated = b.endsWith('..') || b.endsWith('…');
      if (aTruncated != bTruncated) return aTruncated ? 1 : -1;
      return b.length.compareTo(a.length);
    });
    return valid.first;
  }

  static String _absolute(MacCmsSite site, String href) {
    final String url = TextUtils.fixUrl(href.trim());
    if (url.isEmpty) return '';
    if (url.startsWith('http')) return url;
    return site.url(url).toString();
  }

  static String _unescape(String value) => value
      .replaceAll('&amp;', '&')
      .replaceAll('&#38;', '&')
      .replaceAll('&quot;', '"');

  static String _mimeOf(String url) {
    final String lower = url.toLowerCase();
    if (lower.contains('.m3u8')) return 'application/vnd.apple.mpegurl';
    if (lower.contains('.mp3')) return 'audio/mpeg';
    return 'audio/mp4';
  }

  static String? _detailTitle(String html) {
    final RegExpMatch? h3 = RegExp(
      r'''<h3[^>]*class="[^"]*title[^"]*"[^>]*>(.*?)</h3>''',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(html);
    if (h3 != null) {
      final String title = TextUtils.stripHtml(h3.group(1)!).trim();
      if (title.isNotEmpty) return title;
    }
    final RegExpMatch? h1 = RegExp(
      r'<h1[^>]*>(.*?)</h1>',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(html);
    if (h1 != null) {
      final String title = TextUtils.stripHtml(h1.group(1)!).trim();
      if (title.isNotEmpty) return title;
    }
    return null;
  }

  static String? _detailAuthor(String html) {
    final RegExpMatch? match = RegExp(
      r'''(?:主演|播讲|播音|作者|演播)[：:]\s*</span>\s*(?:<a[^>]*>)?([^<]{1,40})''',
      caseSensitive: false,
    ).firstMatch(html);
    if (match == null) return null;
    final String author = TextUtils.stripHtml(match.group(1)!).trim();
    return author.isEmpty ? null : author;
  }

  static String? _detailCover(String html) {
    final RegExpMatch? thumb = RegExp(
      r'''<a[^>]*class="[^"]*stui-content__thumb[^"]*"[^>]*>\s*<img[^>]+(?:data-original|src)="([^"]+)"''',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(html);
    if (thumb != null) return TextUtils.fixUrl(thumb.group(1)!.trim());
    final RegExpMatch? og = RegExp(
      r'''<meta[^>]+property="og:image"[^>]+content="([^"]+)"''',
      caseSensitive: false,
    ).firstMatch(html);
    return og == null ? null : TextUtils.fixUrl(og.group(1)!.trim());
  }

  static String? _detailDescription(String html) {
    final RegExpMatch? desc = RegExp(
      r'''<div[^>]*class="[^"]*stui-content__desc[^"]*"[^>]*>(.*?)</div>''',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(html);
    if (desc != null) {
      final String text = TextUtils.stripHtml(desc.group(1)!).trim();
      if (text.isNotEmpty) return text;
    }
    final RegExpMatch? meta = RegExp(
      r'''<meta[^>]+name="description"[^>]+content="([^"]+)"''',
      caseSensitive: false,
    ).firstMatch(html);
    return meta == null ? null : TextUtils.stripHtml(meta.group(1)!).trim();
  }
}
