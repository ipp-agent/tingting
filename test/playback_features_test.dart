import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/app_controller.dart';
import 'package:tingshu_app/services/library_store.dart';
import 'package:tingshu_app/services/player_service.dart';
import 'package:tingshu_app/services/settings_store.dart';
import 'package:tingshu_app/sources/registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('每书播放设置序列化', () {
    test('循环、倍速、音量和片头片尾按 bookId 独立重载', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final SettingsStore store = SettingsStore(prefs);

      await store.setSpeed(1.75);
      expect(store.speedFor('book-a'), 1.75);
      await store.setBookSpeed('book-a', 4);
      await store.setBookVolume('book-a', -1);
      await store.setBookSkip('book-a', introSeconds: -5, outroSeconds: 90);
      await store.setPlaybackMode('book-a', PlaybackMode.single);

      await store.setBookSpeed('book-b', 0.1);
      await store.setBookVolume('book-b', 8);
      await store.setBookSkip('book-b', introSeconds: 30);
      await store.setPlaybackMode('book-b', PlaybackMode.list);
      await store.setSpeed(2.0);

      final SettingsStore restored = SettingsStore(prefs);
      expect(restored.speedFor('book-a'), 3.0);
      expect(restored.volumeFor('book-a'), 0.0);
      expect(restored.skipIntroFor('book-a'), 0);
      expect(restored.skipOutroFor('book-a'), 90);
      expect(restored.playbackModeFor('book-a'), PlaybackMode.single);

      expect(restored.speedFor('book-b'), 0.5);
      expect(restored.volumeFor('book-b'), 5.0);
      expect(restored.skipIntroFor('book-b'), 30);
      expect(restored.skipOutroFor('book-b'), 0);
      expect(restored.playbackModeFor('book-b'), PlaybackMode.list);

      // 没有独立配置的新书跟随当前全局倍速，旧书不被全局修改覆盖。
      expect(restored.speedFor('new-book'), 2.0);
      expect(restored.volumeFor('new-book'), 1.0);
      expect(restored.playbackModeFor('new-book'), PlaybackMode.sequential);
    });

    test('修改全局倍速不会覆盖正在播放书的独立倍速', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final SettingsStore settings = SettingsStore(prefs);
      final PlayerService player = PlayerService();
      final AppController app = AppController.preview(
        settings: settings,
        library: LibraryStore(prefs),
        player: player,
        registry: SourceRegistry(),
      );
      addTearDown(app.dispose);

      final Book book = Book.create(
        sourceId: 'test',
        rawId: 'book',
        title: '测试书',
        chapters: const <Chapter>[Chapter(id: 'c1', title: '第一集')],
      );
      player.loadPreviewState(book: book, chapter: book.chapters.single);
      await player.setSpeed(1.5);
      await settings.setSpeed(2.5);

      expect(settings.speed, 2.5);
      expect(player.speed, 1.5);
      expect(settings.speedFor(book.id), 2.5);
      await app.setBookSpeed(book.id, 1.25);
      expect(player.speed, 1.25);
      expect(settings.speedFor(book.id), 1.25);
      expect(settings.speed, 2.5);
    });
  });

  group('循环决策', () {
    test('顺序播放到末尾停止，并兼容自动连播开关', () {
      expect(
        nextChapterIndex(
          currentIndex: 0,
          chapterCount: 3,
          mode: PlaybackMode.sequential,
        ),
        1,
      );
      expect(
        nextChapterIndex(
          currentIndex: 2,
          chapterCount: 3,
          mode: PlaybackMode.sequential,
        ),
        isNull,
      );
      expect(
        nextChapterIndex(
          currentIndex: 0,
          chapterCount: 3,
          mode: PlaybackMode.sequential,
          autoPlayNext: false,
        ),
        isNull,
      );
    });

    test('关闭自动连播后所有模式都在本集结束停止', () {
      for (final PlaybackMode mode in PlaybackMode.values) {
        expect(
          nextChapterIndex(
            currentIndex: 1,
            chapterCount: 3,
            mode: mode,
            autoPlayNext: false,
          ),
          isNull,
        );
      }
    });

    test('单曲重播当前集，列表末尾回到第一集', () {
      expect(
        nextChapterIndex(
          currentIndex: 2,
          chapterCount: 3,
          mode: PlaybackMode.single,
        ),
        2,
      );
      expect(
        nextChapterIndex(
          currentIndex: 2,
          chapterCount: 3,
          mode: PlaybackMode.list,
        ),
        0,
      );
      expect(
        nextChapterIndex(
          currentIndex: 0,
          chapterCount: 3,
          mode: PlaybackMode.list,
        ),
        1,
      );
    });

    test('无效章节不会触发连播', () {
      expect(
        nextChapterIndex(
          currentIndex: -1,
          chapterCount: 3,
          mode: PlaybackMode.list,
        ),
        isNull,
      );
      expect(
        nextChapterIndex(
          currentIndex: 0,
          chapterCount: 0,
          mode: PlaybackMode.single,
        ),
        isNull,
      );
    });
  });

  group('播放与预缓存配置', () {
    test('延迟默认 120 秒，限制在 0–600 秒并持久化', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final SettingsStore store = SettingsStore(prefs);
      expect(store.autoCacheDelaySeconds, 120);

      await store.setAutoCacheDelaySeconds(-1);
      expect(store.autoCacheDelaySeconds, 0);
      await store.setAutoCacheDelaySeconds(601);
      expect(store.autoCacheDelaySeconds, 600);
      await store.setAutoCacheDelaySeconds(45);
      expect(SettingsStore(prefs).autoCacheDelaySeconds, 45);
    });

    test('全局步长和跳过静音配置可重载', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final SettingsStore store = SettingsStore(prefs);

      await store.setSeekStepSeconds(1);
      expect(store.seekStepSeconds, 5);
      await store.setSeekStepSeconds(180);
      expect(store.seekStepSeconds, 120);
      await store.setSeekStepSeconds(30);
      await store.setSkipSilence(true);

      final SettingsStore restored = SettingsStore(prefs);
      expect(restored.seekStepSeconds, 30);
      expect(restored.skipSilence, isTrue);
    });
  });
}
