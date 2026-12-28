import 'js_plugin_host.dart';
import 'plugin_package.dart';

abstract interface class JsEngineAdapter {
  /// 按顺序初始化 ZIP 中声明的脚本；其他 ZIP 条目不会传给引擎。
  Future<void> initialize(
    List<PluginScript> scripts, {
    required JsPluginHost host,
  });

  Future<List<JsSourceMetadata>> listSources();

  /// 调用源方法并返回 JSON 解码后的 Map/List/String/数字/bool/null。
  Future<dynamic> callSource(
    String sourceId,
    String method,
    Map<String, dynamic> arguments,
  );

  Future<void> dispose();
}

typedef JsEngineFactory = JsEngineAdapter Function();

class JsCategory {
  const JsCategory({required this.id, required this.name});

  final String id;
  final String name;

  factory JsCategory.fromJson(dynamic json) {
    if (json is String) return JsCategory(id: json, name: json);
    if (json is! Map) throw const FormatException('分类必须是字符串或对象');
    final String name =
        '${json['name'] ?? json['title'] ?? json['label'] ?? ''}'.trim();
    final String id =
        '${json['id'] ?? json['value'] ?? json['category'] ?? name}'.trim();
    if (name.isEmpty || id.isEmpty) {
      throw const FormatException('分类缺少 id 或 name');
    }
    return JsCategory(id: id, name: name);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{'id': id, 'name': name};
}

class JsSourceMetadata {
  const JsSourceMetadata({
    required this.id,
    required this.name,
    this.description = '',
    this.group = 'JS 插件',
    this.methods = const <String>{},
    this.categories = const <JsCategory>[],
  });

  final String id;
  final String name;
  final String description;
  final String group;
  final Set<String> methods;
  final List<JsCategory> categories;

  bool get supportsSearch => methods.contains('search');
  bool get supportsCatalog =>
      methods.contains('categoryPage') || methods.contains('categoryMenus');

  factory JsSourceMetadata.fromJson(Map<String, dynamic> json) {
    final String id = '${json['id'] ?? ''}'.trim();
    if (id.isEmpty) throw const FormatException('JS 源缺少 id');
    final Set<String> methods = <String>{};
    final dynamic rawMethods = json['methods'];
    if (rawMethods is List) {
      methods.addAll(rawMethods.map((dynamic value) => '$value'));
    }
    for (final String method in const <String>[
      'search',
      'categoryMenus',
      'categoryPage',
      'bookDetail',
      'audio',
    ]) {
      if (json[method] == true) methods.add(method);
    }
    final dynamic rawCategories = json['categories'];
    return JsSourceMetadata(
      id: id,
      name: '${json['name'] ?? id}'.trim(),
      description: '${json['description'] ?? ''}'.trim(),
      group: '${json['group'] ?? 'JS 插件'}'.trim(),
      methods: Set<String>.unmodifiable(methods),
      categories: rawCategories is List
          ? List<JsCategory>.unmodifiable(
              rawCategories.map(JsCategory.fromJson),
            )
          : const <JsCategory>[],
    );
  }
}
