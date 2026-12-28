import 'dart:convert';

/// 统一的音频/章节播放描述。
enum PlayableKind { audio, dashAudio, external, stream }

class Playable {
  final PlayableKind kind;
  final String url;
  final Map<String, String> headers;
  final String? mimeType;

  /// 直播流：没有总时长、不能拖动进度，进度也不写进历史记录。
  final bool live;

  /// 这一集是从本地缓存播放的（播放页据此显示「缓存」标记）。
  final bool cached;

  const Playable({
    required this.kind,
    required this.url,
    this.headers = const <String, String>{},
    this.mimeType,
    this.live = false,
    this.cached = false,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
    'kind': kind.index,
    'url': url,
    'headers': headers,
    'mimeType': mimeType,
    'live': live,
    'cached': cached,
  };

  factory Playable.fromJson(Map<String, dynamic> json) => Playable(
    kind: PlayableKind.values[json['kind'] as int? ?? 0],
    url: json['url'] as String? ?? '',
    headers: (json['headers'] as Map? ?? <String, dynamic>{}).map(
      (dynamic k, dynamic v) => MapEntry<String, String>('$k', '$v'),
    ),
    mimeType: json['mimeType'] as String?,
    live: json['live'] as bool? ?? false,
    cached: json['cached'] as bool? ?? false,
  );
}

/// 章节。extra 用来放各数据源解析出来的中间字段（cid、enclosure 等）。
class Chapter {
  final String id;
  final String title;
  final String? url;
  final Duration? duration;
  final Map<String, dynamic> extra;

  const Chapter({
    required this.id,
    required this.title,
    this.url,
    this.duration,
    this.extra = const <String, dynamic>{},
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'url': url,
    'durationMs': duration?.inMilliseconds,
    'extra': extra,
  };

  factory Chapter.fromJson(Map<String, dynamic> json) => Chapter(
    id: json['id'] as String? ?? '',
    title: json['title'] as String? ?? '',
    url: json['url'] as String?,
    duration: json['durationMs'] == null
        ? null
        : Duration(milliseconds: json['durationMs'] as int),
    extra: Map<String, dynamic>.from(
      json['extra'] as Map? ?? <String, dynamic>{},
    ),
  );
}

/// 一本书 / 一个节目 / 一个合集。
class Book {
  final String id;
  final String sourceId;
  final String rawId;
  final String title;
  final String author;
  final String coverUrl;
  final String description;
  final String sourceUrl;
  final String category;
  final List<Chapter> chapters;
  final Map<String, dynamic> extra;

  const Book({
    required this.id,
    required this.sourceId,
    required this.rawId,
    required this.title,
    required this.author,
    required this.coverUrl,
    required this.description,
    required this.sourceUrl,
    required this.category,
    this.chapters = const <Chapter>[],
    this.extra = const <String, dynamic>{},
  });

  factory Book.create({
    required String sourceId,
    required String rawId,
    required String title,
    String author = '',
    String coverUrl = '',
    String description = '',
    String sourceUrl = '',
    String category = '',
    List<Chapter> chapters = const <Chapter>[],
    Map<String, dynamic> extra = const <String, dynamic>{},
  }) {
    return Book(
      id: '$sourceId:$rawId',
      sourceId: sourceId,
      rawId: rawId,
      title: title,
      author: author,
      coverUrl: coverUrl,
      description: description,
      sourceUrl: sourceUrl,
      category: category,
      chapters: chapters,
      extra: extra,
    );
  }

  Book copyWith({
    String? title,
    String? author,
    String? coverUrl,
    String? description,
    String? sourceUrl,
    String? category,
    List<Chapter>? chapters,
    Map<String, dynamic>? extra,
  }) {
    return Book(
      id: id,
      sourceId: sourceId,
      rawId: rawId,
      title: title ?? this.title,
      author: author ?? this.author,
      coverUrl: coverUrl ?? this.coverUrl,
      description: description ?? this.description,
      sourceUrl: sourceUrl ?? this.sourceUrl,
      category: category ?? this.category,
      chapters: chapters ?? this.chapters,
      extra: extra ?? this.extra,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'sourceId': sourceId,
    'rawId': rawId,
    'title': title,
    'author': author,
    'coverUrl': coverUrl,
    'description': description,
    'sourceUrl': sourceUrl,
    'category': category,
    'chapters': chapters.map((Chapter c) => c.toJson()).toList(),
    'extra': extra,
  };

  factory Book.fromJson(Map<String, dynamic> json) => Book(
    id: json['id'] as String? ?? '',
    sourceId: json['sourceId'] as String? ?? '',
    rawId: json['rawId'] as String? ?? '',
    title: json['title'] as String? ?? '',
    author: json['author'] as String? ?? '',
    coverUrl: json['coverUrl'] as String? ?? '',
    description: json['description'] as String? ?? '',
    sourceUrl: json['sourceUrl'] as String? ?? '',
    category: json['category'] as String? ?? '',
    chapters: (json['chapters'] as List? ?? <dynamic>[])
        .map((dynamic e) => Chapter.fromJson(e as Map<String, dynamic>))
        .toList(),
    extra: Map<String, dynamic>.from(
      json['extra'] as Map? ?? <String, dynamic>{},
    ),
  );

  static List<Book> decodeList(String value) {
    if (value.isEmpty) return <Book>[];
    try {
      final decoded = jsonDecode(value) as List;
      return decoded
          .map((dynamic e) => Book.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return <Book>[];
    }
  }

  static String encodeList(List<Book> books) =>
      jsonEncode(books.map((Book b) => b.toJson()).toList());
}

/// 一个数据源的登录态：Cookie 字符串 + 额外请求头。
///
/// 额外请求头给需要动态签名的站点用（喜马拉雅的 `xm-sign` 由登录页里的
/// WebView 捕获后随 Cookie 一起落盘），避免源内部依赖 UI 或 MethodChannel。
class SourceLogin {
  const SourceLogin({
    this.cookies = '',
    this.headers = const <String, String>{},
  });

  final String cookies;
  final Map<String, String> headers;

  bool get isLoggedIn => cookies.trim().isNotEmpty;

  /// 解析成 key → value，方便源按名字取 SESSDATA / xmst 等字段。
  Map<String, String> get cookieMap => CookieParser.parse(cookies);

  Map<String, dynamic> toJson() => <String, dynamic>{
    'cookies': cookies,
    'headers': headers,
  };

  factory SourceLogin.fromJson(Map<String, dynamic> json) => SourceLogin(
    cookies: json['cookies'] as String? ?? '',
    headers: (json['headers'] as Map? ?? <String, dynamic>{}).map(
      (dynamic k, dynamic v) => MapEntry<String, String>('$k', '$v'),
    ),
  );
}

/// Cookie 字符串解析工具（纯函数，便于单元测试）。
class CookieParser {
  const CookieParser._();

  static Map<String, String> parse(String raw) {
    final Map<String, String> result = <String, String>{};
    for (final String part in raw.split(';')) {
      final int index = part.indexOf('=');
      if (index <= 0) continue;
      final String key = part.substring(0, index).trim();
      final String value = part.substring(index + 1).trim();
      if (key.isNotEmpty) result[key] = value;
    }
    return result;
  }

  static String stringify(Map<String, String> cookies) => cookies.entries
      .map((MapEntry<String, String> e) => '${e.key}=${e.value}')
      .join('; ');
}

/// 数据源运行所需的上下文，全部由用户在设置里提供。
class SourceContext {
  const SourceContext({
    this.biliSessData = '',
    this.customFeeds = const <String>[],
    this.webdavUrl = '',
    this.webdavUser = '',
    this.webdavPassword = '',
    this.localPath = '',
    this.logins = const <String, SourceLogin>{},
  });

  final String biliSessData;
  final List<String> customFeeds;
  final String webdavUrl;
  final String webdavUser;
  final String webdavPassword;
  final String localPath;

  /// 按源 id 存放的登录态。由控制器在每次配置源时从登录仓库注入。
  final Map<String, SourceLogin> logins;

  SourceLogin loginFor(String sourceId) =>
      logins[sourceId] ?? const SourceLogin();

  /// 兼容旧字段：B 站源优先读登录仓库里的 Cookie。
  String cookieFor(String sourceId) => loginFor(sourceId).cookies.isNotEmpty
      ? loginFor(sourceId).cookies
      : biliSessData;

  SourceContext withLogins(Map<String, SourceLogin> values) => SourceContext(
    biliSessData: biliSessData,
    customFeeds: customFeeds,
    webdavUrl: webdavUrl,
    webdavUser: webdavUser,
    webdavPassword: webdavPassword,
    localPath: localPath,
    logins: values,
  );

  SourceContext copyWith({
    String? biliSessData,
    List<String>? customFeeds,
    String? webdavUrl,
    String? webdavUser,
    String? webdavPassword,
    String? localPath,
    Map<String, SourceLogin>? logins,
  }) {
    return SourceContext(
      biliSessData: biliSessData ?? this.biliSessData,
      customFeeds: customFeeds ?? this.customFeeds,
      webdavUrl: webdavUrl ?? this.webdavUrl,
      webdavUser: webdavUser ?? this.webdavUser,
      webdavPassword: webdavPassword ?? this.webdavPassword,
      localPath: localPath ?? this.localPath,
      logins: logins ?? this.logins,
    );
  }
}

/// 源在搜索 / 详情 / 解析时抛出，表示「需要登录或登录已过期」。
///
/// 控制器捕获后打开应用内 WebView 登录页，登录成功自动重试原操作。
class LoginRequiredException implements Exception {
  const LoginRequiredException(this.sourceId, {this.message = '登录后才能继续'});

  final String sourceId;
  final String message;

  @override
  String toString() => 'LoginRequiredException: $message';
}
