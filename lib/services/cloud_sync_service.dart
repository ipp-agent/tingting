import 'dart:convert';

import 'package:http/http.dart' as http;

import 'http_client.dart';
import 'sync_payload.dart';

/// 用户提供的 WebDAV 同步配置；模块本身不保存或内置任何账号。
class CloudSyncSettings {
  const CloudSyncSettings({
    this.webdavUrl = '',
    this.username = '',
    this.password = '',
    this.enabled = false,
    this.syncPlugins = true,
    this.syncDeletions = true,
  });

  final String webdavUrl;
  final String username;
  final String password;
  final bool enabled;
  final bool syncPlugins;
  final bool syncDeletions;

  factory CloudSyncSettings.fromJson(Map<String, dynamic> json) =>
      CloudSyncSettings(
        webdavUrl: json['webdavUrl'] is String
            ? json['webdavUrl'] as String
            : '',
        username: json['username'] is String ? json['username'] as String : '',
        password: json['password'] is String ? json['password'] as String : '',
        enabled: json['enabled'] is bool ? json['enabled'] as bool : false,
        syncPlugins: json['syncPlugins'] is bool
            ? json['syncPlugins'] as bool
            : true,
        syncDeletions: json['syncDeletions'] is bool
            ? json['syncDeletions'] as bool
            : true,
      );

  /// 密码仍包含在持久化 JSON 中；需要脱敏的是日志，而不是存储格式。
  Map<String, dynamic> toJson() => <String, dynamic>{
    'webdavUrl': webdavUrl,
    'username': username,
    'password': password,
    'enabled': enabled,
    'syncPlugins': syncPlugins,
    'syncDeletions': syncDeletions,
  };

  CloudSyncSettings copyWith({
    String? webdavUrl,
    String? username,
    String? password,
    bool? enabled,
    bool? syncPlugins,
    bool? syncDeletions,
  }) => CloudSyncSettings(
    webdavUrl: webdavUrl ?? this.webdavUrl,
    username: username ?? this.username,
    password: password ?? this.password,
    enabled: enabled ?? this.enabled,
    syncPlugins: syncPlugins ?? this.syncPlugins,
    syncDeletions: syncDeletions ?? this.syncDeletions,
  );

  @override
  String toString() =>
      'CloudSyncSettings(enabled: $enabled, syncPlugins: $syncPlugins, '
      'syncDeletions: $syncDeletions, password: <redacted>)';
}

class CloudSyncException implements Exception {
  const CloudSyncException(this.message, [this.statusCode]);

  final String message;
  final int? statusCode;

  @override
  String toString() =>
      statusCode == null ? message : '$message（HTTP $statusCode）';
}

/// 独立的 WebDAV 云同步客户端。
///
/// 所有远端数据只写入用户 WebDAV 根地址下的 `Tingshu/` 集合，备份文件名固定为
/// `backup.json`。每个公开操作都有防重入保护；[sync] 将下载、合并和上传放在
/// 同一把锁内，避免两个同步流程交错。
class CloudSyncService {
  CloudSyncService(
    this.settings, {
    AppHttpClient? httpClient,
    http.Client? client,
  }) : assert(
         httpClient == null || client == null,
         'httpClient 和 client 只能注入一个',
       ),
       _http = httpClient ?? AppHttpClient(client: client);

  final CloudSyncSettings settings;
  final AppHttpClient _http;
  bool _busy = false;

  bool get isSyncing => _busy;

  Map<String, String> get _authHeaders {
    if (settings.username.isEmpty && settings.password.isEmpty) {
      return const <String, String>{};
    }
    final String token = base64Encode(
      utf8.encode('${settings.username}:${settings.password}'),
    );
    return <String, String>{'Authorization': 'Basic $token'};
  }

  Uri get _collectionUri {
    final String value = settings.webdavUrl.trim();
    final Uri? uri = Uri.tryParse(value);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      throw const CloudSyncException('WebDAV 地址无效，仅支持完整的 http/https 地址');
    }
    String path = uri.path;
    if (path.isEmpty) {
      path = '/';
    } else if (!path.endsWith('/')) {
      path = '$path/';
    }
    return uri.replace(path: path).resolve('Tingshu/');
  }

  Uri get _backupUri => _collectionUri.resolve('backup.json');

  Future<http.Response> _request(
    String operation,
    String method,
    Uri uri, {
    Map<String, String> headers = const <String, String>{},
    String? body,
  }) async {
    try {
      return await _http.request(
        method,
        uri,
        extraHeaders: <String, String>{..._authHeaders, ...headers},
        body: body,
      );
    } on CloudSyncException {
      rethrow;
    } on Exception {
      // 不把底层 URI、响应体或配置对象拼进错误，避免意外泄露凭据。
      throw CloudSyncException('$operation失败：无法连接 WebDAV 服务');
    }
  }

  static CloudSyncException _statusError(String operation, int statusCode) {
    if (statusCode == 401 || statusCode == 403) {
      return CloudSyncException('$operation失败：身份认证或目录权限不足', statusCode);
    }
    return CloudSyncException('$operation失败：WebDAV 服务返回异常', statusCode);
  }

  Future<void> _ensureCollection() async {
    final http.Response response = await _request(
      '创建同步目录',
      'MKCOL',
      _collectionUri,
    );
    final bool created =
        response.statusCode >= 200 && response.statusCode < 300;
    // 405 通常表示集合已经存在，是 WebDAV 服务允许的幂等结果。
    if (!created && response.statusCode != 405) {
      throw _statusError('创建同步目录', response.statusCode);
    }
  }

  Future<bool> testConnection() => _exclusive(() async {
    await _ensureCollection();
    final http.Response response = await _request(
      '测试连接',
      'PROPFIND',
      _collectionUri,
      headers: const <String, String>{
        'Depth': '0',
        'Content-Type': 'application/xml; charset=utf-8',
      },
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _statusError('测试连接', response.statusCode);
    }
    return true;
  });

  Future<void> upload(SyncPayload payload) => _exclusive(() async {
    await _ensureCollection();
    await _putBackup(payload);
  });

  Future<void> _putBackup(SyncPayload payload) async {
    final String body;
    try {
      body = jsonEncode(payload.toJson());
    } on JsonUnsupportedObjectError {
      throw const CloudSyncException('上传失败：同步数据包含无法序列化的内容');
    }
    final http.Response response = await _request(
      '上传备份',
      'PUT',
      _backupUri,
      headers: const <String, String>{
        'Content-Type': 'application/json; charset=utf-8',
      },
      body: body,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _statusError('上传备份', response.statusCode);
    }
  }

  Future<SyncPayload?> download() => _exclusive(() async {
    await _ensureCollection();
    return _downloadBackup();
  });

  Future<SyncPayload?> _downloadBackup() async {
    final http.Response response = await _request('下载备份', 'GET', _backupUri);
    if (response.statusCode == 404) return null;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _statusError('下载备份', response.statusCode);
    }
    try {
      final String body = utf8.decode(response.bodyBytes);
      final Object? decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const CloudSyncException('下载失败：云端备份必须是 JSON 对象');
      }
      return SyncPayload.fromJson(decoded);
    } on FormatException {
      throw const CloudSyncException('下载失败：云端备份不是有效的 UTF-8 JSON');
    }
  }

  /// 下载远端备份、与 [local] 按记录合并，再把结果上传。
  ///
  /// 禁用同步时直接返回本地数据且不发请求。记录级时间/revision 及新 revision
  /// 的生成由主集成方负责；本方法不会擅自改写设备业务数据。
  Future<SyncPayload> sync(SyncPayload local) => _exclusive(() async {
    if (!settings.enabled) return local;
    await _ensureCollection();
    final SyncPayload? remote = await _downloadBackup();
    final SyncPayload merged = SyncPayload.merge(
      local,
      remote,
      syncPlugins: settings.syncPlugins,
      syncDeletions: settings.syncDeletions,
    );
    await _putBackup(merged);
    return merged;
  });

  Future<T> _exclusive<T>(Future<T> Function() action) async {
    if (_busy) throw StateError('云同步操作正在进行，请勿重复发起');
    _busy = true;
    try {
      return await action();
    } finally {
      _busy = false;
    }
  }

  void close() => _http.close();
}
