import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LocalFolder {
  const LocalFolder({
    required this.id,
    required this.name,
    required this.path,
    this.enabled = true,
  });

  final String id;
  final String name;
  final String path;
  final bool enabled;

  LocalFolder copyWith({String? name, String? path, bool? enabled}) =>
      LocalFolder(
        id: id,
        name: name ?? this.name,
        path: path ?? this.path,
        enabled: enabled ?? this.enabled,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'path': path,
    'enabled': enabled,
  };

  factory LocalFolder.fromJson(Map<String, dynamic> json) => LocalFolder(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    path: json['path'] as String? ?? '',
    enabled: json['enabled'] as bool? ?? true,
  );
}

class LocalFolderStore extends ChangeNotifier {
  LocalFolderStore([this._prefs]) {
    _load();
  }

  static const String _key = 'local_folders_v1';
  final SharedPreferences? _prefs;
  List<LocalFolder> _folders = <LocalFolder>[];

  List<LocalFolder> get folders => List<LocalFolder>.unmodifiable(_folders);

  void _load() {
    final String raw = _prefs?.getString(_key) ?? '';
    if (raw.isEmpty) return;
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! List) return;
      _folders = <LocalFolder>[
        for (final dynamic item in decoded)
          if (item is Map)
            LocalFolder.fromJson(Map<String, dynamic>.from(item)),
      ].where((LocalFolder folder) => folder.path.isNotEmpty).toList();
    } catch (_) {
      _folders = <LocalFolder>[];
    }
  }

  Future<String?> save(LocalFolder folder) async {
    if (folder.path.trim().isEmpty) return '目录路径不能为空';
    if (!Directory(folder.path).existsSync()) return '目录不存在或当前不可读';
    final LocalFolder normalized = folder.copyWith(
      name: folder.name.trim().isEmpty
          ? Directory(folder.path).uri.pathSegments
                    .where((String part) => part.isNotEmpty)
                    .lastOrNull ??
                '本地音频'
          : folder.name.trim(),
      path: folder.path.trim(),
    );
    final int index = _folders.indexWhere(
      (LocalFolder item) => item.id == normalized.id,
    );
    if (index >= 0) {
      _folders[index] = normalized;
    } else {
      if (_folders.any((LocalFolder item) => item.path == normalized.path)) {
        return '这个目录已经添加过了';
      }
      _folders = <LocalFolder>[..._folders, normalized];
    }
    await _persist();
    notifyListeners();
    return null;
  }

  Future<void> setEnabled(String id, bool enabled) async {
    final int index = _folders.indexWhere((LocalFolder item) => item.id == id);
    if (index < 0) return;
    _folders[index] = _folders[index].copyWith(enabled: enabled);
    await _persist();
    notifyListeners();
  }

  Future<void> delete(String id) async {
    _folders = _folders.where((LocalFolder item) => item.id != id).toList();
    await _persist();
    notifyListeners();
  }

  Future<void> _persist() async {
    await _prefs?.setString(
      _key,
      jsonEncode(_folders.map((LocalFolder item) => item.toJson()).toList()),
    );
  }
}
