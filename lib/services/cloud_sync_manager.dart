import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_sync_coordinator.dart';
import 'cloud_sync_service.dart';
import 'custom_source_store.dart';
import 'library_store.dart';
import 'sync_payload.dart';

typedef CloudSyncServiceFactory = CloudSyncService Function(
  CloudSyncSettings settings,
);

/// 保存同步配置并管理当前 WebDAV 会话。
class CloudSyncManager extends ChangeNotifier {
  CloudSyncManager({
    required SharedPreferences preferences,
    required this.libraryStore,
    required this.customSourceStore,
    this.exportPlaybackSettings,
    this.applyPlaybackSettings,
    this.onCustomSourcesChanged,
    CloudSyncServiceFactory? serviceFactory,
  }) : _preferences = preferences,
       _serviceFactory = serviceFactory ?? _defaultServiceFactory,
       _settings = _loadSettings(preferences),
       _deviceId = _loadDeviceId(preferences) {
    _revision = preferences.getInt(revisionKey) ?? 0;
    if (_settings.enabled) _rebuildCoordinator();
  }

  static const String settingsKey = 'cloud_sync_settings_v1';
  static const String deviceIdKey = 'cloud_sync_device_id_v1';
  static const String revisionKey = 'cloud_sync_revision_v1';

  final SharedPreferences _preferences;
  final LibraryStore libraryStore;
  final CustomSourceStore customSourceStore;
  final PlaybackSettingsExporter? exportPlaybackSettings;
  final PlaybackSettingsApplier? applyPlaybackSettings;
  final VoidCallback? onCustomSourcesChanged;
  final CloudSyncServiceFactory _serviceFactory;

  CloudSyncSettings _settings;
  final String _deviceId;
  CloudSyncService? _service;
  AppSyncCoordinator? _coordinator;
  int _revision = 0;
  bool _closed = false;

  static CloudSyncService _defaultServiceFactory(CloudSyncSettings settings) =>
      CloudSyncService(settings);

  CloudSyncSettings get settings => _settings;
  bool get isSyncing => _coordinator?.isSyncing ?? false;
  DateTime? get lastSyncedAt => _coordinator?.lastSyncedAt;
  int get revision => _revision;

  static CloudSyncSettings _loadSettings(SharedPreferences preferences) {
    final String raw = preferences.getString(settingsKey) ?? '';
    if (raw.isEmpty) return const CloudSyncSettings();
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return CloudSyncSettings.fromJson(decoded);
      }
    } catch (_) {
      // 配置损坏时回退到关闭状态，不阻碍应用启动。
    }
    return const CloudSyncSettings();
  }

  static String _loadDeviceId(SharedPreferences preferences) {
    final String? stored = preferences.getString(deviceIdKey);
    if (stored != null && stored.isNotEmpty) return stored;
    final String id = List<int>.generate(
      16,
      (_) => Random.secure().nextInt(256),
    ).map((int value) => value.toRadixString(16).padLeft(2, '0')).join();
    unawaited(preferences.setString(deviceIdKey, id));
    return id;
  }

  Future<void> configure(CloudSyncSettings value) async {
    _ensureOpen();
    _settings = CloudSyncSettings(
      webdavUrl: value.webdavUrl.trim(),
      username: value.username.trim(),
      password: value.password,
      enabled: value.enabled,
      syncPlugins: value.syncPlugins,
      syncDeletions: value.syncDeletions,
    );
    await _preferences.setString(settingsKey, jsonEncode(_settings.toJson()));
    _disposeCoordinator();
    if (_settings.enabled) _rebuildCoordinator();
    notifyListeners();
  }

  Future<void> testConnection([CloudSyncSettings? candidate]) async {
    _ensureOpen();
    final CloudSyncService service = _serviceFactory(
      (candidate ?? _settings).copyWith(enabled: true),
    );
    try {
      await service.testConnection();
    } finally {
      service.close();
    }
  }

  Future<SyncPayload> sync() async {
    _ensureOpen();
    if (!_settings.enabled) {
      throw const CloudSyncException('请先启用并保存云同步配置');
    }
    final AppSyncCoordinator coordinator =
        _coordinator ?? _rebuildCoordinator();
    final SyncPayload result = await coordinator.sync();
    _revision = result.revision;
    if (_settings.syncPlugins) onCustomSourcesChanged?.call();
    notifyListeners();
    return result;
  }

  AppSyncCoordinator _rebuildCoordinator() {
    final CloudSyncService service = _serviceFactory(_settings);
    final AppSyncCoordinator coordinator = AppSyncCoordinator(
      libraryStore: libraryStore,
      customSourceStore: customSourceStore,
      cloudSyncService: service,
      deviceId: _deviceId,
      loadRevision: () => _preferences.getInt(revisionKey) ?? _revision,
      saveRevision: (int value) => _preferences.setInt(revisionKey, value),
      exportPlaybackSettings: exportPlaybackSettings,
      applyPlaybackSettings: applyPlaybackSettings,
    )..addListener(_onCoordinatorChanged);
    _service = service;
    _coordinator = coordinator;
    return coordinator;
  }

  void _onCoordinatorChanged() {
    _revision = _coordinator?.revision ?? _revision;
    notifyListeners();
  }

  void _disposeCoordinator() {
    _coordinator?.removeListener(_onCoordinatorChanged);
    _coordinator = null;
    _service?.close();
    _service = null;
  }

  void _ensureOpen() {
    if (_closed) throw StateError('云同步管理器已关闭');
  }

  @override
  void dispose() {
    if (_closed) return;
    _closed = true;
    _disposeCoordinator();
    super.dispose();
  }
}
