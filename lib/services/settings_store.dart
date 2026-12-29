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
  static const String _kSourceColumns = 'source_columns';
  static const String _kChapterColumns = 'chapter_columns';
  static const String _kShowPlaybackMode = 'show_playback_mode';
  static const String _kResumeRewindSeconds = 'resume_rewind_seconds';
  static const String _kCustomUserAgent = 'custom_user_agent';
  static const String _kKeepAwake = 'keep_awake_while_playing';
  static const String _kSleepStopService = 'sleep_stop_service';
  static const String _kStartupPage = 'startup_page';
  static const String _kAggregateSearch = 'aggregate_search';
  static const String _kExactSearch = 'exact_search';
  static const String _kSearchHistory = 'search_history';
  static const String _kLockScreenCover = 'lock_screen_cover';
  static const String _kForceDefaultCover = 'force_default_cover';
  static const String _kDefaultCoverPath = 'default_cover_path';
  static const String _kTranscriptFontSize = 'transcript_font_size';
  static const String _kFavoriteSort = 'favorite_sort';
  static const String _kFavoriteDirectPlay = 'favorite_direct_play';

  static const Set<String> transcriptFontSizes = <String>{
    'small',
    'medium',
    'large',
  };
  static const Set<String> startupPages = <String>{
    'off',
    'sources',
    'favorites',
    'history',
    'playing',
  };
  static const Set<String> favoriteSorts = <String>{
    'recent',
    'title',
    'author',
    'progress',
  };
  static const int searchHistoryLimit = 20;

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

  /// 书源列表的列数（1–5 列）。
  late int sourceColumns;

  /// 详情页章节目录的列数（1–3 列）。
  late int chapterColumns;

  /// 是否在播放页显示「播放模式」快捷按钮。
  late bool showPlaybackMode;

  /// 恢复播放时后退几秒（0 表示原位继续）。
  late int resumeRewindSeconds;

  /// 自定义 UA；为空时使用内置浏览器 UA。
  late String customUserAgent;

  /// 播放时是否保持 CPU 唤醒。
  late bool keepAwakeWhilePlaying;

  /// 定时关闭到点后是否完全退出播放服务（false 表示仅暂停）。
  late bool sleepStopService;

  /// 启动时自动打开的页面：off / sources / favorites / history / playing。
  late String startupPage;

  /// 打开「搜索」时是否跨全部已启用源聚合查询。
  late bool aggregateSearch;

  /// 搜索结果是否要求标题或作者完整包含关键词。
  late bool exactSearch;

  /// 最近搜索记录（最新在前）。
  late List<String> searchHistory;

  /// 锁屏 / 通知栏媒体卡片是否显示封面。
  late bool lockScreenCover;

  /// 是否强制所有书籍使用默认封面。
  late bool forceDefaultCover;

  /// 默认封面图片路径（空表示使用内置占位封面）。
  late String defaultCoverPath;

  /// 文稿字号：small / medium / large。
  late String transcriptFontSize;

  /// 收藏排序：recent / title / author / progress。
  late String favoriteSort;

  /// 点击收藏条目时是否直接开始播放（false 表示先进入详情页）。
  late bool favoriteDirectPlay;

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
    sourceColumns = (_prefs.getInt(_kSourceColumns) ?? 1).clamp(1, 5);
    chapterColumns = (_prefs.getInt(_kChapterColumns) ?? 1).clamp(1, 3);
    showPlaybackMode = _prefs.getBool(_kShowPlaybackMode) ?? true;
    resumeRewindSeconds = (_prefs.getInt(_kResumeRewindSeconds) ?? 0).clamp(
      0,
      60,
    );
    customUserAgent = _prefs.getString(_kCustomUserAgent) ?? '';
    keepAwakeWhilePlaying = _prefs.getBool(_kKeepAwake) ?? true;
    sleepStopService = _prefs.getBool(_kSleepStopService) ?? true;
    startupPage = normalizeStartupPage(_prefs.getString(_kStartupPage));
    aggregateSearch = _prefs.getBool(_kAggregateSearch) ?? true;
    exactSearch = _prefs.getBool(_kExactSearch) ?? false;
    searchHistory = _decodeList(_prefs.getString(_kSearchHistory))
        .take(searchHistoryLimit)
        .toList();
    lockScreenCover = _prefs.getBool(_kLockScreenCover) ?? true;
    forceDefaultCover = _prefs.getBool(_kForceDefaultCover) ?? false;
    defaultCoverPath = _prefs.getString(_kDefaultCoverPath) ?? '';
    transcriptFontSize = normalizeTranscriptFontSize(
      _prefs.getString(_kTranscriptFontSize),
    );
    favoriteSort = normalizeFavoriteSort(_prefs.getString(_kFavoriteSort));
    favoriteDirectPlay = _prefs.getBool(_kFavoriteDirectPlay) ?? false;
    _loadBookPlayback();
  }

  static String normalizeStartupPage(String? value) =>
      startupPages.contains(value) ? value! : 'off';

  static String normalizeTranscriptFontSize(String? value) =>
      transcriptFontSizes.contains(value) ? value! : 'medium';

  /// 文稿字号倍率，供播放页的文稿视图直接使用。
  double get transcriptTextScale => switch (transcriptFontSize) {
    'small' => 0.875,
    'large' => 1.25,
    _ => 1.0,
  };

  static String normalizeFavoriteSort(String? value) =>
      favoriteSorts.contains(value) ? value! : 'recent';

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

  Future<void> setSourceColumns(int value) async {
    final int normalized = value.clamp(1, 5);
    if (sourceColumns == normalized) return;
    sourceColumns = normalized;
    await _prefs.setInt(_kSourceColumns, normalized);
    notifyListeners();
  }

  Future<void> setChapterColumns(int value) async {
    final int normalized = value.clamp(1, 3);
    if (chapterColumns == normalized) return;
    chapterColumns = normalized;
    await _prefs.setInt(_kChapterColumns, normalized);
    notifyListeners();
  }

  Future<void> setShowPlaybackMode(bool value) async {
    if (showPlaybackMode == value) return;
    showPlaybackMode = value;
    await _prefs.setBool(_kShowPlaybackMode, value);
    notifyListeners();
  }

  Future<void> setResumeRewindSeconds(int value) async {
    final int normalized = value.clamp(0, 60);
    if (resumeRewindSeconds == normalized) return;
    resumeRewindSeconds = normalized;
    await _prefs.setInt(_kResumeRewindSeconds, normalized);
    notifyListeners();
  }

  Future<void> setCustomUserAgent(String value) async {
    final String normalized = value.trim();
    if (customUserAgent == normalized) return;
    customUserAgent = normalized;
    await _prefs.setString(_kCustomUserAgent, normalized);
    notifyListeners();
  }

  Future<void> setKeepAwakeWhilePlaying(bool value) async {
    if (keepAwakeWhilePlaying == value) return;
    keepAwakeWhilePlaying = value;
    await _prefs.setBool(_kKeepAwake, value);
    notifyListeners();
  }

  Future<void> setSleepStopService(bool value) async {
    if (sleepStopService == value) return;
    sleepStopService = value;
    await _prefs.setBool(_kSleepStopService, value);
    notifyListeners();
  }

  Future<void> setStartupPage(String value) async {
    final String normalized = normalizeStartupPage(value);
    if (startupPage == normalized) return;
    startupPage = normalized;
    await _prefs.setString(_kStartupPage, normalized);
    notifyListeners();
  }

  Future<void> setAggregateSearch(bool value) async {
    if (aggregateSearch == value) return;
    aggregateSearch = value;
    await _prefs.setBool(_kAggregateSearch, value);
    notifyListeners();
  }

  Future<void> setExactSearch(bool value) async {
    if (exactSearch == value) return;
    exactSearch = value;
    await _prefs.setBool(_kExactSearch, value);
    notifyListeners();
  }

  /// 记录一次搜索，重复的关键词提到最前，只保留最近 20 条。
  Future<void> addSearchHistory(String keyword) async {
    final String value = keyword.trim();
    if (value.isEmpty) return;
    final List<String> next = <String>[
      value,
      ...searchHistory.where((String item) => item != value),
    ].take(searchHistoryLimit).toList();
    if (_sameList(searchHistory, next)) return;
    searchHistory = next;
    await _prefs.setString(_kSearchHistory, jsonEncode(next));
    notifyListeners();
  }

  Future<void> removeSearchHistory(String keyword) async {
    if (!searchHistory.contains(keyword)) return;
    searchHistory = searchHistory
        .where((String item) => item != keyword)
        .toList();
    await _prefs.setString(_kSearchHistory, jsonEncode(searchHistory));
    notifyListeners();
  }

  Future<void> clearSearchHistory() async {
    if (searchHistory.isEmpty) return;
    searchHistory = <String>[];
    await _prefs.setString(_kSearchHistory, jsonEncode(searchHistory));
    notifyListeners();
  }

  Future<void> setLockScreenCover(bool value) async {
    if (lockScreenCover == value) return;
    lockScreenCover = value;
    await _prefs.setBool(_kLockScreenCover, value);
    notifyListeners();
  }

  Future<void> setForceDefaultCover(bool value) async {
    if (forceDefaultCover == value) return;
    forceDefaultCover = value;
    await _prefs.setBool(_kForceDefaultCover, value);
    notifyListeners();
  }

  Future<void> setDefaultCoverPath(String value) async {
    final String normalized = value.trim();
    if (defaultCoverPath == normalized) return;
    defaultCoverPath = normalized;
    await _prefs.setString(_kDefaultCoverPath, normalized);
    notifyListeners();
  }

  Future<void> setTranscriptFontSize(String value) async {
    final String normalized = normalizeTranscriptFontSize(value);
    if (transcriptFontSize == normalized) return;
    transcriptFontSize = normalized;
    await _prefs.setString(_kTranscriptFontSize, normalized);
    notifyListeners();
  }

  Future<void> setFavoriteSort(String value) async {
    final String normalized = normalizeFavoriteSort(value);
    if (favoriteSort == normalized) return;
    favoriteSort = normalized;
    await _prefs.setString(_kFavoriteSort, normalized);
    notifyListeners();
  }

  Future<void> setFavoriteDirectPlay(bool value) async {
    if (favoriteDirectPlay == value) return;
    favoriteDirectPlay = value;
    await _prefs.setBool(_kFavoriteDirectPlay, value);
    notifyListeners();
  }

  static bool _sameList(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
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
