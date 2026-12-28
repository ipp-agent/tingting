import '../../models.dart';
import '../source.dart';
import 'js_engine_adapter.dart';
import 'js_plugin_host.dart';
import 'plugin_package.dart';

class JsPluginSourceException implements Exception {
  const JsPluginSourceException(this.message);

  final String message;

  @override
  String toString() => 'JsPluginSourceException: $message';
}

class JsPluginSource extends ContentSource {
  factory JsPluginSource({
    required String pluginId,
    required JsSourceMetadata metadata,
    required JsEngineAdapter engine,
  }) => JsPluginSource._(pluginId, metadata, engine);

  JsPluginSource._(this._pluginId, this._metadata, this._engine)
    : _categories = List<JsCategory>.from(_metadata.categories);

  final String _pluginId;
  final JsSourceMetadata _metadata;
  final JsEngineAdapter _engine;
  List<JsCategory> _categories;

  String get rawSourceId => _metadata.id;

  @override
  String get id => 'js_${_pluginId}_${_metadata.id}';

  @override
  String get name => _metadata.name;

  @override
  String get description => _metadata.description;

  @override
  String get group => _metadata.group;

  @override
  bool get supportsSearch => _metadata.supportsSearch;

  @override
  bool get supportsCatalog => _metadata.supportsCatalog;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => List<String>.unmodifiable(
    _categories.map((JsCategory category) => category.name),
  );

  /// 初始化一个包引擎并为其全部 registerSource 创建应用源。
  /// 引擎在成功后由调用方持有，所有源共享它；失败时在这里释放。
  static Future<List<JsPluginSource>> load(
    PluginPackage package,
    JsEngineAdapter engine, {
    required JsPluginHost host,
  }) async {
    try {
      await engine.initialize(package.scripts, host: host);
      final List<JsSourceMetadata> metadata = await engine.listSources();
      return List<JsPluginSource>.unmodifiable(
        metadata.map(
          (JsSourceMetadata item) => JsPluginSource(
            pluginId: package.id,
            metadata: item,
            engine: engine,
          ),
        ),
      );
    } catch (_) {
      await engine.dispose();
      rethrow;
    }
  }

  Future<List<JsCategory>> categoryMenus() async {
    if (!_metadata.methods.contains('categoryMenus')) {
      return List<JsCategory>.unmodifiable(_categories);
    }
    final dynamic result = await _call('categoryMenus', <String, dynamic>{});
    final List<JsCategory> parsed = _parseCategories(result);
    _categories = parsed;
    return List<JsCategory>.unmodifiable(parsed);
  }

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String word = keyword.trim();
    if (!supportsSearch || word.isEmpty) return <Book>[];
    final dynamic result = await _call('search', <String, dynamic>{
      'keyword': word,
      'page': page,
    });
    return _booksFrom(result);
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    if (!supportsCatalog || !_metadata.methods.contains('categoryPage')) {
      return <Book>[];
    }
    if (_categories.isEmpty && _metadata.methods.contains('categoryMenus')) {
      await categoryMenus();
    }
    JsCategory? selected;
    for (final JsCategory item in _categories) {
      if (category.trim().isEmpty ||
          item.name == category.trim() ||
          item.id == category.trim()) {
        selected = item;
        break;
      }
    }
    final String categoryName = selected?.name ?? category.trim();
    final String categoryId = selected?.id ?? category.trim();
    final dynamic result = await _call('categoryPage', <String, dynamic>{
      'category': categoryId,
      'categoryId': categoryId,
      'categoryName': categoryName,
      'page': page,
    });
    return _booksFrom(result, category: categoryName);
  }

  @override
  Future<Book> detail(Book book) async {
    if (!_metadata.methods.contains('bookDetail')) return book;
    final dynamic result = await _call('bookDetail', <String, dynamic>{
      'id': book.rawId,
      'bookId': book.rawId,
      'book': book.toJson(),
    });
    if (result == null) return book;
    dynamic value = result;
    if (value is List && value.length == 1) value = value.single;
    return _bookFrom(value, existing: book);
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    if (!_metadata.methods.contains('audio')) {
      throw JsPluginSourceException('$name 没有实现 audio 方法');
    }
    final dynamic result = await _call('audio', <String, dynamic>{
      'bookId': book.rawId,
      'chapterId': chapter.id,
      'chapterUrl': chapter.url ?? '',
      'book': book.toJson(),
      'chapter': chapter.toJson(),
    });
    if (result is String) {
      return _playableFrom(<String, dynamic>{'url': result});
    }
    return _playableFrom(_map(result, method: 'audio'));
  }

  Future<dynamic> _call(String method, Map<String, dynamic> arguments) async {
    try {
      return await _engine.callSource(rawSourceId, method, arguments);
    } catch (error) {
      throw JsPluginSourceException('$name.$method 调用失败：$error');
    }
  }

  List<Book> _booksFrom(dynamic result, {String category = ''}) {
    dynamic items = result;
    if (result is Map) {
      items =
          result['books'] ??
          result['items'] ??
          result['list'] ??
          result['data'] ??
          result['results'];
    }
    if (items is! List) {
      throw JsPluginSourceException('$name 的列表方法必须返回数组或包含 items 的对象');
    }
    return List<Book>.unmodifiable(
      items.asMap().entries.map((MapEntry<int, dynamic> entry) {
        try {
          return _bookFrom(entry.value, category: category);
        } catch (error) {
          throw JsPluginSourceException(
            '$name 的列表第 ${entry.key + 1} 项无效：$error',
          );
        }
      }),
    );
  }

  Book _bookFrom(dynamic result, {Book? existing, String category = ''}) {
    final Map<String, dynamic> json = _map(result, method: 'book');
    final String title = _string(json, const <String>[
      'title',
      'name',
      'bookName',
    ], fallback: existing?.title ?? '');
    if (title.isEmpty) throw const FormatException('缺少书名');
    final String sourceUrl = _string(json, const <String>[
      'sourceUrl',
      'url',
      'link',
    ], fallback: existing?.sourceUrl ?? '');
    final String rawId = _string(json, const <String>[
      'rawId',
      'id',
      'bookId',
    ], fallback: existing?.rawId ?? sourceUrl);
    if (rawId.isEmpty) throw const FormatException('缺少书籍 id');
    final String intro = _string(json, const <String>[
      'intro',
      'summary',
    ], fallback: existing?.extra['intro']?.toString() ?? '');
    final String description = _string(json, const <String>[
      'description',
      'intro',
      'summary',
    ], fallback: existing?.description ?? intro);
    final dynamic rawChapters = json['chapters'] ?? json['episodes'];
    final List<Chapter> chapters = rawChapters is List
        ? List<Chapter>.unmodifiable(
            rawChapters.asMap().entries.map(
              (MapEntry<int, dynamic> entry) =>
                  _chapterFrom(entry.value, entry.key),
            ),
          )
        : existing?.chapters ?? const <Chapter>[];
    return Book.create(
      sourceId: id,
      rawId: rawId,
      title: title,
      author: _string(json, const <String>[
        'author',
        'artist',
        'speaker',
      ], fallback: existing?.author ?? ''),
      coverUrl: _string(json, const <String>[
        'coverUrl',
        'cover',
        'image',
      ], fallback: existing?.coverUrl ?? ''),
      description: description,
      sourceUrl: sourceUrl,
      category: _string(json, const <String>[
        'category',
      ], fallback: category.isNotEmpty ? category : existing?.category ?? ''),
      chapters: chapters,
      extra: <String, dynamic>{
        ...?existing?.extra,
        ...json,
        if (intro.isNotEmpty) 'intro': intro,
        if (json['status'] != null) 'status': json['status'],
      },
    );
  }

  Chapter _chapterFrom(dynamic result, int index) {
    if (result is String) {
      return Chapter(id: '$index', title: '第 ${index + 1} 集', url: result);
    }
    final Map<String, dynamic> json = _map(result, method: 'chapter');
    final String url = _string(json, const <String>[
      'url',
      'chapterUrl',
      'link',
    ]);
    return Chapter(
      id: _string(json, const <String>[
        'id',
        'chapterId',
      ], fallback: url.isNotEmpty ? url : '$index'),
      title: _string(json, const <String>[
        'title',
        'name',
      ], fallback: '第 ${index + 1} 集'),
      url: url.isEmpty ? null : url,
      duration: _duration(json),
      extra: json,
    );
  }

  Playable _playableFrom(Map<String, dynamic> json) {
    dynamic audio = json['audio'];
    if (audio is Map) audio = audio['url'];
    final String url =
        _string(json, const <String>['url', 'audioUrl', 'playUrl']).isNotEmpty
        ? _string(json, const <String>['url', 'audioUrl', 'playUrl'])
        : audio?.toString() ?? '';
    if (url.trim().isEmpty) {
      throw JsPluginSourceException('$name.audio 没有返回音频地址');
    }
    final dynamic rawHeaders = json['headers'];
    final Map<String, String> headers = <String, String>{};
    if (rawHeaders is Map) {
      for (final MapEntry<dynamic, dynamic> entry in rawHeaders.entries) {
        headers['${entry.key}'] = '${entry.value}';
      }
    }
    final String rawKind = '${json['kind'] ?? json['type'] ?? 'audio'}';
    final PlayableKind kind = switch (rawKind) {
      'dash' || 'dashAudio' || 'dash_audio' => PlayableKind.dashAudio,
      'external' => PlayableKind.external,
      _ => PlayableKind.audio,
    };
    return Playable(
      kind: kind,
      url: url.trim(),
      headers: Map<String, String>.unmodifiable(headers),
      mimeType: json['mimeType']?.toString() ?? json['mime']?.toString(),
      live: _bool(json['live'] ?? json['isLive']),
    );
  }

  static List<JsCategory> _parseCategories(dynamic result) {
    dynamic items = result;
    if (result is Map) {
      items = result['categories'] ?? result['items'] ?? result['data'];
      if (items == null) {
        return List<JsCategory>.unmodifiable(
          result.entries.map(
            (MapEntry<dynamic, dynamic> entry) =>
                JsCategory(id: '${entry.value}', name: '${entry.key}'),
          ),
        );
      }
    }
    if (items is! List) {
      throw const JsPluginSourceException('categoryMenus 必须返回数组或分类对象');
    }
    return List<JsCategory>.unmodifiable(items.map(JsCategory.fromJson));
  }

  static Map<String, dynamic> _map(dynamic value, {required String method}) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map(
        (dynamic key, dynamic item) => MapEntry<String, dynamic>('$key', item),
      );
    }
    throw JsPluginSourceException('$method 必须返回 JSON 对象');
  }

  static String _string(
    Map<String, dynamic> json,
    List<String> keys, {
    String fallback = '',
  }) {
    for (final String key in keys) {
      final dynamic value = json[key];
      if (value != null && value.toString().trim().isNotEmpty) {
        return value.toString().trim();
      }
    }
    return fallback;
  }

  static bool _bool(dynamic value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    return value?.toString().toLowerCase() == 'true' ||
        value?.toString() == '1';
  }

  static Duration? _duration(Map<String, dynamic> json) {
    final dynamic milliseconds = json['durationMs'];
    if (milliseconds is num) {
      return Duration(milliseconds: milliseconds.round());
    }
    final dynamic seconds = json['durationSeconds'] ?? json['duration'];
    if (seconds is num) return Duration(milliseconds: (seconds * 1000).round());
    if (seconds is String && seconds.contains(':')) {
      final List<int> parts = seconds
          .split(':')
          .map(int.tryParse)
          .whereType<int>()
          .toList();
      if (parts.length == 2) {
        return Duration(minutes: parts[0], seconds: parts[1]);
      }
      if (parts.length == 3) {
        return Duration(hours: parts[0], minutes: parts[1], seconds: parts[2]);
      }
    }
    return null;
  }
}
