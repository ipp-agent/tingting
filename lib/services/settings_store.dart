import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';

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
  static const String _kAutoPlayNext = 'auto_play_next';
  static const String _kAutoCache = 'auto_cache';
  static const String _kAutoCacheCount = 'auto_cache_count';
  static const String _kCacheLimitMb = 'cache_limit_mb';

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

  /// 一集播完后自动播放下一集。
  late bool autoPlayNext;

  /// 播放时自动缓存（当前集 + 后续若干集）。
  late bool autoCache;

  /// 自动缓存向前预取的集数（1–20）。
  late int autoCacheCount;

  /// 缓存空间上限（MB），0 表示不限制。
  late int cacheLimitMb;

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
    autoPlayNext = _prefs.getBool(_kAutoPlayNext) ?? true;
    autoCache = _prefs.getBool(_kAutoCache) ?? true;
    autoCacheCount = _prefs.getInt(_kAutoCacheCount) ?? 3;
    cacheLimitMb = _prefs.getInt(_kCacheLimitMb) ?? 2048;
  }

  static List<String> _decodeList(String? value) {
    if (value == null || value.isEmpty) return <String>[];
    try {
      final decoded = jsonDecode(value) as List;
      return decoded.map((dynamic e) => '$e').toList();
    } catch (_) {
      return <String>[];
    }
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
    await _prefs.setDouble(_kSpeed, value);
    notifyListeners();
  }

  Future<void> setThemeMode(String value) async {
    if (themeMode == value) return;
    themeMode = value;
    await _prefs.setString(_kThemeMode, value);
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
