import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/app_controller.dart';
import 'package:tingshu_app/services/library_store.dart';
import 'package:tingshu_app/services/settings_store.dart';

Book _book({
  String rawId = 'book-1',
  String title = '测试专辑',
  String author = '原作者',
  String category = '',
}) => Book.create(
  sourceId: 'demo',
  rawId: rawId,
  title: title,
  author: author,
  category: category,
  chapters: const <Chapter>[
    Chapter(id: 'c1', title: '第一集', duration: Duration(minutes: 10)),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefs = await SharedPreferences.getInstance();
  });

  group('补齐设置项', () {
    test('默认值合理', () {
      final SettingsStore settings = SettingsStore(prefs);
      expect(settings.sourceColumns, 1);
      expect(settings.chapterColumns, 1);
      expect(settings.showPlaybackMode, isTrue);
      expect(settings.resumeRewindSeconds, 0);
      expect(settings.customUserAgent, '');
      expect(settings.keepAwakeWhilePlaying, isTrue);
      expect(settings.sleepStopService, isTrue);
      expect(settings.startupPage, 'off');
      expect(settings.aggregateSearch, isTrue);
      expect(settings.exactSearch, isFalse);
      expect(settings.searchHistory, isEmpty);
      expect(settings.lockScreenCover, isTrue);
      expect(settings.forceDefaultCover, isFalse);
      expect(settings.defaultCoverPath, '');
      expect(settings.transcriptFontSize, 'medium');
      expect(settings.transcriptTextScale, 1.0);
      expect(settings.favoriteSort, 'recent');
      expect(settings.favoriteDirectPlay, isFalse);
    });

    test('列数与后退秒数会被夹到有效范围并落盘', () async {
      final SettingsStore settings = SettingsStore(prefs);
      await settings.setSourceColumns(9);
      await settings.setChapterColumns(0);
      await settings.setResumeRewindSeconds(999);
      expect(settings.sourceColumns, 5);
      expect(settings.chapterColumns, 1);
      expect(settings.resumeRewindSeconds, 60);

      final SettingsStore reloaded = SettingsStore(prefs);
      expect(reloaded.sourceColumns, 5);
      expect(reloaded.chapterColumns, 1);
      expect(reloaded.resumeRewindSeconds, 60);
    });

    test('布尔与字符串设置会持久化', () async {
      final SettingsStore settings = SettingsStore(prefs);
      await settings.setShowPlaybackMode(false);
      await settings.setKeepAwakeWhilePlaying(false);
      await settings.setSleepStopService(false);
      await settings.setAggregateSearch(false);
      await settings.setExactSearch(true);
      await settings.setLockScreenCover(false);
      await settings.setForceDefaultCover(true);
      await settings.setDefaultCoverPath('/tmp/cover.png');
      await settings.setStartupPage('favorites');
      await settings.setCustomUserAgent('MyUA/1.0');
      await settings.setTranscriptFontSize('large');
      await settings.setFavoriteSort('progress');
      await settings.setFavoriteDirectPlay(true);

      final SettingsStore reloaded = SettingsStore(prefs);
      expect(reloaded.showPlaybackMode, isFalse);
      expect(reloaded.keepAwakeWhilePlaying, isFalse);
      expect(reloaded.sleepStopService, isFalse);
      expect(reloaded.aggregateSearch, isFalse);
      expect(reloaded.exactSearch, isTrue);
      expect(reloaded.lockScreenCover, isFalse);
      expect(reloaded.forceDefaultCover, isTrue);
      expect(reloaded.defaultCoverPath, '/tmp/cover.png');
      expect(reloaded.startupPage, 'favorites');
      expect(reloaded.customUserAgent, 'MyUA/1.0');
      expect(reloaded.transcriptFontSize, 'large');
      expect(reloaded.transcriptTextScale, 1.25);
      expect(reloaded.favoriteSort, 'progress');
      expect(reloaded.favoriteDirectPlay, isTrue);
    });

    test('非法枚举值退回默认值', () async {
      final SettingsStore settings = SettingsStore(prefs);
      await settings.setStartupPage('whatever');
      await settings.setTranscriptFontSize('huge');
      await settings.setFavoriteSort('unknown');
      expect(settings.startupPage, 'off');
      expect(settings.transcriptFontSize, 'medium');
      expect(settings.favoriteSort, 'recent');
    });

    test('搜索记录去重置顶、截断与删除', () async {
      final SettingsStore settings = SettingsStore(prefs);
      for (int i = 0; i < 25; i++) {
        await settings.addSearchHistory('关键词 $i');
      }
      expect(settings.searchHistory.length, SettingsStore.searchHistoryLimit);
      expect(settings.searchHistory.first, '关键词 24');

      await settings.addSearchHistory('关键词 10');
      expect(settings.searchHistory.first, '关键词 10');
      expect(settings.searchHistory.length, SettingsStore.searchHistoryLimit);
      expect(
        settings.searchHistory.where((String item) => item == '关键词 10').length,
        1,
      );

      await settings.addSearchHistory('   ');
      expect(settings.searchHistory.first, '关键词 10');

      await settings.removeSearchHistory('关键词 10');
      expect(settings.searchHistory.contains('关键词 10'), isFalse);
      final SettingsStore reloaded = SettingsStore(prefs);
      expect(reloaded.searchHistory, settings.searchHistory);

      await settings.clearSearchHistory();
      expect(settings.searchHistory, isEmpty);
      expect(SettingsStore(prefs).searchHistory, isEmpty);
    });
  });

  group('精确搜索', () {
    test('按书名或作者包含关键词过滤，忽略大小写', () {
      final List<Book> books = <Book>[
        _book(rawId: '1', title: '三体全集', author: '刘慈欣'),
        _book(rawId: '2', title: '流浪地球', author: '刘慈欣'),
        _book(rawId: '3', title: 'The Three Body', author: 'Cixin Liu'),
      ];
      expect(
        AppController.filterExactSearch(
          books,
          '三体',
        ).map((Book book) => book.rawId),
        <String>['1'],
      );
      expect(AppController.filterExactSearch(books, '刘慈欣').length, 2);
      expect(
        AppController.filterExactSearch(
          books,
          'three body',
        ).map((Book book) => book.rawId),
        <String>['3'],
      );
      expect(AppController.filterExactSearch(books, '  ').length, 3);
      expect(AppController.filterExactSearch(books, '不存在'), isEmpty);
    });
  });

  group('收藏分类与导入', () {
    test('重命名当前分类会同步未分类与持久化', () {
      final LibraryStore store = LibraryStore(prefs);
      final Book uncategorized = _book(rawId: '1', title: '未分类书');
      final Book scifi = _book(rawId: '2', title: '科幻书', category: '科幻');
      store.toggleFavorite(uncategorized);
      store.toggleFavorite(scifi);

      expect(store.renameFavoriteCategory('未分类', '待整理'), 1);
      expect(store.renameFavoriteCategory('科', '科幻小说'), 0);
      expect(store.renameFavoriteCategory('科幻', '科幻小说'), 1);
      expect(store.renameFavoriteCategory('科幻', ''), 0);

      expect(
        store.favorites
            .firstWhere((Book book) => book.id == uncategorized.id)
            .category,
        '待整理',
      );
      expect(
        store.favorites.firstWhere((Book book) => book.id == scifi.id).category,
        '科幻小说',
      );
      final LibraryStore reloaded = LibraryStore(prefs);
      expect(
        reloaded.favorites
            .firstWhere((Book book) => book.id == scifi.id)
            .category,
        '科幻小说',
      );
    });

    test('导入收藏按 id 去重并返回新增数量', () {
      final LibraryStore store = LibraryStore(prefs);
      final Book existing = _book(rawId: '1', title: '已有');
      store.toggleFavorite(existing);
      final List<Book> incoming = <Book>[
        existing,
        _book(rawId: '2', title: '新书 A'),
        _book(rawId: '3', title: '新书 B'),
      ];
      expect(store.importFavorites(incoming), 2);
      expect(store.favorites.length, 3);
      expect(store.importFavorites(incoming), 0);
      final LibraryStore reloaded = LibraryStore(prefs);
      expect(reloaded.favorites.length, 3);
    });

    test('导出后再解析可以还原收藏的关键字段', () {
      final LibraryStore store = LibraryStore(prefs);
      store.toggleFavorite(_book(rawId: '1', title: '书一', category: '分类A'));
      store.toggleFavorite(_book(rawId: '2', title: '书二', author: '作者乙'));
      final String encoded = Book.encodeList(store.favorites);
      final List<Book> decoded = Book.decodeList(encoded);
      expect(decoded.length, 2);
      expect(decoded.first.title, '书一');
      expect(decoded.first.category, '分类A');
      expect(decoded.last.author, '作者乙');
    });
  });
}
