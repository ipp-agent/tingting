import 'package:just_audio/just_audio.dart';

import '../models.dart';

/// 需要直接提供 just_audio 流的数据源，例如 SMB 随机访问文件。
/// URI 仍可放在 [Playable] 中作为稳定标识，但播放器必须使用这里创建的源。
abstract interface class StreamingContentSource {
  Future<AudioSource> createAudioSource(
    Book book,
    Chapter chapter, {
    Object? tag,
  });
}

/// 目录中的一个可选项；[value] 原样传给 [ContentSource.catalog]。
class SourceCategoryTab {
  const SourceCategoryTab({required this.title, required this.value});

  final String title;
  final String value;
}

/// 一组目录选项，对应浏览页的一级频道和二级筛选。
class SourceCategoryGroup {
  const SourceCategoryGroup({this.title = '', required this.tabs});

  final String title;
  final List<SourceCategoryTab> tabs;
}

/// 所有数据源的契约。应用本身不内置任何音频内容。
abstract class ContentSource {
  String get id;
  String get name;
  String get description;

  /// 书源页的分组标签。默认归到「在线内容」，本地 / 订阅类各自覆盖。
  String get group => '在线内容';

  /// 标记依赖用户自己的订阅、文件或存储配置的数据源。
  bool get isPersonalResource => false;

  /// 书源的热度；0 表示未提供，不展示。
  int get popularity => 0;

  /// 推荐指数（0–5 星）；0 表示未评分，不展示。
  double get rating => 0;

  /// 该源是否包含广告（用于在书源卡片上提示）。
  bool get hasAds => false;

  bool get supportsSearch;
  bool get supportsCatalog;
  bool get supportsImport;
  List<String> get categories => const <String>[];

  /// 两级目录。旧源默认只有一个无标题分组，分类字符串保持不变。
  Future<List<SourceCategoryGroup>> categoryGroups() async {
    final List<String> oldCategories = categories;
    if (oldCategories.isEmpty) return const <SourceCategoryGroup>[];
    return <SourceCategoryGroup>[
      SourceCategoryGroup(
        tabs: <SourceCategoryTab>[
          for (final String category in oldCategories)
            SourceCategoryTab(title: category, value: category),
        ],
      ),
    ];
  }

  /// 源需要账号登录时返回 true。
  bool get needsLogin => false;

  /// 应用内 WebView 打开的登录页地址。
  String get loginUrl => '';

  /// 判断登录成功的标志性 Cookie 名（任一命中即可）。
  List<String> get loginCookieKeys => const <String>[];

  /// 登录页里需要 Hook 捕获的请求头名（如喜马拉雅的 xm-sign）。
  /// 为空表示只采集 Cookie。
  String get signatureHeader => '';

  void configure(SourceContext context) {}

  Future<List<Book>> search(String keyword, {int page = 1}) async => <Book>[];

  Future<List<Book>> catalog({String category = '', int page = 1}) async =>
      <Book>[];

  Future<Book> detail(Book book) async => book;

  Future<Playable> resolve(Book book, Chapter chapter);

  /// 从用户粘贴的分享文本 / 链接中导入一本书。
  Future<Book?> importLink(String input) async => null;
}
