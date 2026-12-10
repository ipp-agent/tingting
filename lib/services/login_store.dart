import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';

/// 按数据源持久化登录态。
///
/// Cookie 与签名头都落在 SharedPreferences：应用重启后登录态还在，不需要
/// 每次打开 App 都重新扫码。模块可为空实现（无 prefs）便于单元测试。
class LoginStore extends ChangeNotifier {
  LoginStore([this._prefs]);

  final SharedPreferences? _prefs;

  static const String _prefix = 'source_login_v1_';

  String _key(String sourceId) => '$_prefix$sourceId';

  final Map<String, SourceLogin> _memory = <String, SourceLogin>{};

  SourceLogin loginFor(String sourceId) {
    final prefs = _prefs;
    if (prefs == null) return _memory[sourceId] ?? const SourceLogin();
    final String? raw = prefs.getString(_key(sourceId));
    if (raw == null || raw.isEmpty) return const SourceLogin();
    try {
      return SourceLogin.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const SourceLogin();
    }
  }

  bool isLoggedIn(String sourceId) => loginFor(sourceId).isLoggedIn;

  /// 当前所有登录态的快照，用于注入 SourceContext。
  Map<String, SourceLogin> snapshot() => <String, SourceLogin>{
    for (final MapEntry<String, dynamic> entry in _entries())
      entry.key: SourceLogin.fromJson(entry.value as Map<String, dynamic>),
  };

  Iterable<MapEntry<String, dynamic>> _entries() sync* {
    final prefs = _prefs;
    if (prefs != null) {
      for (final String key in prefs.getKeys()) {
        if (!key.startsWith(_prefix)) continue;
        final String value = prefs.getString(key) ?? '';
        if (value.isEmpty) continue;
        try {
          yield MapEntry<String, dynamic>(
            key.substring(_prefix.length),
            jsonDecode(value),
          );
        } catch (_) {
          // 损坏的条目直接跳过，不让一条坏数据拖垮整个 store。
        }
      }
      return;
    }
    for (final MapEntry<String, SourceLogin> entry in _memory.entries) {
      yield MapEntry<String, dynamic>(entry.key, entry.value.toJson());
    }
  }

  Future<void> save(
    String sourceId, {
    required String cookies,
    Map<String, String> headers = const <String, String>{},
  }) async {
    final SourceLogin login = SourceLogin(
      cookies: cookies.trim(),
      headers: headers,
    );
    final String encoded = jsonEncode(login.toJson());
    final prefs = _prefs;
    if (prefs == null) {
      _memory[sourceId] = login;
    } else {
      await prefs.setString(_key(sourceId), encoded);
    }
    notifyListeners();
  }

  Future<void> clear(String sourceId) async {
    final prefs = _prefs;
    if (prefs == null) {
      _memory.remove(sourceId);
    } else {
      await prefs.remove(_key(sourceId));
    }
    notifyListeners();
  }
}

/// 一次登录请求：由控制器发出，UI 层监听后打开登录页。
class LoginRequest {
  const LoginRequest({
    required this.sourceId,
    required this.sourceName,
    required this.url,
    required this.reason,
  });

  final String sourceId;
  final String sourceName;
  final String url;
  final String reason;
}
