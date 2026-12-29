import 'dart:async';

import 'package:flutter/foundation.dart';

import 'cloud_sync_service.dart';
import 'custom_source_store.dart';
import 'library_store.dart';
import 'sync_payload.dart';

typedef SyncRevisionLoader = FutureOr<int> Function();
typedef SyncRevisionSaver = FutureOr<void> Function(int revision);
typedef PlaybackSettingsExporter = FutureOr<Map<String, dynamic>?> Function();
typedef PlaybackSettingsApplier = FutureOr<void> Function(
  Map<String, dynamic> settings,
);

/// 把各本地 Store 的记录级快照接入 WebDAV 同步流程。
class AppSyncCoordinator extends ChangeNotifier {
  AppSyncCoordinator({
    required this.libraryStore,
    required this.customSourceStore,
    required this.cloudSyncService,
    required this.deviceId,
    required this.loadRevision,
    required this.saveRevision,
    this.exportPlaybackSettings,
    this.applyPlaybackSettings,
  });

  final LibraryStore libraryStore;
  final CustomSourceStore customSourceStore;
  final CloudSyncService cloudSyncService;
  final String deviceId;
  final SyncRevisionLoader loadRevision;
  final SyncRevisionSaver saveRevision;
  final PlaybackSettingsExporter? exportPlaybackSettings;
  final PlaybackSettingsApplier? applyPlaybackSettings;

  bool _isSyncing = false;
  DateTime? _lastSyncedAt;
  int _revision = 0;

  bool get isSyncing => _isSyncing;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  int get revision => _revision;

  /// 执行一次手动同步；成功返回带新 revision 和时间的结果。
  Future<SyncPayload> sync() async {
    if (_isSyncing) throw StateError('应用同步正在进行，请勿重复发起');
    _isSyncing = true;
    notifyListeners();
    try {
      final int loadedRevision = await loadRevision();
      final int baseRevision = loadedRevision < 0 ? 0 : loadedRevision;
      _revision = baseRevision;
      final Map<String, dynamic> library = libraryStore.exportSyncSnapshot();
      final Map<String, dynamic> sources = customSourceStore
          .exportSyncSnapshot();
      final Map<String, dynamic>? playbackSettings =
          await exportPlaybackSettings?.call();
      final SyncPayload local = SyncPayload(
        deviceId: deviceId,
        revision: baseRevision,
        updatedAt: DateTime.now().toUtc(),
        favorites: library['favorites'] as List<dynamic>,
        history: library['history'] as Map<String, dynamic>,
        chapterPositions: library['chapterPositions'] as Map<String, dynamic>,
        bookmarks: library['bookmarks'] as List<dynamic>,
        playbackSettings: playbackSettings,
        customSources: sources['customSources'] as List<dynamic>,
        deletions: <String, dynamic>{
          ...(library['deletions'] as Map<String, dynamic>),
          ...(sources['deletions'] as Map<String, dynamic>),
        },
      );

      final SyncPayload merged = await cloudSyncService.sync(local);
      libraryStore.applySyncSnapshot(
        favorites: merged.favorites,
        history: merged.history,
        chapterPositions: merged.chapterPositions,
        bookmarks: merged.bookmarks,
        deletions: merged.deletions,
      );
      if (cloudSyncService.settings.syncPlugins) {
        await customSourceStore.applySyncSnapshot(
          customSources: merged.customSources,
          deletions: merged.deletions,
        );
      }
      final Map<String, dynamic>? mergedPlayback = merged.playbackSettings;
      if (mergedPlayback != null) {
        await applyPlaybackSettings?.call(mergedPlayback);
      }

      final DateTime now = DateTime.now().toUtc();
      final DateTime syncedAt = now.isAfter(merged.updatedAt)
          ? now
          : merged.updatedAt.add(const Duration(milliseconds: 1));
      final int greatestRevision = merged.revision > baseRevision
          ? merged.revision
          : baseRevision;
      final SyncPayload result = SyncPayload(
        schemaVersion: merged.schemaVersion,
        deviceId: deviceId,
        revision: greatestRevision + 1,
        updatedAt: syncedAt,
        favorites: merged.favorites,
        history: merged.history,
        chapterPositions: merged.chapterPositions,
        bookmarks: merged.bookmarks,
        playbackSettings: merged.playbackSettings,
        customSources: merged.customSources,
        deletions: merged.deletions,
      );
      await saveRevision(result.revision);
      _revision = result.revision;
      _lastSyncedAt = syncedAt;
      return result;
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }
}
