import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';

/// 一集自然结束（或跳过片尾）后的播放策略。
enum PlaybackMode {
  sequential,
  single,
  list;

  static const PlaybackMode repeatOne = single;
  static const PlaybackMode repeatAll = list;
}

class SettingsStore extends ChangeNotifier {
  SettingsStore(this._prefs) {
    _load();
  }

  final SharedPreferences _prefs;

  static const String _kBiliCookie = 'bili_sessdata';
  static const String _kCustomFeeds = 'custom_feeds';
  static const String _kWebdavUrl = 'webdav_url';
  static const String _kWebdavUser = 'webdav_user';
  static const String _kWebdavPassword = 'webdav_password';
  static const String _kLocalPath = 'local_path';
  static const String _kAddedSources = 'added_sources_v1';
  static const String _kSpeed = 'playback_speed';
  static const String _kThemeMode = 'theme_mode';
  static const String _kThemeSeedIndex = 'theme_seed_index';
  static const String _kAutoPlayNext = 'auto_play_next';
  static const String _kAutoCache = 'auto_cache';
  static const String _kAutoCacheCount = 'auto_cache_count';
  static const String _kAutoCacheDelaySeconds = 'auto_cache_delay_seconds';
  static const String _kCacheLimitMb = 'cache_limit_mb';
  static const String _kSeekStepSeconds = 'seek_step_seconds';
  static const String _kSkipSilence = 'skip_silence';
  static const String _kBookPlayback = 'book_playback_v1';
  static const String _kAudioEffect = 'audio_effect';
  static const String _kPlayerAppearance = 'player_appearance';
  static const String _kNotificationLayout = 'notification_layout';

  static const Set<String> audioEffectIds = <String>{
    'standard',
    'voice',
    'bass',
    'treble',
    'night',
  };
  static const Set<String> playerAppearances = <String>{
    'classic',
    'immersive',
    'vinyl',
    'minimal',
    'transcript',
  };
  static const Set<String> notificationLayouts = <String>{
    'default',
    'audiobook',
    'chapter',
  };

  late String biliSessData;
  late List<String> customFeeds;
  late String webdavUrl;
  late String webdavUser;
  late String webdavPassword;
  late String localPath;

  /// 用户在源仓库里添加的书源 id。应用不自带任何启用的源。
  late List<String> addedSources;
  late double speed;

  /// 'system' / 'light' / 'dark'，对应 MD3 的三种配色模式。
  late String themeMode;

  /// 品牌种子色在 AppTheme.seedPalette 中的下标。
  late int themeSeedIndex;

  /// 一集播完后自动播放下一集。
  late bool autoPlayNext;

  /// 播放时自动缓存（当前集 + 后续若干集）。
  late bool autoCache;

  /// 自动缓存向前预取的集数（1–20）。
  late int autoCacheCount;

  /// 缓存空间上限（MB），0 表示不限制。
  late int cacheLimitMb;

  /// 自动缓存延迟，避免刚开始试播就下载后续章节。
  late int autoCacheDelaySeconds;

  /// 快进 / 快退的秒数。
  late int seekStepSeconds;

  /// 是否让音频引擎跳过静音片段。
  late bool skipSilence;

  /// standard / voice / bass / treble / night。
  late String audioEffect;

  /// classic / immersive / vinyl / minimal / transcript。
  late String playerAppearance;

  /// default / audiobook / chapter。
  late String notificationLayout;

  final Map<String, PlaybackMode> _playbackModes = <String, PlaybackMode>{};
  final Map<String, double> _bookSpeeds = <String, double>{};
  final Map<String, double> _bookVolumes = <String, double>{};
  final Map<String, int> _skipIntroSeconds = <String, int>{};
  final Map<String, int> _skipOutroSeconds = <String, int>{};
  final Map<String, DateTime> _bookPlaybackUpdatedAt = <String, DateTime>{};

  void _load() {
    biliSessData = _prefs.getString(_kBiliCookie) ?? '';
    customFeeds = _decodeList(_prefs.getString(_kCustomFeeds));
    webdavUrl = _prefs.getString(_kWebdavUrl) ?? '';
    webdavUser = _prefs.getString(_kWebdavUser) ?? '';
    webdavPassword = _prefs.getString(_kWebdavPassword) ?? '';
    localPath = _prefs.getString(_kLocalPath) ?? '';
    addedSources = _decodeList(_prefs.getString(_kAddedSources));
    speed = _prefs.getDouble(_kSpeed) ?? 1.0;
    themeMode = _prefs.getString(_kThemeMode) ?? 'system';
    themeSeedIndex = (_prefs.getInt(_kThemeSeedIndex) ?? 0).clamp(0, 6);
    autoPlayNext = _prefs.getBool(_kAutoPlayNext) ?? true;
    autoCache = _prefs.getBool(_kAutoCache) ?? true;
    autoCacheCount = (_prefs.getInt(_kAutoCacheCount) ?? 3).clamp(1, 20);
    autoCacheDelaySeconds = (_prefs.getInt(_kAutoCacheDelaySeconds) ?? 120)
        .clamp(0, 600);
    final int storedCacheLimit = _prefs.getInt(_kCacheLimitMb) ?? 2048;
    cacheLimitMb = storedCacheLimit < 0 ? 0 : storedCacheLimit;
    seekStepSeconds = (_prefs.getInt(_kSeekStepSeconds) ?? 10).clamp(5, 120);
    skipSilence = _prefs.getBool(_kSkipSilence) ?? false;
    audioEffect = normalizeAudioEffect(_prefs.getString(_kAudioEffect));
    playerAppearance = normalizePlayerAppearance(
      _prefs.getString(_kPlayerAppearance),
    );
    notificationLayout = normalizeNotificationLayout(
      _prefs.getString(_kNotificationLayout),
    );
    _loadBookPlayback();
  }

  static String normalizeAudioEffect(String? value) =>
      audioEffectIds.contains(value) ? value! : 'standard';

  static String normalizePlayerAppearance(String? value) =>
      playerAppearances.contains(value) ? value! : 'classic';

  static String normalizeNotificationLayout(String? value) =>
      notificationLayouts.contains(value) ? value! : 'default';

  static List<String> _decodeList(String? value) {
    if (value == null || value.isEmpty) return <String>[];
    try {
      final decoded = jsonDecode(value) as List;
      return decoded.map((dynamic e) => '$e').toList();
    } catch (_) {
      return <String>[];
    }
  }

  void _loadBookPlayback() {
    final String? encoded = _prefs.getString(_kBookPlayback);
    if (encoded == null || encoded.isEmpty) return;
    try {
      final Object? decoded = jsonDecode(encoded);
      if (decoded is! Map<String, dynamic>) return;
      for (final MapEntry<String, dynamic> entry in decoded.entries) {
        final Object? value = entry.value;
        if (value is! Map<String, dynamic>) continue;
        _bookPlaybackUpdatedAt[entry.key] = _dateTimeValue(value['updatedAt']);
        final Object? mode = value['mode'];
        if (mode is String) {
          for (final PlaybackMode candidate in PlaybackMode.values) {
            if (candidate.name == mode) _playbackModes[entry.key] = candidate;
          }
        }
        final Object? speed = value['speed'];
        if (speed is num) {
          _bookSpeeds[entry.key] = speed.toDouble().clamp(0.5, 3.0);
        }
        final Object? volume = value['volume'];
        if (volume is num) {
          _bookVolumes[entry.key] = volume.toDouble().clamp(0.0, 5.0);
        }
        final Object? intro = value['skipIntro'];
        if (intro is num) {
          _skipIntroSeconds[entry.key] = intro.toInt() < 0 ? 0 : intro.toInt();
        }
        final Object? outro = value['skipOutro'];
        if (outro is num) {
          _skipOutroSeconds[entry.key] = outro.toInt() < 0 ? 0 : outro.toInt();
        }
      }
    } catch (_) {
      // 单份扩展设置损坏时仍保留其他应用设置。
    }
  }

  PlaybackMode playbackModeFor(String bookId) =>
      _playbackModes[bookId] ?? PlaybackMode.sequential;

  double speedFor(String bookId) => _bookSpeeds[bookId] ?? speed;

  double volumeFor(String bookId) => _bookVolumes[bookId] ?? 1.0;

  int skipIntroFor(String bookId) => _skipIntroSeconds[bookId] ?? 0;

  int skipOutroFor(String bookId) => _skipOutroSeconds[bookId] ?? 0;

  Set<String> get _bookPlaybackIds => <String>{
    ..._playbackModes.keys,
    ..._bookSpeeds.keys,
    ..._bookVolumes.keys,
    ..._skipIntroSeconds.keys,
    ..._skipOutroSeconds.keys,
  };

  Map<String, dynamic> _bookPlaybackRecord(String id) => <String, dynamic>{
    'bookId': id,
    if (_playbackModes[id] != null) 'mode': _playbackModes[id]!.name,
    if (_bookSpeeds[id] != null) 'speed': _bookSpeeds[id],
    if (_bookVolumes[id] != null) 'volume': _bookVolumes[id],
    if (_skipIntroSeconds[id] != null) 'skipIntro': _skipIntroSeconds[id],
    if (_skipOutroSeconds[id] != null) 'skipOutro': _skipOutroSeconds[id],
    'updatedAt': (_bookPlaybackUpdatedAt[id] ?? _epoch).millisecondsSinceEpoch,
  };

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  static DateTime _dateTimeValue(Object? value) {
    if (value is num && value.isFinite) {
      return DateTime.fromMillisecondsSinceEpoch(value.toInt());
    }
    if (value is String) {
      final int? milliseconds = int.tryParse(value);
      if (milliseconds != null) {
        return DateTime.fromMillisecondsSinceEpoch(milliseconds);
      }
      final DateTime? parsed = DateTime.tryParse(value);
      if (parsed != null) return parsed;
    }
    return _epoch;
  }

  void _touchBookPlayback(String bookId) {
    _bookPlaybackUpdatedAt[bookId] = DateTime.now().toUtc();
  }

  Future<void> _saveBookPlayback() async {
    final List<String> sortedIds = _bookPlaybackIds.toList()..sort();
    final Map<String, dynamic> encoded = <String, dynamic>{
      for (final String id in sortedIds) id: _bookPlaybackRecord(id),
    };
    await _prefs.setString(_kBookPlayback, jsonEncode(encoded));
  }

  /// 每书设置使用独立记录和时间戳，云同步不会用整包覆盖其他书。
  Map<String, dynamic> exportPlaybackSettings() => <String, dynamic>{
    for (final String id in _bookPlaybackIds) id: _bookPlaybackRecord(id),
  };

  Future<void> applyPlaybackSettings(Map<String, dynamic> records) async {
    bool changed = false;
    for (final MapEntry<String, dynamic> entry in records.entries) {
      final String id = entry.key;
      final Object? raw = entry.value;
      if (id.isEmpty || raw is! Map<String, dynamic>) continue;
      final DateTime remoteTime = _dateTimeValue(raw['updatedAt']);
      final DateTime? localTime = _bookPlaybackUpdatedAt[id];
      if (localTime != null && !remoteTime.isAfter(localTime)) continue;

      _playbackModes.remove(id);
      _bookSpeeds.remove(id);
      _bookVolumes.remove(id);
      _skipIntroSeconds.remove(id);
      _skipOutroSeconds.remove(id);
      final Object? mode = raw['mode'];
      if (mode is String) {
        for (final PlaybackMode candidate in PlaybackMode.values) {
          if (candidate.name == mode) _playbackModes[id] = candidate;
        }
      }
      final Object? speed = raw['speed'];
      if (speed is num && speed.isFinite) {
        _bookSpeeds[id] = speed.toDouble().clamp(0.5, 3.0);
      }
      final Object? volume = raw['volume'];
      if (volume is num && volume.isFinite) {
        _bookVolumes[id] = volume.toDouble().clamp(0.0, 5.0);
      }
      final Object? intro = raw['skipIntro'];
      if (intro is num && intro.isFinite) {
        _skipIntroSeconds[id] = intro.toInt() < 0 ? 0 : intro.toInt();
      }
      final Object? outro = raw['skipOutro'];
      if (outro is num && outro.isFinite) {
        _skipOutroSeconds[id] = outro.toInt() < 0 ? 0 : outro.toInt();
      }
      _bookPlaybackUpdatedAt[id] = remoteTime;
      changed = true;
    }
    if (!changed) return;
    await _saveBookPlayback();
    notifyListeners();
  }

  SourceContext get context => SourceContext(
    biliSessData: biliSessData,
    customFeeds: List<String>.from(customFeeds),
    webdavUrl: webdavUrl,
    webdavUser: webdavUser,
    webdavPassword: webdavPassword,
    localPath: localPath,
  );

  bool isEnabled(String sourceId) => addedSources.contains(sourceId);

  /// 添加 / 移除一个书源。应用出厂不带任何启用的源，全靠用户在这里勾选。
  Future<void> setSourceEnabled(String sourceId, bool enabled) async {
    final next = List<String>.from(addedSources);
    if (enabled) {
      if (!next.contains(sourceId)) next.add(sourceId);
    } else {
      next.remove(sourceId);
    }
    addedSources = next;
    await _prefs.setString(_kAddedSources, jsonEncode(next));
    notifyListeners();
  }

  Future<void> setBiliSessData(String value) async {
    biliSessData = value.trim();
    await _prefs.setString(_kBiliCookie, biliSessData);
    notifyListeners();
  }

  Future<void> setWebdav(String url, String user, String password) async {
    webdavUrl = url.trim();
    webdavUser = user.trim();
    webdavPassword = password;
    await _prefs.setString(_kWebdavUrl, webdavUrl);
    await _prefs.setString(_kWebdavUser, webdavUser);
    await _prefs.setString(_kWebdavPassword, webdavPassword);
    notifyListeners();
  }

  Future<void> setLocalPath(String value) async {
    localPath = value.trim();
    await _prefs.setString(_kLocalPath, localPath);
    notifyListeners();
  }

  Future<void> setSpeed(double value) async {
    speed = value.clamp(0.5, 3.0);
    await _prefs.setDouble(_kSpeed, speed);
    notifyListeners();
  }

  Future<void> setPlaybackMode(String bookId, PlaybackMode value) async {
    _playbackModes[bookId] = value;
    _touchBookPlayback(bookId);
    await _saveBookPlayback();
    notifyListeners();
  }

  Future<void> setBookSpeed(String bookId, double value) async {
    _bookSpeeds[bookId] = value.clamp(0.5, 3.0);
    _touchBookPlayback(bookId);
    await _saveBookPlayback();
    notifyListeners();
  }

  Future<void> setBookVolume(String bookId, double value) async {
    _bookVolumes[bookId] = value.clamp(0.0, 5.0);
    _touchBookPlayback(bookId);
    await _saveBookPlayback();
    notifyListeners();
  }

  Future<void> setBookSkip(
    String bookId, {
    int? introSeconds,
    int? outroSeconds,
  }) async {
    if (introSeconds == null && outroSeconds == null) return;
    if (introSeconds != null) {
      _skipIntroSeconds[bookId] = introSeconds < 0 ? 0 : introSeconds;
    }
    if (outroSeconds != null) {
      _skipOutroSeconds[bookId] = outroSeconds < 0 ? 0 : outroSeconds;
    }
    _touchBookPlayback(bookId);
    await _saveBookPlayback();
    notifyListeners();
  }

  Future<void> setSeekStepSeconds(int value) async {
    seekStepSeconds = value.clamp(5, 120);
    await _prefs.setInt(_kSeekStepSeconds, seekStepSeconds);
    notifyListeners();
  }

  Future<void> setSkipSilence(bool value) async {
    skipSilence = value;
    await _prefs.setBool(_kSkipSilence, value);
    notifyListeners();
  }

  Future<void> setAudioEffect(String value) async {
    final String normalized = normalizeAudioEffect(value);
    if (audioEffect == normalized) return;
    audioEffect = normalized;
    await _prefs.setString(_kAudioEffect, normalized);
    notifyListeners();
  }

  Future<void> setPlayerAppearance(String value) async {
    final String normalized = normalizePlayerAppearance(value);
    if (playerAppearance == normalized) return;
    playerAppearance = normalized;
    await _prefs.setString(_kPlayerAppearance, normalized);
    notifyListeners();
  }

  Future<void> setNotificationLayout(String value) async {
    final String normalized = normalizeNotificationLayout(value);
    if (notificationLayout == normalized) return;
    notificationLayout = normalized;
    await _prefs.setString(_kNotificationLayout, normalized);
    notifyListeners();
  }

  Future<void> setThemeMode(String value) async {
    if (themeMode == value) return;
    themeMode = value;
    await _prefs.setString(_kThemeMode, value);
    notifyListeners();
  }

  Future<void> setThemeSeedIndex(int value) async {
    final int normalized = value.clamp(0, 6);
    if (themeSeedIndex == normalized) return;
    themeSeedIndex = normalized;
    await _prefs.setInt(_kThemeSeedIndex, normalized);
    notifyListeners();
  }

  Future<void> setAutoCache(bool value) async {
    autoCache = value;
    await _prefs.setBool(_kAutoCache, value);
    notifyListeners();
  }

  Future<void> setAutoCacheCount(int value) async {
    autoCacheCount = value.clamp(1, 20);
    await _prefs.setInt(_kAutoCacheCount, autoCacheCount);
    notifyListeners();
  }

  Future<void> setAutoCacheDelaySeconds(int value) async {
    autoCacheDelaySeconds = value.clamp(0, 600);
    await _prefs.setInt(_kAutoCacheDelaySeconds, autoCacheDelaySeconds);
    notifyListeners();
  }

  Future<void> setCacheLimitMb(int value) async {
    cacheLimitMb = value < 0 ? 0 : value;
    await _prefs.setInt(_kCacheLimitMb, cacheLimitMb);
    notifyListeners();
  }

  Future<void> setAutoPlayNext(bool value) async {
    if (autoPlayNext == value) return;
    autoPlayNext = value;
    await _prefs.setBool(_kAutoPlayNext, value);
    notifyListeners();
  }

  Future<void> addCustomFeed(String url) async {
    final value = url.trim();
    if (value.isEmpty || customFeeds.contains(value)) return;
    customFeeds = <String>[...customFeeds, value];
    await _prefs.setString(_kCustomFeeds, jsonEncode(customFeeds));
    notifyListeners();
  }

  Future<void> removeCustomFeed(String url) async {
    customFeeds = customFeeds.where((String item) => item != url).toList();
    await _prefs.setString(_kCustomFeeds, jsonEncode(customFeeds));
    notifyListeners();
  }
}
