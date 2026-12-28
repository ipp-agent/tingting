import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../sources/dynamic/source_rule.dart';

final DateTime _sourceEpoch = DateTime.fromMillisecondsSinceEpoch(
  0,
  isUtc: true,
);

DateTime? _sourceDateTime(Object? value) {
  if (value is DateTime) return value.toUtc();
  if (value is String) {
    final String text = value.trim();
    final num? numeric = num.tryParse(text);
    if (numeric == null) return DateTime.tryParse(text)?.toUtc();
    value = numeric;
  }
  if (value is! num || !value.isFinite) return null;
  return DateTime.fromMillisecondsSinceEpoch(value.toInt(), isUtc: true);
}

Map<String, dynamic>? _sourceObject(Object? value) {
  if (value is! Map) return null;
  final Map<String, dynamic> result = <String, dynamic>{};
  for (final MapEntry<dynamic, dynamic> entry in value.entries) {
    if (entry.key is! String) return null;
    result[entry.key as String] = entry.value;
  }
  return result;
}

class _SourceDeletion {
  const _SourceDeletion({
    required this.targetId,
    required this.deletedAt,
    this.customSourcesOnly = true,
  });

  final String targetId;
  final DateTime deletedAt;
  final bool customSourcesOnly;

  String get key => '${customSourcesOnly ? 'customSources' : '*'}:$targetId';
  String get exportKey =>
      customSourcesOnly ? 'customSources:$targetId' : targetId;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'targetId': targetId,
    'deletedAt': deletedAt.toUtc().toIso8601String(),
    if (customSourcesOnly) 'collection': 'customSources',
  };

  static _SourceDeletion? parse(String sourceKey, Object? rawValue) {
    final Map<String, dynamic>? value = _sourceObject(rawValue);
    final DateTime? deletedAt = _sourceDateTime(value?['deletedAt']);
    if (value == null || deletedAt == null) return null;
    final Object? rawCollection = value['collection'] ?? value['type'];
    if (rawCollection != null && rawCollection != 'customSources') return null;

    bool customOnly = rawCollection == 'customSources';
    String keyId = sourceKey;
    final int colon = sourceKey.indexOf(':');
    final int slash = sourceKey.indexOf('/');
    final int split = colon < 0
        ? slash
        : slash < 0
        ? colon
        : colon < slash
        ? colon
        : slash;
    if (split > 0) {
      final String prefix = sourceKey.substring(0, split);
      if (prefix == 'customSources') {
        customOnly = true;
        keyId = sourceKey.substring(split + 1);
      } else if (const <String>{
        'favorites',
        'history',
        'chapterPositions',
        'bookmarks',
        'playbackSettings',
      }.contains(prefix)) {
        return null;
      }
    }

    String? targetId;
    for (final String key in const <String>['targetId', 'recordId', 'id']) {
      if (value[key] is String && (value[key] as String).isNotEmpty) {
        targetId = value[key] as String;
        break;
      }
    }
    targetId ??= keyId;
    if (targetId.isEmpty) return null;
    return _SourceDeletion(
      targetId: targetId,
      deletedAt: deletedAt,
      customSourcesOnly: customOnly,
    );
  }
}

/// 自定义书源的持久化（整份 JSON 存在 SharedPreferences 里）。
class CustomSourceStore extends ChangeNotifier {
  /// 传入 prefs 时读写本地；不传则只在内存里（测试 / 预览用）。
  CustomSourceStore([this._prefs]) {
    _load();
  }

  static const String _key = 'custom_sources_v1';
  static const String _updatedAtKey = 'custom_source_updated_at_v1';
  static const String _deletionsKey = 'custom_source_sync_deletions_v1';

  final SharedPreferences? _prefs;
  List<SourceRule> _rules = <SourceRule>[];
  Map<String, DateTime> _updatedAt = <String, DateTime>{};
  Map<String, _SourceDeletion> _deletions = <String, _SourceDeletion>{};

  List<SourceRule> get rules => List<SourceRule>.unmodifiable(_rules);

  bool get isEmpty => _rules.isEmpty;

  void _load() {
    _loadUpdatedAt();
    _loadDeletions();
    final String raw = _prefs?.getString(_key) ?? '';
    if (raw.isEmpty) return;
    var migrated = false;
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! List) return;
      for (final dynamic item in decoded) {
        final Map<String, dynamic>? json = _sourceObject(item);
        if (json == null) continue;
        final SourceRule rule = SourceRule.fromJson(
          _sourceObject(json['rule']) ?? json,
        );
        if (rule.id.isEmpty ||
            _rules.any((SourceRule current) => current.id == rule.id)) {
          continue;
        }
        final DateTime? savedTime = _updatedAt[rule.id];
        final DateTime? recordTime = _sourceDateTime(json['updatedAt']);
        final DateTime updatedAt = savedTime ?? recordTime ?? _sourceEpoch;
        if (savedTime == null && recordTime == null) migrated = true;
        if (!_isDeleted(rule.id, updatedAt)) {
          _rules.add(rule);
          _updatedAt[rule.id] = updatedAt;
        }
      }
      if (migrated) _persistUpdatedAt();
    } catch (error) {
      debugPrint('读取自定义书源失败：$error');
      _rules = <SourceRule>[];
      _updatedAt = <String, DateTime>{};
    }
  }

  void _loadUpdatedAt() {
    _updatedAt = <String, DateTime>{};
    final String raw = _prefs?.getString(_updatedAtKey) ?? '';
    if (raw.isEmpty) return;
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      decoded.forEach((dynamic key, dynamic value) {
        if (key is! String) return;
        final DateTime? updatedAt = _sourceDateTime(value);
        if (updatedAt != null) _updatedAt[key] = updatedAt;
      });
    } catch (error) {
      debugPrint('读取自定义书源时间失败：$error');
      _updatedAt = <String, DateTime>{};
    }
  }

  void _loadDeletions() {
    _deletions = <String, _SourceDeletion>{};
    final String raw = _prefs?.getString(_deletionsKey) ?? '';
    if (raw.isEmpty) return;
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      decoded.forEach((dynamic key, dynamic value) {
        if (key is! String) return;
        final _SourceDeletion? deletion = _SourceDeletion.parse(key, value);
        if (deletion != null) _mergeDeletion(deletion);
      });
    } catch (error) {
      debugPrint('读取自定义书源墓碑失败：$error');
      _deletions = <String, _SourceDeletion>{};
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
    _updatedAt[rule.id] = _newRecordTime(rule.id);
    await _persist();
    notifyListeners();
    return null;
  }

  Future<void> delete(String id) async {
    if (id.isEmpty) return;
    _rules = _rules.where((SourceRule item) => item.id != id).toList();
    _updatedAt.remove(id);
    _mergeDeletion(
      _SourceDeletion(targetId: id, deletedAt: DateTime.now().toUtc()),
    );
    await _persist();
    notifyListeners();
  }

  DateTime? updatedAtFor(String id) => _updatedAt[id];

  Map<String, dynamic> exportSyncSnapshot() => <String, dynamic>{
    'customSources': <dynamic>[
      for (final SourceRule rule in _rules)
        <String, dynamic>{
          ...rule.toJson(),
          'updatedAt':
              (_updatedAt[rule.id] ?? _sourceEpoch).millisecondsSinceEpoch,
        },
    ],
    'deletions': _deletionsToJson(),
  };

  /// 应用云端合并结果，同时保留结果未涉及的本地规则和较新的墓碑。
  Future<void> applySyncSnapshot({
    List<dynamic>? customSources,
    Map<String, dynamic>? deletions,
  }) async {
    for (final MapEntry<String, dynamic> entry
        in deletions?.entries ?? const <MapEntry<String, dynamic>>[]) {
      final _SourceDeletion? deletion = _SourceDeletion.parse(
        entry.key,
        entry.value,
      );
      if (deletion != null) _mergeDeletion(deletion);
    }

    final Map<String, SourceRule> merged = <String, SourceRule>{
      for (final SourceRule rule in _rules) rule.id: rule,
    };
    final Map<String, DateTime> times = Map<String, DateTime>.of(_updatedAt);
    for (final dynamic value in customSources ?? const <dynamic>[]) {
      try {
        final Map<String, dynamic>? json = _sourceObject(value);
        if (json == null) continue;
        final SourceRule rule = SourceRule.fromJson(
          _sourceObject(json['rule']) ?? json,
        );
        if (rule.id.isEmpty) continue;
        final DateTime updatedAt =
            _sourceDateTime(json['updatedAt']) ??
            _sourceDateTime(json['createdAt']) ??
            _sourceEpoch;
        final DateTime? current = times[rule.id];
        if (!merged.containsKey(rule.id) ||
            current == null ||
            !updatedAt.isBefore(current)) {
          merged[rule.id] = rule;
          times[rule.id] = updatedAt;
        }
      } catch (error) {
        debugPrint('跳过损坏的同步自定义书源：$error');
      }
    }
    _rules = <SourceRule>[];
    _updatedAt = <String, DateTime>{};
    for (final MapEntry<String, SourceRule> entry in merged.entries) {
      final DateTime updatedAt = times[entry.key] ?? _sourceEpoch;
      if (_isDeleted(entry.key, updatedAt)) continue;
      _rules.add(entry.value);
      _updatedAt[entry.key] = updatedAt;
    }
    await _persist();
    notifyListeners();
  }

  DateTime _newRecordTime(String id) {
    DateTime now = DateTime.now().toUtc();
    for (final String key in <String>['customSources:$id', '*:$id']) {
      final _SourceDeletion? deletion = _deletions[key];
      if (deletion != null && !now.isAfter(deletion.deletedAt)) {
        now = deletion.deletedAt.add(const Duration(milliseconds: 1));
      }
    }
    return now;
  }

  bool _isDeleted(String id, DateTime updatedAt) {
    for (final String key in <String>['customSources:$id', '*:$id']) {
      final _SourceDeletion? deletion = _deletions[key];
      if (deletion != null && !updatedAt.isAfter(deletion.deletedAt)) {
        return true;
      }
    }
    return false;
  }

  void _mergeDeletion(_SourceDeletion deletion) {
    final _SourceDeletion? current = _deletions[deletion.key];
    if (current == null || deletion.deletedAt.isAfter(current.deletedAt)) {
      _deletions[deletion.key] = deletion;
    }
  }

  Map<String, dynamic> _deletionsToJson() => <String, dynamic>{
    for (final _SourceDeletion deletion in _deletions.values)
      deletion.exportKey: deletion.toJson(),
  };

  Future<void> _persist() async {
    await _prefs?.setString(
      _key,
      jsonEncode(_rules.map((SourceRule item) => item.toJson()).toList()),
    );
    await _persistUpdatedAt();
    await _prefs?.setString(_deletionsKey, jsonEncode(_deletionsToJson()));
  }

  Future<void> _persistUpdatedAt() async {
    await _prefs?.setString(
      _updatedAtKey,
      jsonEncode(<String, dynamic>{
        for (final MapEntry<String, DateTime> entry in _updatedAt.entries)
          entry.key: entry.value.millisecondsSinceEpoch,
      }),
    );
  }
}
