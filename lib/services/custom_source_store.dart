import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../sources/dynamic/source_rule.dart';

/// 自定义书源的持久化（整份 JSON 存在 SharedPreferences 里）。
class CustomSourceStore extends ChangeNotifier {
  /// 传入 prefs 时读写本地；不传则只在内存里（测试 / 预览用）。
  CustomSourceStore([this._prefs]) {
    _load();
  }

  static const String _key = 'custom_sources_v1';

  final SharedPreferences? _prefs;
  List<SourceRule> _rules = <SourceRule>[];

  List<SourceRule> get rules => List<SourceRule>.unmodifiable(_rules);

  bool get isEmpty => _rules.isEmpty;

  void _load() {
    final String raw = _prefs?.getString(_key) ?? '';
    if (raw.isEmpty) return;
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! List) return;
      _rules = <SourceRule>[
        for (final dynamic item in decoded)
          if (item is Map<String, dynamic>) SourceRule.fromJson(item),
      ];
    } catch (error) {
      debugPrint('读取自定义书源失败：$error');
      _rules = <SourceRule>[];
    }
  }

  /// 新增或按 id 覆盖。返回校验错误，null 表示成功。
  Future<String?> save(SourceRule rule) async {
    final String? error = rule.validate();
    if (error != null) return error;
    final int index = _rules.indexWhere(
      (SourceRule item) => item.id == rule.id,
    );
    if (index >= 0) {
      _rules[index] = rule;
    } else {
      _rules = <SourceRule>[..._rules, rule];
    }
    await _persist();
    notifyListeners();
    return null;
  }

  Future<void> delete(String id) async {
    _rules = _rules.where((SourceRule item) => item.id != id).toList();
    await _persist();
    notifyListeners();
  }

  Future<void> _persist() async {
    await _prefs?.setString(
      _key,
      jsonEncode(_rules.map((SourceRule item) => item.toJson()).toList()),
    );
  }
}
