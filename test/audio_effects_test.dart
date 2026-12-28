import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/player_service.dart';
import 'package:tingshu_app/services/settings_store.dart';
import 'package:tingshu_app/ui/player_page.dart';

Book _book() => Book.create(
  sourceId: 'test',
  rawId: 'effects',
  title: '音效测试书',
  chapters: const <Chapter>[
    Chapter(id: 'c1', title: '第一集', duration: Duration(minutes: 10)),
    Chapter(id: 'c2', title: '第二集', duration: Duration(minutes: 12)),
    Chapter(id: 'c3', title: '第三集', duration: Duration(minutes: 8)),
  ],
);

Widget _playerView({String appearance = 'classic', bool playing = false}) {
  final Book book = _book();
  return MaterialApp(
    home: MediaQuery(
      data: const MediaQueryData(textScaler: TextScaler.linear(1.35)),
      child: Scaffold(
        body: PlayerView(
          book: book,
          chapter: book.chapters[1],
          sourceName: '测试源',
          position: const Duration(minutes: 2),
          duration: const Duration(minutes: 12),
          playing: playing,
          speed: 1,
          appearance: appearance,
          audioEffect: 'voice',
          audioEffectsSupported: false,
          audioEffectStatusText: '当前平台不支持 Android 音效，已使用原声',
          notificationLayout: 'audiobook',
          onBack: () {},
          onSeek: (_) {},
          onRewind: () {},
          onFastForward: () {},
          onPlayPause: () {},
          onPrevious: () {},
          onNext: () {},
          onQueue: () {},
          onAppearance: (_) {},
          onAudioEffect: (_) {},
          onNotificationLayout: (_) {},
          onSeekStepChanged: (_) {},
          onSkipOffsets: (int intro, int outro) {},
          onSkipSilence: (_) {},
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('音效与播放器设置', () {
    test('音效、五种外观和通知布局可持久化', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final SettingsStore store = SettingsStore(prefs);
      expect(store.audioEffect, 'standard');
      expect(store.playerAppearance, 'classic');
      expect(store.notificationLayout, 'default');

      await store.setAudioEffect('night');
      await store.setPlayerAppearance('vinyl');
      await store.setNotificationLayout('audiobook');

      final SettingsStore restored = SettingsStore(prefs);
      expect(restored.audioEffect, 'night');
      expect(restored.playerAppearance, 'vinyl');
      expect(restored.notificationLayout, 'audiobook');

      for (final String appearance in SettingsStore.playerAppearances) {
        await store.setPlayerAppearance(appearance);
        expect(SettingsStore(prefs).playerAppearance, appearance);
      }
    });

    test('非法持久化值和设置值安全回退', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'audio_effect': 'unknown',
        'player_appearance': 'unknown',
        'notification_layout': 'unknown',
      });
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final SettingsStore store = SettingsStore(prefs);
      expect(store.audioEffect, 'standard');
      expect(store.playerAppearance, 'classic');
      expect(store.notificationLayout, 'default');

      await store.setAudioEffect('invalid');
      await store.setPlayerAppearance('invalid');
      await store.setNotificationLayout('invalid');
      expect(store.audioEffect, 'standard');
      expect(store.playerAppearance, 'classic');
      expect(store.notificationLayout, 'default');
    });
  });

  group('音效预设参数', () {
    test('包含五种预设，各频段与响度处于保守范围', () {
      expect(
        AudioEffectPreset.values.map((AudioEffectPreset item) => item.id),
        <String>['standard', 'voice', 'bass', 'treble', 'night'],
      );
      expect(AudioEffectPreset.standard.usesEqualizer, isFalse);
      expect(AudioEffectPreset.standard.usesLoudnessEnhancer, isFalse);
      for (final AudioEffectPreset preset in AudioEffectPreset.values) {
        expect(preset.gainsDb, hasLength(5));
        expect(preset.gainsDb, everyElement(inInclusiveRange(-6, 6)));
        expect(preset.loudnessGainDb, inInclusiveRange(0, 3));
      }
      expect(AudioEffectPreset.voice.gainsDb[2], 3.5);
      expect(AudioEffectPreset.bass.gainsDb[0], 5);
      expect(AudioEffectPreset.treble.gainsDb[4], 4);
      expect(AudioEffectPreset.night.loudnessGainDb, 1.5);
      expect(audioEffectPresetFor('missing'), AudioEffectPreset.standard);
    });

    test('按实际中心频率在对数轴插值并处理边界', () {
      const AudioEffectPreset preset = AudioEffectPreset.bass;
      expect(audioEffectGainAt(preset, 30), 5);
      expect(audioEffectGainAt(preset, 60), 5);
      expect(audioEffectGainAt(preset, 230), 3);
      expect(audioEffectGainAt(preset, 14000), -1);
      expect(audioEffectGainAt(preset, 20000), -1);
      expect(
        audioEffectGainAt(preset, math.sqrt(60 * 230)),
        closeTo(4, 0.000001),
      );
      expect(audioEffectGainAt(AudioEffectPreset.standard, 1200), 0);
    });
  });

  group('通知语义与 MediaItem', () {
    test('default/chapter 使用章节，audiobook 使用相对 seek', () {
      final NotificationSemantics chapters = notificationSemanticsFor(
        layout: 'chapter',
        live: false,
        hasPreviousChapter: true,
        hasNextChapter: false,
        seekStepSeconds: 20,
      );
      expect(chapters.previousAction, 'previousChapter');
      expect(chapters.nextAction, 'nextChapter');
      expect(chapters.previousEnabled, isTrue);
      expect(chapters.nextEnabled, isFalse);
      expect(chapters.seekEnabled, isTrue);

      final NotificationSemantics audiobook = notificationSemanticsFor(
        layout: 'audiobook',
        live: false,
        hasPreviousChapter: false,
        hasNextChapter: false,
        seekStepSeconds: 30,
      );
      expect(audiobook.previousAction, 'rewind');
      expect(audiobook.nextAction, 'fastForward');
      expect(audiobook.previousEnabled, isTrue);
      expect(audiobook.nextEnabled, isTrue);
      expect(audiobook.previousChapterEnabled, isFalse);
      expect(audiobook.nextChapterEnabled, isFalse);
    });

    test('直播关闭 seek/章节操作，未知布局回退且步长夹取', () {
      final NotificationSemantics live = notificationSemanticsFor(
        layout: 'audiobook',
        live: true,
        hasPreviousChapter: true,
        hasNextChapter: true,
        seekStepSeconds: 500,
      );
      expect(live.layout, 'audiobook');
      expect(live.seekEnabled, isFalse);
      expect(live.previousEnabled, isFalse);
      expect(live.nextEnabled, isFalse);
      expect(live.previousChapterEnabled, isFalse);
      expect(live.nextChapterEnabled, isFalse);
      expect(live.seekStepSeconds, 120);
      expect(
        notificationSemanticsFor(
          layout: 'unknown',
          live: false,
          hasPreviousChapter: false,
          hasNextChapter: true,
          seekStepSeconds: 1,
        ).layout,
        'default',
      );
    });

    test('当前媒体元数据暴露布局、动作和步长', () async {
      final PlayerService player = PlayerService(
        initialAudioEffect: 'night',
        initialNotificationLayout: 'audiobook',
        initialNotificationSeekStepSeconds: 30,
      );
      addTearDown(player.dispose);
      final Book book = _book();
      player.loadPreviewState(book: book, chapter: book.chapters[1]);

      Map<String, dynamic> extras = player.currentMediaItem!.extras!;
      expect(extras['notificationLayout'], 'audiobook');
      expect(extras['notificationPreviousAction'], 'rewind');
      expect(extras['notificationNextAction'], 'fastForward');
      expect(extras['notificationSeekStepSeconds'], 30);
      expect(extras['notificationPreviousChapterEnabled'], isTrue);
      expect(extras['notificationNextChapterEnabled'], isTrue);

      player.setNotificationLayout('chapter', seekStepSeconds: 45);
      extras = player.currentMediaItem!.extras!;
      expect(extras['notificationLayout'], 'chapter');
      expect(extras['notificationPreviousAction'], 'previousChapter');
      expect(extras['notificationNextAction'], 'nextChapter');
      expect(extras['notificationSeekStepSeconds'], 45);

      await player.setAudioEffect('treble');
      expect(player.audioEffect, 'treble');
      if (!player.audioEffectsSupported) {
        expect(player.audioEffectStatus, AudioEffectStatus.unsupported);
        expect(player.audioEffectStatusText, contains('原声'));
      }
    });
  });

  group('播放器外观', () {
    testWidgets('五种布局在小屏与大字体下保留核心控制', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(640, 1280);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final String appearance in SettingsStore.playerAppearances) {
        await tester.pumpWidget(_playerView(appearance: appearance));
        await tester.pump();
        expect(find.byIcon(Icons.skip_previous_rounded), findsOneWidget);
        expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
        expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
        expect(find.byIcon(Icons.palette_outlined), findsOneWidget);
        // 音效等低频设置收进了「更多」弹层，主屏只留最常用的快捷按钮。
        expect(find.text('更多'), findsOneWidget);
        if (appearance == 'transcript') {
          expect(find.text('从文稿页导入字幕后显示'), findsOneWidget);
        }
        expect(tester.takeException(), isNull, reason: appearance);
      }
    });

    testWidgets('更多弹层收纳音效、步长、片头片尾、通知和定时', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(780, 1688);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_playerView());
      await tester.pump();
      await tester.ensureVisible(find.text('更多'));
      await tester.tap(find.text('更多'));
      await tester.pumpAndSettle();

      expect(find.text('音效 · 人声'), findsOneWidget);
      for (final String text in <String>[
        '播放',
        '声音',
        '其他',
        '快进快退步长',
        '片头片尾',
        '跳过静音',
        '通知栏布局',
        '定时关闭',
      ]) {
        expect(find.text(text), findsWidgets, reason: text);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('黑胶由播放状态驱动，暂停保持角度', (WidgetTester tester) async {
      await tester.pumpWidget(_playerView(appearance: 'vinyl', playing: true));
      await tester.pump();
      RotationTransition rotation = tester.widget<RotationTransition>(
        find.byKey(const ValueKey<String>('vinyl-disc-rotation')),
      );
      expect(rotation.turns.value, 0);
      await tester.pump(const Duration(milliseconds: 500));
      rotation = tester.widget<RotationTransition>(
        find.byKey(const ValueKey<String>('vinyl-disc-rotation')),
      );
      final double rotating = rotation.turns.value;
      expect(rotating, greaterThan(0));

      await tester.pumpWidget(_playerView(appearance: 'vinyl'));
      await tester.pump();
      rotation = tester.widget<RotationTransition>(
        find.byKey(const ValueKey<String>('vinyl-disc-rotation')),
      );
      final double paused = rotation.turns.value;
      expect(paused, closeTo(rotating, 0.000001));
      await tester.pump(const Duration(milliseconds: 500));
      expect(rotation.turns.value, closeTo(paused, 0.000001));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
