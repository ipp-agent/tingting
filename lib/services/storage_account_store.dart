import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 一个独立的 WebDAV 存储账号。
class StorageAccount {
  const StorageAccount({
    required this.id,
    required this.name,
    required this.url,
    required this.username,
    required this.password,
    this.rootPath = '',
    this.enabled = true,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String url;
  final String username;
  final String password;
  final String rootPath;
  final bool enabled;
  final DateTime updatedAt;

  StorageAccount copyWith({
    String? id,
    String? name,
    String? url,
    String? username,
    String? password,
    String? rootPath,
    bool? enabled,
    DateTime? updatedAt,
  }) {
    return StorageAccount(
      id: id ?? this.id,
      name: name ?? this.name,
      url: url ?? this.url,
      username: username ?? this.username,
      password: password ?? this.password,
      rootPath: rootPath ?? this.rootPath,
      enabled: enabled ?? this.enabled,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// 返回面向用户的校验错误；null 表示可以保存。
  String? validate() {
    if (id.trim().isEmpty) return '账号 ID 不能为空';
    if (name.trim().isEmpty) return '请输入账号名称';
    final Uri? uri = Uri.tryParse(url.trim());
    if (uri == null ||
        !uri.isAbsolute ||
        !uri.hasAuthority ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      return '请输入有效的 HTTP(S) WebDAV 地址';
    }
    return null;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'url': url,
    'username': username,
    'password': password,
    'rootPath': rootPath,
    'enabled': enabled,
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory StorageAccount.fromJson(Map<String, dynamic> json) {
    final Object? rawUpdatedAt = json['updatedAt'];
    DateTime updatedAt;
    if (rawUpdatedAt is int) {
      updatedAt = DateTime.fromMillisecondsSinceEpoch(rawUpdatedAt);
    } else {
      updatedAt =
          DateTime.tryParse(rawUpdatedAt as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0);
    }
    return StorageAccount(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      url: json['url'] as String? ?? '',
      username: json['username'] as String? ?? '',
      password: json['password'] as String? ?? '',
      rootPath: json['rootPath'] as String? ?? '',
      enabled: json['enabled'] as bool? ?? true,
      updatedAt: updatedAt,
    );
  }
}

/// 多账号配置的 JSON 持久化。未传 prefs 时仅在内存中保存，便于测试和预览。
class StorageAccountStore extends ChangeNotifier {
  StorageAccountStore([this._prefs]) {
    _load();
  }

  static const String storageKey = 'storage_accounts_v1';

  final SharedPreferences? _prefs;
  List<StorageAccount> _accounts = <StorageAccount>[];

  List<StorageAccount> get accounts =>
      List<StorageAccount>.unmodifiable(_accounts);

  StorageAccount? byId(String id) {
    for (final StorageAccount account in _accounts) {
      if (account.id == id) return account;
    }
    return null;
  }

  void _load() {
    final String raw = _prefs?.getString(storageKey) ?? '';
    if (raw.isEmpty) return;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final List<StorageAccount> loaded = <StorageAccount>[];
      for (final Object? item in decoded) {
        if (item is! Map<String, dynamic>) continue;
        try {
          final StorageAccount account = StorageAccount.fromJson(item);
          if (account.validate() == null) loaded.add(account);
        } catch (_) {
          // 跳过单条损坏记录，保留其他账号；不输出可能含敏感信息的内容。
        }
      }
      _accounts = loaded;
    } catch (_) {
      _accounts = <StorageAccount>[];
    }
  }

  /// 新增或按 id 更新账号。返回校验错误，null 表示成功。
  Future<String?> save(StorageAccount account) async {
    final String? error = account.validate();
    if (error != null) return error;
    final int index = _accounts.indexWhere(
      (StorageAccount item) => item.id == account.id,
    );
    if (index >= 0) {
      _accounts[index] = account;
    } else {
      _accounts = <StorageAccount>[..._accounts, account];
    }
    await _persist();
    notifyListeners();
    return null;
  }

  Future<void> delete(String id) async {
    final List<StorageAccount> next = _accounts
        .where((StorageAccount account) => account.id != id)
        .toList();
    if (next.length == _accounts.length) return;
    _accounts = next;
    await _persist();
    notifyListeners();
  }

  Future<void> setEnabled(String id, bool enabled) async {
    final int index = _accounts.indexWhere(
      (StorageAccount account) => account.id == id,
    );
    if (index < 0 || _accounts[index].enabled == enabled) return;
    _accounts[index] = _accounts[index].copyWith(
      enabled: enabled,
      updatedAt: DateTime.now(),
    );
    await _persist();
    notifyListeners();
  }

  Future<void> _persist() async {
    await _prefs?.setString(
      storageKey,
      jsonEncode(
        _accounts.map((StorageAccount account) => account.toJson()).toList(),
      ),
    );
  }
}
