import 'dart:convert';

/// 自定义书源的规则描述（JSON 文件即一份书源）。
///
/// 设计目标是「够用」而不是复刻阅读 App 的完整规则系统：
/// * 每个请求是一条 URL 模板，`{keyword}` / `{id}` / `{category}` 会被替换；
/// * 字段取值支持三种写法：JSON 路径 `$.data.list[*].title`、
///   正则 `regex:...`、普通字符串（可含占位符）；
/// * 列表项既可以是 JSON 数组，也可以是正则切出来的 HTML 片段。
class SourceRule {
  const SourceRule({
    required this.id,
    required this.name,
    this.group = '自定义',
    this.description = '',
    required this.home,
    this.headers = const <String, String>{},
    this.categories = const <String, String>{},
    this.popularity = 0,
    this.rating = 0,
    this.hasAds = false,
    this.search,
    this.catalog,
    this.detail,
    this.play,
  });

  final String id;
  final String name;
  final String group;
  final String description;
  final String home;
  final Map<String, String> headers;

  /// 源元数据（可选）：热度、推荐指数（0–5 星）、是否含广告。
  final int popularity;
  final double rating;
  final bool hasAds;

  /// 模块名 → 列表 URL（相对 home 或绝对地址）。
  final Map<String, String> categories;
  final ListRule? search;
  final ListRule? catalog;
  final DetailRule? detail;
  final PlayRule? play;

  bool get supportsSearch => search != null;
  bool get supportsCatalog => categories.isNotEmpty && catalog != null;

  static int _intValue(Object? value) {
    if (value is num && value.isFinite) {
      return value.toInt() < 0 ? 0 : value.toInt();
    }
    return 0;
  }

  static double _doubleValue(Object? value) {
    if (value is num && value.isFinite) {
      final double v = value.toDouble();
      return v < 0 ? 0 : v;
    }
    return 0;
  }

  static SourceRule? tryParse(String text) {
    try {
      final dynamic decoded = jsonDecode(text);
      if (decoded is! Map<String, dynamic>) return null;
      return SourceRule.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  factory SourceRule.fromJson(Map<String, dynamic> json) {
    Map<String, String> stringMap(dynamic raw) => <String, String>{
      if (raw is Map)
        for (final MapEntry<dynamic, dynamic> entry in raw.entries)
          '${entry.key}': '${entry.value}',
    };

    return SourceRule(
      id: '${json['id'] ?? ''}'.trim(),
      name: '${json['name'] ?? ''}'.trim(),
      group: '${json['group'] ?? '自定义'}'.trim(),
      description: '${json['description'] ?? ''}'.trim(),
      home: '${json['home'] ?? ''}'.trim(),
      headers: stringMap(json['headers']),
      categories: stringMap(json['categories']),
      popularity: _intValue(json['popularity']),
      rating: _doubleValue(json['rating']).clamp(0.0, 5.0),
      hasAds: json['hasAds'] == true,
      search: json['search'] is Map<String, dynamic>
          ? ListRule.fromJson(json['search'] as Map<String, dynamic>)
          : null,
      catalog: json['catalog'] is Map<String, dynamic>
          ? ListRule.fromJson(json['catalog'] as Map<String, dynamic>)
          : null,
      detail: json['detail'] is Map<String, dynamic>
          ? DetailRule.fromJson(json['detail'] as Map<String, dynamic>)
          : null,
      play: json['play'] is Map<String, dynamic>
          ? PlayRule.fromJson(json['play'] as Map<String, dynamic>)
          : null,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'group': group,
    'description': description,
    'home': home,
    if (headers.isNotEmpty) 'headers': headers,
    if (categories.isNotEmpty) 'categories': categories,
    if (popularity > 0) 'popularity': popularity,
    if (rating > 0) 'rating': rating,
    if (hasAds) 'hasAds': true,
    if (search != null) 'search': search!.toJson(),
    if (catalog != null) 'catalog': catalog!.toJson(),
    if (detail != null) 'detail': detail!.toJson(),
    if (play != null) 'play': play!.toJson(),
  };

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());

  /// 返回第一条错误信息，null 表示合法。
  String? validate() {
    if (id.isEmpty) return '缺少 id';
    if (!RegExp(r'^[A-Za-z0-9_]+$').hasMatch(id)) {
      return 'id 只能包含字母、数字和下划线';
    }
    if (name.isEmpty) return '缺少 name';
    if (home.isEmpty || !home.startsWith('http')) return 'home 必须是 http(s) 地址';
    if (search == null && (catalog == null || categories.isEmpty)) {
      return '至少要配置 search 或 catalog（catalog 需要 categories）';
    }
    if (search != null && search!.items.isEmpty) return 'search.items 不能为空';
    if (catalog != null && catalog!.items.isEmpty) return 'catalog.items 不能为空';
    if (detail != null && detail!.chapters.isEmpty) {
      return 'detail.chapters 不能为空';
    }
    if (play == null || play!.audio.isEmpty) return 'play.audio 不能为空';
    return null;
  }
}

/// 搜索 / 分类列表的规则。
class ListRule {
  const ListRule({
    required this.url,
    required this.items,
    this.id = '',
    this.title = '',
    this.author = '',
    this.cover = '',
    this.description = '',
    this.wherePath = '',
    this.whereContains = '',
  });

  final String url;
  final String items;
  final String id;
  final String title;
  final String author;
  final String cover;
  final String description;

  /// 条目过滤：`$.format` 含 `MP3` 之类的子串匹配，用于 IA 的文件列表挑选。
  final String wherePath;
  final String whereContains;

  factory ListRule.fromJson(Map<String, dynamic> json) => ListRule(
    url: '${json['url'] ?? ''}',
    items: '${json['items'] ?? ''}',
    id: '${json['id'] ?? ''}',
    title: '${json['title'] ?? ''}',
    author: '${json['author'] ?? ''}',
    cover: '${json['cover'] ?? ''}',
    description: '${json['description'] ?? ''}',
    wherePath: '${json['where']?['path'] ?? ''}',
    whereContains: '${json['where']?['contains'] ?? ''}',
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'url': url,
    'items': items,
    if (id.isNotEmpty) 'id': id,
    if (title.isNotEmpty) 'title': title,
    if (author.isNotEmpty) 'author': author,
    if (cover.isNotEmpty) 'cover': cover,
    if (description.isNotEmpty) 'description': description,
  };
}

/// 详情页 / 目录的规则。
class DetailRule {
  const DetailRule({
    required this.url,
    this.title = '',
    this.author = '',
    this.cover = '',
    this.description = '',
    required this.chapters,
    this.chapterId = '',
    this.chapterTitle = '',
    this.chapterUrl = '',
    this.chapterUrlPrefix = '',
    this.chapterTitleStrip = '',
    this.wherePath = '',
    this.whereContains = '',
  });

  final String url;
  final String title;
  final String author;
  final String cover;
  final String description;
  final String chapters;
  final String chapterId;
  final String chapterTitle;
  final String chapterUrl;

  /// 章节地址前缀，例如 `https://archive.org/download/{id}/`。
  final String chapterUrlPrefix;

  /// 章节名后缀清理，正则，例如 `\\.mp3$`。
  final String chapterTitleStrip;

  /// 章节条目过滤（同 [ListRule]）：`$.format` 含 `MP3`。
  final String wherePath;
  final String whereContains;

  factory DetailRule.fromJson(Map<String, dynamic> json) => DetailRule(
    url: '${json['url'] ?? ''}',
    title: '${json['title'] ?? ''}',
    author: '${json['author'] ?? ''}',
    cover: '${json['cover'] ?? ''}',
    description: '${json['description'] ?? ''}',
    chapters: '${json['chapters'] ?? ''}',
    chapterId: '${json['chapterId'] ?? ''}',
    chapterTitle: '${json['chapterTitle'] ?? ''}',
    chapterUrl: '${json['chapterUrl'] ?? ''}',
    chapterUrlPrefix: '${json['chapterUrlPrefix'] ?? ''}',
    chapterTitleStrip: '${json['chapterTitleStrip'] ?? ''}',
    wherePath: '${json['where']?['path'] ?? ''}',
    whereContains: '${json['where']?['contains'] ?? ''}',
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'url': url,
    if (title.isNotEmpty) 'title': title,
    if (author.isNotEmpty) 'author': author,
    if (cover.isNotEmpty) 'cover': cover,
    if (description.isNotEmpty) 'description': description,
    'chapters': chapters,
    if (chapterId.isNotEmpty) 'chapterId': chapterId,
    if (chapterTitle.isNotEmpty) 'chapterTitle': chapterTitle,
    if (chapterUrl.isNotEmpty) 'chapterUrl': chapterUrl,
  };
}

/// 播放规则：请求哪一页、从里面怎么取音频地址。
class PlayRule {
  const PlayRule({this.url = '', required this.audio});

  /// 默认用章节的 url；留空即可。
  final String url;
  final String audio;

  factory PlayRule.fromJson(Map<String, dynamic> json) =>
      PlayRule(url: '${json['url'] ?? ''}', audio: '${json['audio'] ?? ''}');

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (url.isNotEmpty) 'url': url,
    'audio': audio,
  };
}
