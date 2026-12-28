import '../models.dart';
import '../services/text_utils.dart';
import 'podcast_source.dart';

/// 用户自己添加的 RSS 订阅源。
class CustomRssSource extends PodcastSource {
  SourceContext _context = const SourceContext();

  @override
  String get id => 'custom_rss';

  @override
  String get name => '自定义 RSS';

  @override
  String get description => '添加任意公开音频 RSS 地址，作为你自己的书源。';

  @override
  bool get isPersonalResource => true;

  @override
  bool get supportsImport => true;

  @override
  void configure(SourceContext context) {
    _context = context;
  }

  @override
  bool acceptFeed(String feedUrl) => true;

  Future<List<Book>> _all() => booksFromFeeds(_context.customFeeds);

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) => _all();

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final query = keyword.trim().toLowerCase();
    if (query.isEmpty) return _all();
    final books = await _all();
    return books
        .where(
          (Book book) =>
              book.title.toLowerCase().contains(query) ||
              book.description.toLowerCase().contains(query) ||
              book.author.toLowerCase().contains(query),
        )
        .toList();
  }

  @override
  Future<Book?> importLink(String input) async {
    final url = TextUtils.extractUrl(input);
    if (url == null) return null;
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      return null;
    }
    final lower = url.toLowerCase();
    if (!(lower.endsWith('.xml') ||
        lower.endsWith('.rss') ||
        lower.contains('feed') ||
        lower.contains('rss'))) {
      return null;
    }
    return bookFromFeed(url);
  }
}
