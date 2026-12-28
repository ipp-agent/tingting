/// 云同步使用的通用数据容器。
///
/// 各集合只保存可 JSON 序列化的数据，避免这个基础模块依赖具体 Store。
class SyncPayload {
  const SyncPayload({
    this.schemaVersion = currentSchemaVersion,
    required this.deviceId,
    this.revision = 0,
    required this.updatedAt,
    this.favorites,
    this.history,
    this.chapterPositions,
    this.bookmarks,
    this.playbackSettings,
    this.customSources,
    this.deletions,
  });

  static const int currentSchemaVersion = 1;

  final int schemaVersion;
  final String deviceId;
  final int revision;
  final DateTime updatedAt;

  final List<dynamic>? favorites;
  final Map<String, dynamic>? history;
  final Map<String, dynamic>? chapterPositions;
  final List<dynamic>? bookmarks;
  final Map<String, dynamic>? playbackSettings;
  final List<dynamic>? customSources;

  /// 墓碑以目标 id 为键，值至少包含 `deletedAt`。
  ///
  /// 键可写成 `favorites:book-id` 或 `history/book-id` 来限定集合；
  /// 也可以在值中提供 `collection` 与 `targetId`。未限定集合的墓碑会应用到
  /// 所有集合中具有相同 id 的记录。
  final Map<String, dynamic>? deletions;

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(
    0,
    isUtc: true,
  );

  factory SyncPayload.fromJson(Map<String, dynamic> json) {
    final int schemaVersion = _asInt(json['schemaVersion']) ?? 1;
    final int revision = _asInt(json['revision']) ?? 0;
    return SyncPayload(
      schemaVersion: schemaVersion > 0 ? schemaVersion : currentSchemaVersion,
      deviceId: json['deviceId'] is String ? json['deviceId'] as String : '',
      revision: revision < 0 ? 0 : revision,
      updatedAt: _asDateTime(json['updatedAt']) ?? _epoch,
      favorites: _asList(json['favorites']),
      history: _asStringMap(json['history']),
      chapterPositions: _asStringMap(json['chapterPositions']),
      bookmarks: _asList(json['bookmarks']),
      playbackSettings: _asStringMap(json['playbackSettings']),
      customSources: _asList(json['customSources']),
      deletions: _asStringMap(json['deletions']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'schemaVersion': schemaVersion,
    'deviceId': deviceId,
    'revision': revision,
    'updatedAt': updatedAt.toUtc().toIso8601String(),
    'favorites': favorites,
    'history': history,
    'chapterPositions': chapterPositions,
    'bookmarks': bookmarks,
    'playbackSettings': playbackSettings,
    'customSources': customSources,
    'deletions': deletions,
  };

  /// 按记录合并本地与远端数据，而不是用较新的整包覆盖另一端。
  ///
  /// Map 使用键匹配，List 使用记录中的 `id`/`key`/`recordId`/`uid`，并兼容
  /// `sourceId + rawId`、`bookId + chapterId`。无法识别类型或无 id 的 List
  /// 元素会被忽略。记录依次比较 updatedAt（无则 createdAt）与 revision；
  /// 缺少记录级版本时才以所属 payload 的版本兜底。时间相同则墓碑优先。
  static SyncPayload merge(
    SyncPayload local,
    SyncPayload? remote, {
    bool syncPlugins = true,
    bool syncDeletions = true,
  }) {
    final Map<String, _Tombstone> tombstones = syncDeletions
        ? _mergeTombstones(local, remote)
        : <String, _Tombstone>{};
    final DateTime remoteTime = remote?.updatedAt ?? _epoch;
    final int remoteRevision = remote?.revision ?? 0;
    final int remoteSchema = remote?.schemaVersion ?? 0;

    return SyncPayload(
      schemaVersion: local.schemaVersion >= remoteSchema
          ? local.schemaVersion
          : remoteSchema,
      deviceId: local.deviceId.isNotEmpty
          ? local.deviceId
          : remote?.deviceId ?? '',
      revision: local.revision >= remoteRevision
          ? local.revision
          : remoteRevision,
      updatedAt: local.updatedAt.isAfter(remoteTime)
          ? local.updatedAt
          : remote == null
          ? local.updatedAt
          : remote.updatedAt,
      favorites: _mergeLists(
        local.favorites,
        remote?.favorites,
        local,
        remote,
        'favorites',
        tombstones,
      ),
      history: _mergeMaps(
        local.history,
        remote?.history,
        local,
        remote,
        'history',
        tombstones,
      ),
      chapterPositions: _mergeMaps(
        local.chapterPositions,
        remote?.chapterPositions,
        local,
        remote,
        'chapterPositions',
        tombstones,
      ),
      bookmarks: _mergeLists(
        local.bookmarks,
        remote?.bookmarks,
        local,
        remote,
        'bookmarks',
        tombstones,
      ),
      playbackSettings: _mergeMaps(
        local.playbackSettings,
        remote?.playbackSettings,
        local,
        remote,
        'playbackSettings',
        tombstones,
      ),
      customSources: syncPlugins
          ? _mergeLists(
              local.customSources,
              remote?.customSources,
              local,
              remote,
              'customSources',
              tombstones,
            )
          : _mergeLists(
              local.customSources,
              null,
              local,
              null,
              'customSources',
              const <String, _Tombstone>{},
            ),
      deletions: !syncDeletions
          ? _copyMap(local.deletions)
          : local.deletions == null && remote?.deletions == null
          ? null
          : _tombstonesToJson(tombstones),
    );
  }

  static List<dynamic>? _mergeLists(
    List<dynamic>? local,
    List<dynamic>? remote,
    SyncPayload localPayload,
    SyncPayload? remotePayload,
    String collection,
    Map<String, _Tombstone> tombstones,
  ) {
    if (local == null && remote == null) return null;
    final Map<String, dynamic> merged = <String, dynamic>{};

    for (final dynamic item in local ?? const <dynamic>[]) {
      final Map<String, dynamic>? record = _asStringMap(item);
      final String? id = record == null ? null : _recordIdentity(record);
      if (record == null || id == null) continue;
      final dynamic previous = merged[id];
      if (previous == null ||
          _compareRecords(record, previous, localPayload, localPayload) > 0) {
        merged[id] = record;
      }
    }

    for (final dynamic item in remote ?? const <dynamic>[]) {
      final Map<String, dynamic>? record = _asStringMap(item);
      final String? id = record == null ? null : _recordIdentity(record);
      if (record == null || id == null) continue;
      final dynamic previous = merged[id];
      if (previous == null ||
          _compareRecords(
                record,
                previous,
                remotePayload ?? localPayload,
                localPayload,
              ) >
              0) {
        merged[id] = record;
      }
    }

    merged.removeWhere(
      (String id, dynamic value) =>
          _isDeleted(id, value, collection, tombstones),
    );
    return merged.values.toList(growable: false);
  }

  static Map<String, dynamic>? _mergeMaps(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
    SyncPayload localPayload,
    SyncPayload? remotePayload,
    String collection,
    Map<String, _Tombstone> tombstones,
  ) {
    if (local == null && remote == null) return null;
    final Map<String, dynamic> merged = <String, dynamic>{...?local};
    for (final MapEntry<String, dynamic> entry
        in remote?.entries ?? const <MapEntry<String, dynamic>>[]) {
      final dynamic previous = merged[entry.key];
      if (!merged.containsKey(entry.key) ||
          _compareRecords(
                entry.value,
                previous,
                remotePayload ?? localPayload,
                localPayload,
              ) >
              0) {
        merged[entry.key] = entry.value;
      }
    }
    merged.removeWhere(
      (String id, dynamic value) =>
          _isDeleted(id, value, collection, tombstones),
    );
    return merged;
  }

  static int _compareRecords(
    dynamic candidate,
    dynamic current,
    SyncPayload candidatePayload,
    SyncPayload currentPayload,
  ) {
    final _RecordVersion candidateVersion = _RecordVersion.fromValue(candidate);
    final _RecordVersion currentVersion = _RecordVersion.fromValue(current);
    final DateTime candidateTime =
        candidateVersion.time ?? candidatePayload.updatedAt;
    final DateTime currentTime =
        currentVersion.time ?? currentPayload.updatedAt;
    final int byTime = candidateTime.compareTo(currentTime);
    if (byTime != 0) return byTime;
    final int candidateRevision =
        candidateVersion.revision ?? candidatePayload.revision;
    final int currentRevision =
        currentVersion.revision ?? currentPayload.revision;
    return candidateRevision.compareTo(currentRevision);
  }

  static bool _isDeleted(
    String id,
    dynamic value,
    String collection,
    Map<String, _Tombstone> tombstones,
  ) {
    for (final _Tombstone tombstone in tombstones.values) {
      if (tombstone.id != id) continue;
      if (tombstone.collection != null && tombstone.collection != collection) {
        continue;
      }
      final DateTime? recordTime = _RecordVersion.fromValue(value).time;
      // 无记录时间的旧数据无法证明比墓碑新，删除优先；要复活记录必须带时间。
      if (recordTime == null || !tombstone.deletedAt.isBefore(recordTime)) {
        return true;
      }
    }
    return false;
  }

  static Map<String, _Tombstone> _mergeTombstones(
    SyncPayload local,
    SyncPayload? remote,
  ) {
    final Map<String, _Tombstone> result = <String, _Tombstone>{};

    void addAll(Map<String, dynamic>? source, SyncPayload payload) {
      for (final MapEntry<String, dynamic> entry
          in source?.entries ?? const <MapEntry<String, dynamic>>[]) {
        final _Tombstone? tombstone = _Tombstone.parse(
          entry.key,
          entry.value,
          payload,
        );
        if (tombstone == null) continue;
        final _Tombstone? previous = result[tombstone.target];
        if (previous == null || tombstone.isNewerThan(previous)) {
          result[tombstone.target] = tombstone;
        }
      }
    }

    addAll(local.deletions, local);
    if (remote != null) addAll(remote.deletions, remote);
    return result;
  }

  static Map<String, dynamic> _tombstonesToJson(
    Map<String, _Tombstone> tombstones,
  ) {
    final Map<String, dynamic> result = <String, dynamic>{};
    for (final _Tombstone tombstone in tombstones.values) {
      String key = tombstone.sourceKey;
      if (result.containsKey(key)) key = tombstone.target;
      var suffix = 2;
      while (result.containsKey(key)) {
        key = '${tombstone.target}:$suffix';
        suffix++;
      }
      result[key] = <String, dynamic>{
        ...tombstone.value,
        'targetId': tombstone.id,
        if (tombstone.collection != null) 'collection': tombstone.collection,
      };
    }
    return result;
  }

  static String? _recordIdentity(Map<String, dynamic> record) {
    for (final String key in const <String>['id', 'key', 'recordId', 'uid']) {
      final String? value = _identityPart(record[key]);
      if (value != null) return value;
    }
    final String? sourceId = _identityPart(record['sourceId']);
    final String? rawId = _identityPart(record['rawId']);
    if (sourceId != null && rawId != null) return '$sourceId:$rawId';
    final String? bookId = _identityPart(record['bookId']);
    final String? chapterId = _identityPart(record['chapterId']);
    if (bookId != null && chapterId != null) return '$bookId:$chapterId';
    return bookId ?? chapterId ?? sourceId;
  }

  static String? _identityPart(Object? value) {
    if (value is String) {
      final String trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }
    if (value is num) return value.toString();
    return null;
  }

  static Map<String, dynamic>? _asStringMap(Object? value) {
    if (value is! Map<Object?, Object?>) return null;
    final Map<String, dynamic> result = <String, dynamic>{};
    for (final MapEntry<Object?, Object?> entry in value.entries) {
      final Object? key = entry.key;
      if (key is! String) return null;
      result[key] = entry.value;
    }
    return result;
  }

  static List<dynamic>? _asList(Object? value) {
    if (value is! List<dynamic>) return null;
    return List<dynamic>.from(value);
  }

  static Map<String, dynamic>? _copyMap(Map<String, dynamic>? value) =>
      value == null ? null : Map<String, dynamic>.from(value);

  static int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.isFinite ? value.toInt() : null;
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static DateTime? _asDateTime(Object? value) {
    Object? raw = value;
    if (raw is String) {
      final String text = raw.trim();
      final num? numeric = num.tryParse(text);
      if (numeric == null) return DateTime.tryParse(text)?.toUtc();
      raw = numeric;
    }
    if (raw is! num || !raw.isFinite) return null;
    try {
      return DateTime.fromMillisecondsSinceEpoch(raw.toInt(), isUtc: true);
    } on ArgumentError {
      return null;
    }
  }
}

class _RecordVersion {
  const _RecordVersion(this.time, this.revision);

  factory _RecordVersion.fromValue(Object? value) {
    final Map<String, dynamic>? record = SyncPayload._asStringMap(value);
    if (record == null) return const _RecordVersion(null, null);
    return _RecordVersion(
      SyncPayload._asDateTime(record['updatedAt']) ??
          SyncPayload._asDateTime(record['createdAt']),
      SyncPayload._asInt(record['revision']),
    );
  }

  final DateTime? time;
  final int? revision;
}

class _Tombstone {
  const _Tombstone({
    required this.target,
    required this.id,
    required this.collection,
    required this.deletedAt,
    required this.revision,
    required this.sourceKey,
    required this.value,
  });

  static const Set<String> _collections = <String>{
    'favorites',
    'history',
    'chapterPositions',
    'bookmarks',
    'playbackSettings',
    'customSources',
  };

  final String target;
  final String id;
  final String? collection;
  final DateTime deletedAt;
  final int revision;
  final String sourceKey;
  final Map<String, dynamic> value;

  static _Tombstone? parse(
    String sourceKey,
    Object? rawValue,
    SyncPayload payload,
  ) {
    final Map<String, dynamic>? value = SyncPayload._asStringMap(rawValue);
    if (value == null) return null;
    final DateTime? deletedAt = SyncPayload._asDateTime(value['deletedAt']);
    if (deletedAt == null) return null;

    String? collection;
    final Object? rawCollection = value['collection'] ?? value['type'];
    if (rawCollection != null) {
      if (rawCollection is! String || !_collections.contains(rawCollection)) {
        return null;
      }
      collection = rawCollection;
    }

    String? id;
    for (final String key in const <String>[
      'targetId',
      'recordId',
      'id',
      'key',
    ]) {
      id = SyncPayload._identityPart(value[key]);
      if (id != null) break;
    }

    final _QualifiedKey? qualified = _QualifiedKey.tryParse(sourceKey);
    if (id == null) {
      if (collection == null && qualified != null) {
        collection = qualified.collection;
        id = qualified.id;
      } else {
        id = sourceKey;
        if (qualified != null && qualified.collection == collection) {
          id = qualified.id;
        }
      }
    } else if (collection == null && qualified != null) {
      collection = qualified.collection;
    }
    if (id.isEmpty) return null;

    return _Tombstone(
      target: '${collection ?? '*'}:$id',
      id: id,
      collection: collection,
      deletedAt: deletedAt,
      revision: SyncPayload._asInt(value['revision']) ?? payload.revision,
      sourceKey: sourceKey,
      value: value,
    );
  }

  bool isNewerThan(_Tombstone other) {
    final int byTime = deletedAt.compareTo(other.deletedAt);
    if (byTime != 0) return byTime > 0;
    return revision > other.revision;
  }
}

class _QualifiedKey {
  const _QualifiedKey(this.collection, this.id);

  final String collection;
  final String id;

  static _QualifiedKey? tryParse(String key) {
    final int colon = key.indexOf(':');
    final int slash = key.indexOf('/');
    final int split;
    if (colon < 0) {
      split = slash;
    } else if (slash < 0) {
      split = colon;
    } else {
      split = colon < slash ? colon : slash;
    }
    if (split <= 0 || split >= key.length - 1) return null;
    final String collection = key.substring(0, split);
    if (!_Tombstone._collections.contains(collection)) return null;
    return _QualifiedKey(collection, key.substring(split + 1));
  }
}
