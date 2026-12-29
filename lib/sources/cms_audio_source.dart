import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;
import 'package:http/http.dart' as http;

import '../models.dart';
import '../services/http_client.dart';
import '../services/text_utils.dart';
import 'source.dart';

/// 念音网、有听网这类同一套 CMS 程序的中文听书站。
///
/// 列表页与书籍页都是 HTML（搜索参数形如 `?s=ting-search-wd-关键词-p-页码.html`）；
/// 音频文件放在独立域名上，播放时要带本站 Referer。播放页自己不带音频地址，
/// 由站点的公开播放接口 `?s=api-getneoplay` 按「书号 + 集号」给出。
abstract class CmsAudioSource extends ContentSource {
  CmsAudioSource({required this.site, AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  /// 站点根地址，必须以 `/` 结尾。
  final String site;

  final AppHttpClient _http;

  /// 分类名称 → 站内路径，与站点导航一致。
  static const Map<String, String> categoryPaths = <String, String>{
    '武侠玄幻': 'wuxiaxuanhuan/',
    '恐怖灵异': 'kongbulingyi/',
    '推理悬疑': 'tuilixuanyi/',
    '都市言情': 'dushiyanqing/',
    '家庭伦理': 'jiatinglunli/',
    '官场职场': 'wenxuemingzhu/',
    '经典评书': 'jingdianpingshu/',
    '曲艺戏曲': 'quyixiqu/',
    '相声小品': 'xiangshengxiaopin/',
    '助眠音频': 'yinyue/',
  };

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => true;

  @override
  List<String> get categories => categoryPaths.keys.toList(growable: false);

  /// 站点把音频目录代理在自己的域名下（`cloud.guoguo.org.cn/nyts.php?uid=`），
  /// 该地址会 302 到静态域名，这里直接改写成静态直链。
  static final RegExp _proxyPattern = RegExp(
    r'^https?://cloud\.guoguo\.org\.cn/nyts\.php\?uid=',
  );

  static String directAudioUrl(String url) => url.replaceFirst(
    _proxyPattern,
    'https://oss-links.guoguo.org.cn/uploads/',
  );

  static String _absolute(Uri base, String href) {
    final String value = href.trim();
    if (value.isEmpty) return '';
    return base.resolve(value).toString();
  }

  static String _stripLabel(String text) {
    final int index = text.indexOf('：');
    if (index >= 0) return text.substring(index + 1).trim();
    final int half = text.indexOf(':');
    if (half >= 0) return text.substring(half + 1).trim();
    return text.trim();
  }

  /// 书籍条目里的「作者：」「播音：」「状态：」等行。
  static Map<String, String> _fields(
    Element item, [
    String selector = '.info p',
  ]) {
    final Map<String, String> result = <String, String>{};
    for (final Element p in item.querySelectorAll(selector)) {
      final String text = p.text.trim();
      if (text.isEmpty) continue;
      final int index = text.contains('：')
          ? text.indexOf('：')
          : text.indexOf(':');
      if (index <= 0) continue;
      final String key = text.substring(0, index).trim();
      if (key.isEmpty) continue;
      result[key] = _stripLabel(text);
    }
    return result;
  }

  Future<Document> _document(Uri uri, {String referer = ''}) async {
    final String html = await _http.getText(
      uri,
      extraHeaders: <String, String>{
        if (referer.isNotEmpty) 'Referer': referer,
      },
    );
    return parse(html);
  }

  List<Book> _booksFrom(Document doc, Uri page, {required bool withStatus}) {
    final Element? desktop = doc.querySelector('.category-list');
    if (desktop != null) {
      final List<Book> books = <Book>[];
      for (final Element item in desktop.querySelectorAll('li')) {
        final Element? link = item.querySelector('.info h4 a');
        if (link == null) continue;
        final Book? book = _bookFrom(
          href: link.attributes['href'] ?? '',
          title: link.text.trim(),
          fields: _fields(item),
          cover: item.querySelector('.img img')?.attributes['src'] ?? '',
          page: page,
          withStatus: withStatus,
        );
        if (book != null) books.add(book);
      }
      return books;
    }
    // 同一套内容站点还有手机版模板（`m.ting15.com` 下同样的分类路径），
    // 列表是 `.clist > a > dl`，标题在 `dd h3`、字段在 `dd p`、封面在 `dt img`。
    final Element? mobile = doc.querySelector('.clist');
    if (mobile != null) {
      final List<Book> books = <Book>[];
      for (final Element item in mobile.querySelectorAll('a')) {
        final Element? heading =
            item.querySelector('dd h3') ?? item.querySelector('dd h2');
        if (heading == null) continue;
        final Book? book = _bookFrom(
          href: item.attributes['href'] ?? '',
          title: heading.text.trim(),
          fields: _fields(item, 'dd p'),
          cover: item.querySelector('dt img')?.attributes['src'] ?? '',
          page: page,
          withStatus: withStatus,
        );
        if (book != null) books.add(book);
      }
      return books;
    }
    throw Exception('$name 的页面结构变化，找不到书籍列表：$page');
  }

  /// 把一条列表记录转成 [Book]；链接或书名缺失时返回 null（跳过这条）。
  Book? _bookFrom({
    required String href,
    required String title,
    required Map<String, String> fields,
    required String cover,
    required Uri page,
    required bool withStatus,
  }) {
    if (href.isEmpty || title.isEmpty) return null;
    final String url = _absolute(page, href);
    final String artist = fields['播音'] ?? '';
    final String status = withStatus ? (fields['状态'] ?? '') : '';
    return Book.create(
      sourceId: id,
      rawId: url,
      title: title,
      author: fields['作者'] ?? '',
      coverUrl: TextUtils.fixUrl(cover),
      description: <String>[
        if (artist.isNotEmpty) '播音：$artist',
        if (status.isNotEmpty) status,
      ].join(' · '),
      sourceUrl: url,
      category: fields['类别'] ?? '',
      extra: <String, dynamic>{
        'artist': artist,
        'updatedAt': fields['时间'] ?? '',
      },
    );
  }

  /// 搜索页固定格式：`?s=ting-search-wd-关键词-p-页码.html`。
  Uri searchUri(String keyword, int page) => Uri.parse(
    '$site?s=ting-search-wd-${Uri.encodeComponent(keyword)}'
    '-p-${page < 1 ? 1 : page}.html',
  );

  /// 分类页第一页是目录本身，从第二页起是 `index2.html`、`index3.html`……
  Uri categoryUri(String path, int page) =>
      Uri.parse(page <= 1 ? '$site$path' : '$site${path}index$page.html');

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String word = keyword.trim();
    if (word.isEmpty) throw Exception('请输入要搜索的书名或作者');
    final Uri uri = searchUri(word, page);
    final Document doc = await _document(uri, referer: site);
    return _booksFrom(doc, uri, withStatus: false);
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final String name = category.trim();
    final String path = name.isEmpty
        ? categoryPaths.values.first
        : categoryPaths[name] ?? '';
    if (path.isEmpty) throw Exception('没有这个分类：$name');
    final Uri uri = categoryUri(path, page);
    final Document doc = await _document(uri, referer: site);
    return _booksFrom(doc, uri, withStatus: true);
  }

  @override
  Future<Book> detail(Book book) async {
    final String url = book.sourceUrl.isEmpty ? book.rawId : book.sourceUrl;
    final Uri uri = Uri.parse(url);
    final Document doc = await _document(uri, referer: site);
    final List<Chapter> chapters = <Chapter>[];
    for (final Element link in doc.querySelectorAll('.plist li a')) {
      final String href = _absolute(uri, link.attributes['href'] ?? '');
      final String title = link.text.trim();
      if (href.isEmpty || title.isEmpty) continue;
      chapters.add(Chapter(id: href, title: title, url: href));
    }
    if (chapters.isEmpty) {
      throw Exception('$name 的书籍页结构变化，找不到章节列表');
    }
    final String intro = doc.querySelector('.intro p')?.text.trim() ?? '';
    // 封面在 `.bookinfo .book .bimg img`（电脑版 / 手机版同一个类名）；
    // 旧的 `.pic img` 已经不存在，留着当兜底。
    final String cover = _firstAttr(doc, <String>[
      '.book .bimg img',
      '.bimg img',
      '.pic img',
    ], 'src');
    // 书籍页标题带着站点后缀，去掉「有声小说」这类尾巴。
    final String heading = (doc.querySelector('h1')?.text ?? '')
        .replaceFirst(RegExp(r'有声小说$'), '')
        .trim();
    return book.copyWith(
      title: heading.isEmpty ? book.title : heading,
      chapters: chapters,
      description: intro.isEmpty ? book.description : intro,
      coverUrl: cover.isEmpty ? book.coverUrl : TextUtils.fixUrl(cover),
    );
  }

  /// 从播放页地址里取「书号 / 集号」：`/武侠玄幻/1770/0-1.html`。
  static (String, String)? parsePlayPath(String path) {
    final Match? match = RegExp(r'/(\d+)/(\d+)-(\d+)\.html$').firstMatch(path);
    if (match == null) return null;
    return (match.group(1)!, match.group(3)!);
  }

  @override
  Future<Book?> importLink(String input) async {
    final String? value = TextUtils.extractUrl(input);
    if (value == null) return null;
    final Uri? uri = Uri.tryParse(value);
    if (uri == null || uri.host != Uri.parse(site).host) return null;
    // 只认书籍页：/<本站分类>/<书号>.html
    final Match? match = RegExp(r'^/([a-z]+)/(\d+)\.html$')
        .firstMatch(uri.path);
    if (match == null) return null;
    final String slug = '${match.group(1)}/';
    if (!categoryPaths.values.contains(slug)) return null;
    final Book book = Book.create(
      sourceId: id,
      rawId: value,
      title: match.group(2)!,
      sourceUrl: value,
    );
    return detail(book);
  }

  static String _firstAttr(Document doc, List<String> selectors, String name) {
    for (final String selector in selectors) {
      final String value =
          doc.querySelector(selector)?.attributes[name]?.trim() ?? '';
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  static String _meta(Document doc, String name) {
    final Element? element = doc.querySelector('meta[name="$name"]');
    return element?.attributes['content']?.trim() ?? '';
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final String pageUrl = chapter.url ?? '';
    final Uri? page = Uri.tryParse(pageUrl);
    if (page == null || page.host.isEmpty) {
      throw Exception('这条章节没有可播放的页面地址');
    }
    (String, String)? ref = parsePlayPath(page.path);
    if (ref == null) {
      // 地址不是标准格式时，退回读播放页自己的 meta（`_b` 书号 / `_cp` 集号）。
      final Document doc = await _document(page, referer: book.sourceUrl);
      final String bookId = _meta(doc, '_b');
      final String pageNo = _meta(doc, '_cp');
      if (bookId.isEmpty || pageNo.isEmpty) {
        throw Exception('无法从 $name 的播放页识别章节编号');
      }
      ref = (bookId, pageNo);
    }
    final (String bookId, String pageNo) = ref;
    final Uri api = Uri.parse('$site?s=api-getneoplay');
    final http.Response response = await _http.request(
      'POST',
      api,
      body: 'bookId=$bookId&isPay=0&page=$pageNo',
      extraHeaders: <String, String>{
        'Referer': pageUrl,
        'Content-Type': 'application/x-www-form-urlencoded',
      },
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('$name 的播放接口返回 HTTP ${response.statusCode}');
    }
    final String body = (await _http.decodeBody(
      response.bodyBytes,
      contentType: response.headers['content-type'],
    )).replaceAll('\uFEFF', '').trim();
    final dynamic decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw Exception('$name 的播放接口返回了无法识别的数据');
    }
    if (decoded is! Map<String, dynamic>) {
      throw Exception('$name 的播放接口返回了无法识别的数据');
    }
    final int status = decoded['status'] is int
        ? decoded['status'] as int
        : int.tryParse('${decoded['status'] ?? ''}') ?? 0;
    final List<String> candidates = <String>[
      '${decoded['ourl'] ?? ''}'.trim(),
      '${decoded['url'] ?? ''}'.trim(),
    ];
    final String audio = candidates.firstWhere(
      (String value) => value.startsWith('http'),
      orElse: () => '',
    );
    if (audio.isEmpty) {
      if (status == -1) {
        throw Exception('$name 上这一集已经不存在或已下架');
      }
      throw Exception('$name 没有给出这一集的音频地址，可能需要会员');
    }
    return Playable(
      kind: PlayableKind.audio,
      url: directAudioUrl(audio),
      headers: <String, String>{'Referer': site},
    );
  }
}

/// 念音听书网。
class NianYinSource extends CmsAudioSource {
  NianYinSource({super.httpClient}) : super(site: 'https://www.nianyin.com/');

  @override
  String get id => 'nianyin';

  @override
  String get name => '念音网';

  @override
  double get rating => 3.5;

  @override
  String get description => '念音听书网的有声小说、评书、相声小品等；部分内容需要会员，个别集的音频已下架。';
}

/// 有听网（与念音网同一套网站程序）。
class YouTingSource extends CmsAudioSource {
  YouTingSource({super.httpClient}) : super(site: 'https://www.ting15.com/');

  @override
  String get id => 'youting';

  @override
  String get name => '有听网';

  @override
  double get rating => 3.5;

  @override
  String get description => '有听网的有声小说、评书、相声小品等；部分内容需要会员，个别集的音频已下架。';
}
