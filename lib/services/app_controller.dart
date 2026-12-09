import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';
import '../sources/registry.dart';
import '../sources/source.dart';
import 'library_store.dart';
import 'player_service.dart';
import 'settings_store.dart';

class AppController extends ChangeNotifier {
  AppController._({
    required this.settings,
    required this.library,
    required this.player,
    required this.registry,
  });

  static Future<AppController> create() async {
    final prefs = await SharedPreferences.getInstance();
    final settings = SettingsStore(prefs);
    final library = LibraryStore(prefs);
    final player = PlayerService();
    final registry = SourceRegistry();
    registry.configure(settings.context);
    final controller = AppController._(
      settings: settings,
      library: library,
      player: player,
      registry: registry,
    );
    settings.addListener(controller._onSettingsChanged);
    player.addListener(controller._onPlayerChanged);
    return controller;
  }

  /// 设计预览 / 演示用：注入离线数据源与已就绪的存储，不访问真实接口。
  ///
  /// 正式运行走 [AppController.create]；这里只是把 registry 换成示例源，
  /// 让界面可以在没有网络、没有账号的情况下被完整地看一遍（截图、走查）。
  factory AppController.preview({
    required SettingsStore settings,
    required LibraryStore library,
    required PlayerService player,
    required SourceRegistry registry,
  }) {
    final controller = AppController._(
      settings: settings,
      library: library,
      player: player,
      registry: registry,
    );
    settings.addListener(controller._onSettingsChanged);
    player.addListener(controller._onPlayerChanged);
    return controller;
  }

  final SettingsStore settings;
  final LibraryStore library;
  final PlayerService player;
  final SourceRegistry registry;

  List<ContentSource> get sources => registry.sources;

  List<ContentSource> get enabledSources => registry.sources
      .where((ContentSource source) => settings.isEnabled(source.id))
      .toList();

  ContentSource? sourceOf(String id) => registry.get(id);

  void _onSettingsChanged() {
    registry.configure(settings.context);
    notifyListeners();
  }

  void _onPlayerChanged() {
    final book = player.book;
    final chapter = player.chapter;
    if (book == null || chapter == null || player.position.inSeconds < 1) {
      return;
    }
    library.saveProgress(book, chapter, player.position, notify: false);
  }

  List<ContentSource> _targetSources(String? sourceId) {
    if (sourceId != null && sourceId.isNotEmpty) {
      final source = registry.get(sourceId);
      return source == null ? <ContentSource>[] : <ContentSource>[source];
    }
    return enabledSources;
  }

  Future<List<Book>> search(String keyword, {String? sourceId}) async {
    final sources = _targetSources(sourceId);
    final results = await Future.wait(
      sources.map((ContentSource source) => source
          .search(keyword)
          .catchError((dynamic error) => <Book>[])),
    );
    return results.expand((List<Book> books) => books).toList();
  }

  Future<List<Book>> catalog({String? sourceId, String category = ''}) async {
    final sources = _targetSources(sourceId);
    final results = await Future.wait(
      sources.map((ContentSource source) => source
          .catalog(category: category)
          .catchError((dynamic error) => <Book>[])),
    );
    return results.expand((List<Book> books) => books).toList();
  }

  Future<Book> openBook(Book book) async {
    final source = registry.get(book.sourceId);
    if (source == null) return book;
    try {
      return await source.detail(book);
    } catch (_) {
      return book;
    }
  }

  Future<Book?> importLink(String input) async {
    for (final source in enabledSources.where(
      (ContentSource source) => source.supportsImport,
    )) {
      try {
        final book = await source.importLink(input);
        if (book != null) return book;
      } catch (_) {
        // 换下一个能解析该链接的数据源。
      }
    }
    return null;
  }

  Future<String?> play(Book book, Chapter chapter) async {
    final source = registry.get(book.sourceId);
    if (source == null) {
      throw Exception('数据源 ${book.sourceId} 不可用，请到设置里检查');
    }
    final playable = await source.resolve(book, chapter);
    final existing = library.entryFor(book.id);
    final startAt = existing != null && existing.chapterId == chapter.id
        ? existing.position
        : Duration.zero;
    final played = await player.play(book, chapter, playable, startAt: startAt);
    if (!played && playable.kind == PlayableKind.external) {
      return playable.url;
    }
    return null;
  }

  void toggleFavorite(Book book) => library.toggleFavorite(book);

  @override
  void dispose() {
    settings.removeListener(_onSettingsChanged);
    player.removeListener(_onPlayerChanged);
    player.dispose();
    super.dispose();
  }
}
