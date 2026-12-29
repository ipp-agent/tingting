import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../sources/plugins/js_engine_adapter.dart';
import '../sources/plugins/js_plugin_host.dart';
import '../sources/plugins/plugin_package.dart';
import '../sources/plugins/shun_sources_v57_adapter.dart';

class PluginStoreException implements Exception {
  const PluginStoreException(this.message);

  final String message;

  @override
  String toString() => 'PluginStoreException: $message';
}

class PluginLogEntry {
  const PluginLogEntry({
    required this.sourceId,
    required this.level,
    required this.message,
    required this.createdAt,
  });

  final String sourceId;
  final String level;
  final String message;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'sourceId': sourceId,
    'level': level,
    'message': message,
    'createdAt': createdAt.millisecondsSinceEpoch,
  };

  factory PluginLogEntry.fromJson(Map<String, dynamic> json) => PluginLogEntry(
    sourceId: '${json['sourceId'] ?? ''}',
    level: '${json['level'] ?? 'info'}',
    message: '${json['message'] ?? ''}',
    createdAt: DateTime.fromMillisecondsSinceEpoch(
      json['createdAt'] as int? ?? 0,
    ),
  );
}

class PluginTestRecord {
  const PluginTestRecord({
    required this.success,
    required this.message,
    required this.sourceCount,
    required this.testedAt,
  });

  final bool success;
  final String message;
  final int sourceCount;
  final DateTime testedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'success': success,
    'message': message,
    'sourceCount': sourceCount,
    'testedAt': testedAt.millisecondsSinceEpoch,
  };

  factory PluginTestRecord.fromJson(Map<String, dynamic> json) =>
      PluginTestRecord(
        success: json['success'] == true,
        message: '${json['message'] ?? ''}',
        sourceCount: json['sourceCount'] as int? ?? 0,
        testedAt: DateTime.fromMillisecondsSinceEpoch(
          json['testedAt'] as int? ?? 0,
        ),
      );
}

class PluginInstallation {
  PluginInstallation({
    required this.package,
    required this.enabled,
    required this.installedAt,
    required this.updatedAt,
    required this.fileName,
    Map<String, Map<String, String>> preferences =
        const <String, Map<String, String>>{},
    List<PluginLogEntry> logs = const <PluginLogEntry>[],
    List<PluginTestRecord> tests = const <PluginTestRecord>[],
  }) : preferences = Map<String, Map<String, String>>.unmodifiable(
         preferences.map(
           (String sourceId, Map<String, String> values) =>
               MapEntry<String, Map<String, String>>(
                 sourceId,
                 Map<String, String>.unmodifiable(values),
               ),
         ),
       ),
       logs = List<PluginLogEntry>.unmodifiable(logs),
       tests = List<PluginTestRecord>.unmodifiable(tests);

  final PluginPackage package;
  final bool enabled;
  final DateTime installedAt;
  final DateTime updatedAt;
  final String fileName;

  /// sourceId -> key -> value；不同插件的同名源也彼此隔离。
  final Map<String, Map<String, String>> preferences;
  final List<PluginLogEntry> logs;
  final List<PluginTestRecord> tests;

  String get id => package.id;
  PluginManifest get manifest => package.manifest;

  PluginInstallation copyWith({
    PluginPackage? package,
    bool? enabled,
    DateTime? installedAt,
    DateTime? updatedAt,
    String? fileName,
    Map<String, Map<String, String>>? preferences,
    List<PluginLogEntry>? logs,
    List<PluginTestRecord>? tests,
  }) {
    return PluginInstallation(
      package: package ?? this.package,
      enabled: enabled ?? this.enabled,
      installedAt: installedAt ?? this.installedAt,
      updatedAt: updatedAt ?? this.updatedAt,
      fileName: fileName ?? this.fileName,
      preferences: preferences ?? this.preferences,
      logs: logs ?? this.logs,
      tests: tests ?? this.tests,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'enabled': enabled,
    'installedAt': installedAt.millisecondsSinceEpoch,
    'updatedAt': updatedAt.millisecondsSinceEpoch,
    'fileName': fileName,
    'preferences': preferences,
    'logs': logs.map((PluginLogEntry entry) => entry.toJson()).toList(),
    'tests': tests.map((PluginTestRecord entry) => entry.toJson()).toList(),
  };
}

class PluginStore extends ChangeNotifier {
  factory PluginStore({
    Directory? directory,
    http.Client? httpClient,
    PluginPackageLimits limits = const PluginPackageLimits(),
  }) => PluginStore._(directory, httpClient, limits);

  PluginStore._(this._directory, http.Client? httpClient, this._limits)
    : _http = httpClient ?? http.Client(),
      _ownsHttp = httpClient == null {
    _ready = _load();
  }

  factory PluginStore.inMemory({http.Client? httpClient}) =>
      PluginStore(httpClient: httpClient);

  static Future<PluginStore> open({
    http.Client? httpClient,
    PluginPackageLimits limits = const PluginPackageLimits(),
  }) async {
    final Directory support = await getApplicationSupportDirectory();
    return PluginStore(
      directory: Directory('${support.path}/js_plugins'),
      httpClient: httpClient,
      limits: limits,
    );
  }

  final Directory? _directory;
  final http.Client _http;
  final bool _ownsHttp;
  final PluginPackageLimits _limits;
  late final Future<void> _ready;
  List<PluginInstallation> _plugins = <PluginInstallation>[];

  static const int _maxLogs = 200;
  static const int _maxTests = 20;

  Future<void> get ready => _ready;
  bool get isPersistent => _directory != null;
  List<PluginInstallation> get plugins =>
      List<PluginInstallation>.unmodifiable(_plugins);

  PluginInstallation? get(String id) {
    for (final PluginInstallation installation in _plugins) {
      if (installation.id == id) return installation;
    }
    return null;
  }

  Future<PluginInstallation> importBytes(
    List<int> bytes, {
    String fileName = 'plugin.zip',
  }) async {
    await ready;
    final PluginPackage package = PluginPackage.fromZip(
      bytes,
      fileName: fileName,
      limits: _limits,
    );
    final PluginInstallation? previous = get(package.id);
    final DateTime now = DateTime.now();
    final PluginInstallation installation = PluginInstallation(
      package: package,
      enabled: previous?.enabled ?? true,
      installedAt: previous?.installedAt ?? now,
      updatedAt: now,
      fileName: fileName,
      preferences: previous?.preferences ?? const {},
      logs: previous?.logs ?? const [],
      tests: previous?.tests ?? const [],
    );

    if (_directory != null) await _writePackage(installation);
    final List<PluginInstallation> next = List<PluginInstallation>.from(
      _plugins,
    );
    if (previous == null) {
      next.add(installation);
    } else {
      next[_plugins.indexOf(previous)] = installation;
    }
    _plugins = next;
    await _saveState();
    notifyListeners();
    return installation;
  }

  Future<PluginInstallation> importUrl(String value) async {
    final Uri? uri = Uri.tryParse(value.trim());
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      throw const PluginStoreException('请输入有效的 http(s) ZIP 地址');
    }
    final http.Response response = await _http
        .get(uri)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw PluginStoreException('下载失败：HTTP ${response.statusCode}');
    }
    final String fileName = uri.pathSegments.isEmpty
        ? 'plugin.zip'
        : Uri.decodeComponent(uri.pathSegments.last);
    return importBytes(
      response.bodyBytes,
      fileName: fileName.isEmpty ? 'plugin.zip' : fileName,
    );
  }

  Future<void> setEnabled(String id, bool enabled) async {
    await ready;
    final PluginInstallation? installation = get(id);
    if (installation == null || installation.enabled == enabled) return;
    _replace(installation, installation.copyWith(enabled: enabled));
    await _saveState();
    notifyListeners();
  }

  /// newIndex 已按移除旧项调整，与 Flutter 的 onReorderItem 一致。
  Future<void> reorder(int oldIndex, int newIndex) async {
    await ready;
    if (oldIndex < 0 || oldIndex >= _plugins.length) return;
    if (newIndex < 0 || newIndex >= _plugins.length || newIndex == oldIndex) {
      return;
    }
    final List<PluginInstallation> next = List<PluginInstallation>.from(
      _plugins,
    );
    final PluginInstallation item = next.removeAt(oldIndex);
    next.insert(newIndex, item);
    _plugins = next;
    await _saveState();
    notifyListeners();
  }

  Future<void> delete(String id) async {
    await ready;
    final PluginInstallation? installation = get(id);
    if (installation == null) return;
    _plugins = _plugins
        .where((PluginInstallation item) => item.id != id)
        .toList();
    await _saveState();
    if (_directory != null) {
      final Directory directory = _pluginDirectory(id);
      if (await directory.exists()) await directory.delete(recursive: true);
    }
    notifyListeners();
  }

  Map<String, String> prefsFor(String id, String sourceId) =>
      get(id)?.preferences[sourceId] ?? const <String, String>{};

  Future<String?> getPref(String id, String sourceId, String key) async {
    await ready;
    return get(id)?.preferences[sourceId]?[key];
  }

  Future<void> setPref(
    String id,
    String sourceId,
    String key,
    String? value,
  ) async {
    await ready;
    final PluginInstallation? installation = get(id);
    if (installation == null || key.isEmpty) return;
    final Map<String, Map<String, String>> preferences =
        <String, Map<String, String>>{
          for (final MapEntry<String, Map<String, String>> entry
              in installation.preferences.entries)
            entry.key: Map<String, String>.from(entry.value),
        };
    final Map<String, String> source = preferences.putIfAbsent(
      sourceId,
      () => <String, String>{},
    );
    if (value == null) {
      source.remove(key);
    } else {
      source[key] = value;
    }
    if (source.isEmpty) preferences.remove(sourceId);
    _replace(installation, installation.copyWith(preferences: preferences));
    await _saveState();
    notifyListeners();
  }

  JsPluginHost hostFor(String id) => JsPluginHost(
    readPref: (String sourceId, String key) => getPref(id, sourceId, key),
    writePref: (String sourceId, String key, String? value) =>
        setPref(id, sourceId, key, value),
    writeLog: (String sourceId, String level, String message) =>
        addLog(id, sourceId: sourceId, level: level, message: message),
  );

  List<PluginLogEntry> logsFor(String id, {String? sourceId}) {
    final List<PluginLogEntry> logs = get(id)?.logs ?? const [];
    return List<PluginLogEntry>.unmodifiable(
      logs.where(
        (PluginLogEntry entry) =>
            sourceId == null || entry.sourceId == sourceId,
      ),
    );
  }

  Future<void> addLog(
    String id, {
    required String sourceId,
    String level = 'info',
    required String message,
  }) async {
    await ready;
    final PluginInstallation? installation = get(id);
    if (installation == null) return;
    final List<PluginLogEntry> logs = <PluginLogEntry>[
      ...installation.logs,
      PluginLogEntry(
        sourceId: sourceId,
        level: level,
        message: message,
        createdAt: DateTime.now(),
      ),
    ];
    final List<PluginLogEntry> bounded = logs.length > _maxLogs
        ? logs.sublist(logs.length - _maxLogs)
        : logs;
    _replace(installation, installation.copyWith(logs: bounded));
    await _saveState();
    notifyListeners();
  }

  Future<void> clearLogs(String id, {String? sourceId}) async {
    await ready;
    final PluginInstallation? installation = get(id);
    if (installation == null) return;
    final List<PluginLogEntry> logs = installation.logs
        .where(
          (PluginLogEntry entry) =>
              sourceId != null && entry.sourceId != sourceId,
        )
        .toList();
    _replace(installation, installation.copyWith(logs: logs));
    await _saveState();
    notifyListeners();
  }

  List<PluginTestRecord> testRecordsFor(String id) =>
      List<PluginTestRecord>.unmodifiable(get(id)?.tests ?? const []);

  /// 测试只执行用户明确点击的包：适配已知格式，其他插件只加载
  /// 元数据，不自动搜索或播放。
  Future<PluginTestRecord> testPlugin(
    String id,
    JsEngineFactory engineFactory,
  ) async {
    await ready;
    final PluginInstallation? installation = get(id);
    if (installation == null) {
      throw const PluginStoreException('插件不存在或已删除');
    }
    final adaptedSources = ShunSourcesV57Adapter.adapt(installation.package);
    JsEngineAdapter? engine;
    bool success = false;
    int sourceCount = 0;
    String message;
    try {
      if (adaptedSources != null) {
        sourceCount = adaptedSources.length;
        success = true;
        message = ShunSourcesV57Adapter.testMessage;
      } else {
        final JsEngineAdapter activeEngine = engineFactory();
        engine = activeEngine;
        await activeEngine.initialize(
          installation.package.scripts,
          host: hostFor(id),
        );
        final List<JsSourceMetadata> sources = await activeEngine.listSources();
        sourceCount = sources.length;
        success = true;
        message = sources.isEmpty
            ? '脚本加载成功，但没有调用 registerSource 注册数据源'
            : '加载成功，发现 ${sources.length} 个数据源：${sources.map((JsSourceMetadata item) => item.name).join('、')}';
      }
    } catch (error) {
      message = '加载失败：$error';
    }
    final JsEngineAdapter? activeEngine = engine;
    if (activeEngine != null) {
      try {
        await activeEngine.dispose();
      } catch (error) {
        success = false;
        message = '$message；释放引擎失败：$error';
      }
    }
    final PluginTestRecord record = PluginTestRecord(
      success: success,
      message: message,
      sourceCount: sourceCount,
      testedAt: DateTime.now(),
    );
    final PluginInstallation? current = get(id);
    if (current != null) {
      final List<PluginTestRecord> tests = <PluginTestRecord>[
        record,
        ...current.tests,
      ];
      _replace(
        current,
        current.copyWith(
          tests: tests.length > _maxTests ? tests.sublist(0, _maxTests) : tests,
        ),
      );
      await _saveState();
      notifyListeners();
    }
    return record;
  }

  void _replace(PluginInstallation old, PluginInstallation replacement) {
    final int index = _plugins.indexOf(old);
    if (index < 0) return;
    final List<PluginInstallation> next = List<PluginInstallation>.from(
      _plugins,
    );
    next[index] = replacement;
    _plugins = next;
  }

  Future<void> _load() async {
    final Directory? root = _directory;
    if (root == null) return;
    final File stateFile = File('${root.path}/state.json');
    if (!await stateFile.exists()) return;
    try {
      final dynamic decoded = jsonDecode(await stateFile.readAsString());
      if (decoded is! Map<String, dynamic> || decoded['plugins'] is! List) {
        return;
      }
      final List<PluginInstallation> loaded = <PluginInstallation>[];
      for (final dynamic raw in decoded['plugins'] as List) {
        if (raw is! Map<String, dynamic>) continue;
        try {
          final String id = '${raw['id'] ?? ''}';
          final String fileName = '${raw['fileName'] ?? 'plugin.zip'}';
          final File packageFile = File(
            '${_pluginDirectory(id).path}/package.zip',
          );
          if (!await packageFile.exists()) continue;
          PluginPackage package = PluginPackage.fromZip(
            await packageFile.readAsBytes(),
            fileName: fileName,
            limits: _limits,
          );
          final File manifestFile = File(
            '${_pluginDirectory(id).path}/manifest.json',
          );
          if (!package.hasManifest && await manifestFile.exists()) {
            final dynamic manifestJson = jsonDecode(
              await manifestFile.readAsString(),
            );
            if (manifestJson is Map<String, dynamic>) {
              package = PluginPackage(
                manifest: PluginManifest.fromJson(manifestJson),
                scripts: package.scripts,
                archiveBytes: package.archiveBytes,
                hasManifest: false,
                warning: package.warning,
              );
            }
          }
          loaded.add(
            PluginInstallation(
              package: package,
              enabled: raw['enabled'] == true,
              installedAt: DateTime.fromMillisecondsSinceEpoch(
                raw['installedAt'] as int? ?? 0,
              ),
              updatedAt: DateTime.fromMillisecondsSinceEpoch(
                raw['updatedAt'] as int? ?? 0,
              ),
              fileName: fileName,
              preferences: _decodePreferences(raw['preferences']),
              logs: _decodeList(raw['logs'], PluginLogEntry.fromJson),
              tests: _decodeList(raw['tests'], PluginTestRecord.fromJson),
            ),
          );
        } catch (error) {
          debugPrint('跳过损坏的 JS 插件：$error');
        }
      }
      _plugins = loaded;
    } catch (error) {
      debugPrint('读取 JS 插件仓库失败：$error');
      _plugins = <PluginInstallation>[];
    }
  }

  Future<void> _writePackage(PluginInstallation installation) async {
    final Directory directory = _pluginDirectory(installation.id);
    await directory.create(recursive: true);
    await File(
      '${directory.path}/package.zip',
    ).writeAsBytes(installation.package.archiveBytes, flush: true);
    await File('${directory.path}/manifest.json').writeAsString(
      const JsonEncoder.withIndent(
        '  ',
      ).convert(installation.manifest.toJson()),
      flush: true,
    );
  }

  Future<void> _saveState() async {
    final Directory? root = _directory;
    if (root == null) return;
    await root.create(recursive: true);
    final String encoded = const JsonEncoder.withIndent('  ')
        .convert(<String, dynamic>{
          'version': 1,
          'plugins': _plugins
              .map((PluginInstallation installation) => installation.toJson())
              .toList(),
        });
    await File('${root.path}/state.json').writeAsString(encoded, flush: true);
  }

  Directory _pluginDirectory(String id) =>
      Directory('${_directory!.path}/packages/$id');

  static Map<String, Map<String, String>> _decodePreferences(dynamic raw) {
    if (raw is! Map) return <String, Map<String, String>>{};
    final Map<String, Map<String, String>> result =
        <String, Map<String, String>>{};
    for (final MapEntry<dynamic, dynamic> source in raw.entries) {
      if (source.value is! Map) continue;
      result['${source.key}'] = <String, String>{
        for (final MapEntry<dynamic, dynamic> pref
            in (source.value as Map).entries)
          '${pref.key}': '${pref.value}',
      };
    }
    return result;
  }

  static List<T> _decodeList<T>(
    dynamic raw,
    T Function(Map<String, dynamic>) decode,
  ) {
    if (raw is! List) return <T>[];
    final List<T> result = <T>[];
    for (final dynamic item in raw) {
      if (item is! Map<String, dynamic>) continue;
      try {
        result.add(decode(item));
      } catch (_) {
        // 单条日志或测试记录损坏不影响其他记录。
      }
    }
    return result;
  }

  @override
  void dispose() {
    if (_ownsHttp) _http.close();
    super.dispose();
  }
}
