import 'dart:convert';

/// 规则求值：URL 模板、JSON 路径、正则取值。
///
/// 支持的范围（够写常见 API / 网页书源）：
/// * 模板：`{keyword}`（已 URL 编码）、`{keywordRaw}`、`{id}`、`{category}`、
///   `{page}`、`{chapterUrl}`；
/// * JSON 路径：`$.data.list[*].title`、`$.data[0].name`；
/// * 正则：`regex:"audio":"([^"]+)"`（取第一个匹配，有分组取第 1 组）；
/// * 其他字符串按字面值处理，同样会做占位符替换。
class RuleEngine {
  const RuleEngine._();

  static String fill(String template, Map<String, String> vars) {
    return template.replaceAllMapped(RegExp(r'\{(\w+)\}'), (Match match) {
      final String key = match.group(1)!;
      if (key.endsWith('Raw')) {
        final String base = key.substring(0, key.length - 3);
        return vars['$base|raw'] ?? match.group(0)!;
      }
      return vars[key] ?? match.group(0)!;
    });
  }

  /// 解析 JSON 路径。带 `[*]` 时返回 List（可能为空），否则返回单值或 null。
  static dynamic path(dynamic root, String expression) {
    final String expr = expression.trim();
    if (!expr.startsWith(r'$')) return null;
    if (expr == r'$') return root;

    dynamic current = root;
    bool listMode = false;
    final List<dynamic> collected = <dynamic>[];

    final List<String> tokens = _tokenize(expr.substring(1));
    for (final String token in tokens) {
      if (token == '[*]') {
        if (current is! List) return listMode ? collected : null;
        if (listMode) {
          final List<dynamic> next = <dynamic>[];
          for (final dynamic item in current) {
            next.addAll(item is List ? item : <dynamic>[item]);
          }
          current = next;
        } else {
          listMode = true;
          collected
            ..clear()
            ..addAll(current);
          current = collected;
        }
        continue;
      }
      if (token.startsWith('[') && token.endsWith(']')) {
        final int index =
            int.tryParse(token.substring(1, token.length - 1)) ?? -1;
        if (index < 0) return null;
        if (current is List && index < current.length) {
          current = current[index];
        } else {
          return null;
        }
        continue;
      }
      final String key = token.startsWith('.') ? token.substring(1) : token;
      if (current is List) {
        final List<dynamic> next = <dynamic>[];
        for (final dynamic item in current) {
          final dynamic value = _read(item, key);
          if (value != null) next.add(value);
        }
        current = next;
      } else {
        current = _read(current, key);
        if (current == null) return null;
      }
    }
    return current;
  }

  static dynamic _read(dynamic node, String key) {
    if (node is Map) return node[key];
    return null;
  }

  static List<String> _tokenize(String body) {
    final List<String> tokens = <String>[];
    final RegExp pattern = RegExp(r'\.([A-Za-z0-9_\-]+)|\[(\d+|\*)\]');
    for (final RegExpMatch match in pattern.allMatches(body)) {
      if (match.group(1) != null) {
        tokens.add('.${match.group(1)}');
      } else {
        final String inner = match.group(2)!;
        tokens.add(inner == '*' ? '[*]' : '[$inner]');
      }
    }
    return tokens;
  }

  /// 把任意值转成字符串；Map/List 会转成 JSON，便于正则继续处理。
  static String stringify(dynamic value) {
    if (value == null) return '';
    if (value is String) return value;
    if (value is num || value is bool) return '$value';
    return jsonEncode(value);
  }

  /// 从一段文本里按正则取值。
  static String? regex(String text, String pattern) {
    final String source = pattern.startsWith('regex:')
        ? pattern.substring(6)
        : pattern;
    if (source.isEmpty) return null;
    try {
      final RegExpMatch? match = RegExp(source, dotAll: true).firstMatch(text);
      if (match == null) return null;
      if (match.groupCount >= 1) return match.group(1);
      return match.group(0);
    } on FormatException {
      return null;
    }
  }

  /// 对单个条目求值。
  static String? extract(
    dynamic block,
    String rule, {
    Map<String, String> vars = const <String, String>{},
  }) {
    final String expr = rule.trim();
    if (expr.isEmpty) return null;
    if (expr.startsWith(r'$')) {
      final dynamic value = path(block, expr);
      if (value == null) return null;
      return stringify(value);
    }
    if (expr.startsWith('regex:')) {
      return regex(stringify(block), expr);
    }
    final String filled = fill(expr, vars);
    return filled.isEmpty ? null : filled;
  }

  /// 把列表规则展开成条目列表：JSON 数组，或正则切出的片段。
  static List<dynamic> items(String text, String rule) {
    final String expr = rule.trim();
    if (expr.isEmpty) return const <dynamic>[];
    if (expr.startsWith('regex:')) {
      final String pattern = expr.substring(6);
      try {
        final RegExp regExp = RegExp(pattern, dotAll: true);
        final List<dynamic> result = <dynamic>[];
        for (final RegExpMatch match in regExp.allMatches(text)) {
          result.add(
            match.groupCount >= 1 ? (match.group(1) ?? '') : match.group(0)!,
          );
        }
        return result;
      } on FormatException {
        return const <dynamic>[];
      }
    }
    dynamic decoded;
    try {
      decoded = jsonDecode(text);
    } catch (_) {
      return const <dynamic>[];
    }
    final dynamic value = path(decoded, expr);
    if (value is List) return value;
    if (value == null) return const <dynamic>[];
    return <dynamic>[value];
  }

  /// 相对地址补成绝对地址。
  static String absolute(String home, String value) {
    final String url = value.trim();
    if (url.isEmpty) return '';
    if (url.startsWith('http')) return url;
    if (url.startsWith('//')) return 'https:$url';
    if (url.startsWith('/')) {
      final Uri? base = Uri.tryParse(home);
      if (base == null) return url;
      return '${base.scheme}://${base.authority}$url';
    }
    final Uri? base = Uri.tryParse(home);
    if (base == null) return url;
    return base.resolve(url).toString();
  }
}
