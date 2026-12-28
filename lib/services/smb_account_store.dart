import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 一个互相隔离的 SMB 账号。密码仅用于认证和本地持久化，不进入日志文本。
class SmbAccount {
  const SmbAccount({
    required this.id,
    required this.name,
    required this.host,
    this.domain = '',
    this.username = '',
    this.password = '',
    this.share = '',
    this.rootPath = '',
    this.enabled = true,
  });

  final String id;
  final String name;
  final String host;
  final String domain;
  final String username;
  final String password;
  final String share;
  final String rootPath;
  final bool enabled;

  SmbAccount copyWith({
    String? id,
    String? name,
    String? host,
    String? domain,
    String? username,
    String? password,
    String? share,
    String? rootPath,
    bool? enabled,
  }) {
    return SmbAccount(
      id: id ?? this.id,
      name: name ?? this.name,
      host: host ?? this.host,
      domain: domain ?? this.domain,
      username: username ?? this.username,
      password: password ?? this.password,
      share: share ?? this.share,
      rootPath: rootPath ?? this.rootPath,
      enabled: enabled ?? this.enabled,
    );
  }

  /// 返回面向用户的校验错误；null 表示配置有效。
  /// 枚举共享时允许 [share] 暂时为空，保存账号时则必须选择共享。
  String? validate({bool requireShare = true}) {
    if (id.trim().isEmpty) return '账号 ID 不能为空';
    if (name.trim().isEmpty) return '请输入账号名称';
    final String normalizedHost = host.trim();
    if (normalizedHost.isEmpty) return '请输入 SMB 主机名或 IP 地址';
    if (normalizedHost.contains('://') ||
        normalizedHost.contains('/') ||
        normalizedHost.contains('\\') ||
        RegExp(r'^[^:]+:[0-9]+$').hasMatch(normalizedHost) ||
        normalizedHost.contains(RegExp(r'\s'))) {
      return '主机只填写主机名或 IP，不要包含协议、端口或路径';
    }
    if (share.contains(RegExp(r'[/\\]')) || share.contains('\u0000')) {
      return '共享名不能包含路径分隔符';
    }
    if (requireShare && share.trim().isEmpty) return '请选择 SMB 共享';
    final String normalizedRoot = rootPath.replaceAll('\\', '/');
    if (rootPath.contains('\u0000') ||
        normalizedRoot
            .split('/')
            .any((String segment) => segment == '.' || segment == '..')) {
      return '根目录不能包含 .、.. 或空字符';
    }
    return null;
  }

  /// 统一为共享下的相对路径，不保留开头或结尾的斜杠。
  String get normalizedRootPath => rootPath
      .trim()
      .replaceAll('\\', '/')
      .split('/')
      .where((String segment) => segment.isNotEmpty)
      .join('/');

  /// 对异常或日志正文中的密码及其 URL 编码形式做脱敏。
  String redact(String value) {
    if (password.isEmpty) return value;
    return value
        .replaceAll(password, '******')
        .replaceAll(Uri.encodeComponent(password), '******')
        .replaceAll(Uri.encodeQueryComponent(password), '******');
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'host': host,
    'domain': domain,
    'username': username,
    'password': password,
    'share': share,
    'rootPath': rootPath,
    'enabled': enabled,
  };

  Map<String, dynamic> toRedactedJson() => <String, dynamic>{
    ...toJson(),
    'password': password.isEmpty ? '' : '******',
  };

  factory SmbAccount.fromJson(Map<String, dynamic> json) => SmbAccount(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    host: json['host'] as String? ?? '',
    domain: json['domain'] as String? ?? '',
    username: json['username'] as String? ?? '',
    password: json['password'] as String? ?? '',
    share: json['share'] as String? ?? '',
    rootPath: json['rootPath'] as String? ?? '',
    enabled: json['enabled'] as bool? ?? true,
  );

  @override
  String toString() => 'SmbAccount(${jsonEncode(toRedactedJson())})';
}

/// 多账号配置的 JSON 持久化。未传 prefs 时仅在内存中保存，便于测试。
class SmbAccountStore extends ChangeNotifier {
  SmbAccountStore([this._prefs]) {
    _load();
  }

  static const String storageKey = 'smb_accounts_v1';

  final SharedPreferences? _prefs;
  List<SmbAccount> _accounts = <SmbAccount>[];

  List<SmbAccount> get accounts => List<SmbAccount>.unmodifiable(_accounts);

  SmbAccount? byId(String id) {
    for (final SmbAccount account in _accounts) {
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
      final List<SmbAccount> loaded = <SmbAccount>[];
      for (final Object? item in decoded) {
        if (item is! Map<String, dynamic>) continue;
        try {
          final SmbAccount account = SmbAccount.fromJson(item);
          if (account.validate() == null) loaded.add(account);
        } catch (_) {
          // 跳过损坏记录，不输出可能含凭据的原始 JSON。
        }
      }
      _accounts = loaded;
    } catch (_) {
      _accounts = <SmbAccount>[];
    }
  }

  /// 新增或按 id 更新账号。返回校验错误，null 表示成功。
  Future<String?> save(SmbAccount account) async {
    final String? error = account.validate();
    if (error != null) return error;
    final SmbAccount normalized = account.copyWith(
      id: account.id.trim(),
      name: account.name.trim(),
      host: account.host.trim(),
      domain: account.domain.trim(),
      username: account.username.trim(),
      share: account.share.trim(),
      rootPath: account.normalizedRootPath,
    );
    final int index = _accounts.indexWhere(
      (SmbAccount item) => item.id == normalized.id,
    );
    if (index >= 0) {
      _accounts[index] = normalized;
    } else {
      _accounts = <SmbAccount>[..._accounts, normalized];
    }
    await _persist();
    notifyListeners();
    return null;
  }

  Future<void> delete(String id) async {
    final List<SmbAccount> next = _accounts
        .where((SmbAccount account) => account.id != id)
        .toList();
    if (next.length == _accounts.length) return;
    _accounts = next;
    await _persist();
    notifyListeners();
  }

  Future<void> setEnabled(String id, bool enabled) async {
    final int index = _accounts.indexWhere(
      (SmbAccount account) => account.id == id,
    );
    if (index < 0 || _accounts[index].enabled == enabled) return;
    _accounts[index] = _accounts[index].copyWith(enabled: enabled);
    await _persist();
    notifyListeners();
  }

  Future<void> _persist() async {
    await _prefs?.setString(
      storageKey,
      jsonEncode(
        _accounts.map((SmbAccount account) => account.toJson()).toList(),
      ),
    );
  }
}
