import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tingshu_app/demo/demo_data.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/app_controller.dart';
import 'package:tingshu_app/ui/app_scope.dart';
import 'package:tingshu_app/ui/book_detail_page.dart';
import 'package:tingshu_app/ui/favorites_page.dart';
import 'package:tingshu_app/ui/history_page.dart';
import 'package:tingshu_app/ui/home_page.dart';
import 'package:tingshu_app/ui/player_page.dart';
import 'package:tingshu_app/ui/search_page.dart';
import 'package:tingshu_app/ui/custom_sources_page.dart';
import 'package:tingshu_app/ui/settings_page.dart';
import 'package:tingshu_app/ui/source_browse_page.dart';
import 'package:tingshu_app/sources/dynamic/source_rule.dart';
import 'package:tingshu_app/ui/theme.dart';

/// 设计走查用的截图测试。
///
/// 用离线示例数据把每个界面渲染成 PNG，用来对比 Material 3 改造前后的效果：
/// `flutter test test/design_preview_test.dart --update-goldens`
///
/// 中文字体不在仓库里（体积太大），按下面的顺序找一个可用的：
/// 1. `--dart-define=PREVIEW_FONT_DIR=/path/to/fonts`
/// 2. 环境变量 `PREVIEW_FONT_DIR`
/// 3. 仓库内的 `assets/preview_fonts`
/// 找不到时退回测试字体，`_fontsLoaded` 为 false，逐像素比对自动跳过（CI 上就是这种情况）。
const String _fontDir = String.fromEnvironment('PREVIEW_FONT_DIR');

const Size _screen = Size(390, 844);

Future<void> _loadFont(String family, String path) async {
  final File file = File(path);
  if (!file.existsSync()) return;
  final FontLoader loader = FontLoader(family);
  loader.addFont(
    Future<ByteData>.value(ByteData.sublistView(file.readAsBytesSync())),
  );
  await loader.load();
}

bool _fontsLoaded = false;

Future<void> _loadPreviewFonts() async {
  final String envDir = Platform.environment['PREVIEW_FONT_DIR'] ?? '';
  final List<String> candidates = <String>[
    if (_fontDir.isNotEmpty) _fontDir,
    if (envDir.isNotEmpty) envDir,
    'assets/preview_fonts',
  ];
  for (final String dir in candidates) {
    final File regular = File('$dir/NotoSansSC-Regular.otf');
    final File bold = File('$dir/NotoSansSC-Bold.otf');
    if (!regular.existsSync()) continue;
    await _loadFont('NotoSC', regular.path);
    if (bold.existsSync()) await _loadFont('NotoSC', bold.path);
    _fontsLoaded = true;
    break;
  }
  final String flutterRoot =
      Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter';
  await _loadFont(
    'MaterialIcons',
    '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
}

ThemeData _previewTheme(bool dark) => dark
    ? AppTheme.dark(fontFamily: 'NotoSC')
    : AppTheme.light(fontFamily: 'NotoSC');

Future<AppController> _controller({bool playback = true}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final AppController controller = await createDemoController();
  if (playback) loadDemoPlayback(controller);
  return controller;
}

Future<void> _pumpScreen(
  WidgetTester tester,
  AppController controller,
  Widget home, {
  bool dark = false,
  Size size = _screen,
  EdgeInsets safeArea = const EdgeInsets.only(top: 47, bottom: 34),
  bool settle = true,
}) async {
  tester.view.physicalSize = Size(size.width * 2, size.height * 2);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    AppScope(
      controller: controller,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: _previewTheme(false),
        darkTheme: _previewTheme(true),
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        home: Builder(
          builder: (BuildContext context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(padding: safeArea, viewPadding: safeArea),
            child: home,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  // 黑胶外观一直在转，等不到静止帧。
  if (settle) await tester.pumpAndSettle();
}

/// 收藏 / 历史是嵌在 HomePage 里的 Tab 内容，单独截图时补一层 Scaffold。
class _TabHost extends StatelessWidget {
  const _TabHost({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(body: child);
}

Book _demoBook(int index) {
  final DemoSource source = demoSources().first as DemoSource;
  return source.books[index];
}

/// 比对 golden。
///
/// 没有中文字体时（例如 CI 上），字体回退会改变断行与像素，逐像素比对没有意义，
/// 这里直接跳过比对——上面的 pump 已经能暴露溢出、断言失败等问题。
Future<void> _expectScreen(WidgetTester tester, String file) async {
  if (!_fontsLoaded) return;
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('../screenshots/$file'),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(_loadPreviewFonts);

  testWidgets('书源 · 亮色', (WidgetTester tester) async {
    final AppController controller = await _controller();
    await _pumpScreen(tester, controller, const HomePage());
    await _expectScreen(tester, '01-sources-light.png');
  });

  testWidgets('书源 · 暗色', (WidgetTester tester) async {
    final AppController controller = await _controller();
    await _pumpScreen(tester, controller, const HomePage(), dark: true);
    await _expectScreen(tester, '02-sources-dark.png');
  });

  testWidgets('导入链接弹窗', (WidgetTester tester) async {
    final AppController controller = await _controller();
    await _pumpScreen(tester, controller, const HomePage());
    await tester.tap(find.byIcon(Icons.add_link_rounded).first);
    await tester.pumpAndSettle();
    await _expectScreen(tester, '03-import-dialog.png');
  });

  testWidgets('搜索页 · 空态', (WidgetTester tester) async {
    final AppController controller = await _controller();
    await _pumpScreen(tester, controller, const SearchPage());
    await _expectScreen(tester, '04-search-idle.png');
  });

  testWidgets('搜索页 · 结果', (WidgetTester tester) async {
    final AppController controller = await _controller();
    await _pumpScreen(tester, controller, const SearchPage());
    await tester.enterText(find.byType(TextField), '三体');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_forward_rounded));
    await tester.pumpAndSettle();
    await _expectScreen(tester, '05-search-results.png');
  });

  testWidgets('书源内容 · 模块导航', (WidgetTester tester) async {
    final AppController controller = await _controller();
    await _pumpScreen(
      tester,
      controller,
      const SourceBrowsePage(sourceId: 'demo-ximalaya'),
    );
    await _expectScreen(tester, '06-source-browse.png');
  });

  testWidgets('电台直播', (WidgetTester tester) async {
    final AppController controller = await _controller();
    await _pumpScreen(
      tester,
      controller,
      const SourceBrowsePage(sourceId: 'demo-radio'),
    );
    await _expectScreen(tester, '13-radio.png');
  });

  testWidgets('收藏', (WidgetTester tester) async {
    final AppController controller = await _controller();
    await _pumpScreen(
      tester,
      controller,
      const _TabHost(child: FavoritesPage()),
    );
    await _expectScreen(tester, '07-favorites.png');
  });

  testWidgets('历史', (WidgetTester tester) async {
    final AppController controller = await _controller();
    await _pumpScreen(tester, controller, const _TabHost(child: HistoryPage()));
    await _expectScreen(tester, '08-history.png');
  });

  testWidgets('书籍详情', (WidgetTester tester) async {
    final AppController controller = await _controller();
    await _pumpScreen(tester, controller, BookDetailPage(book: _demoBook(0)));
    await _expectScreen(tester, '09-detail-light.png');
  });

  testWidgets('播放器 · 亮色', (WidgetTester tester) async {
    final AppController controller = await _controller();
    await _pumpScreen(tester, controller, const PlayerPage());
    await _expectScreen(tester, '10-player-light.png');
  });

  testWidgets('播放器 · 暗色', (WidgetTester tester) async {
    final AppController controller = await _controller();
    await _pumpScreen(tester, controller, const PlayerPage(), dark: true);
    await _expectScreen(tester, '11-player-dark.png');
  });

  testWidgets('播放器 · 直播', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final AppController controller = await createDemoController();
    loadDemoRadioPlayback(controller);
    addTearDown(controller.dispose);
    await _pumpScreen(tester, controller, const PlayerPage());
    await _expectScreen(tester, '14-player-live.png');
  });

  testWidgets('自定义书源', (WidgetTester tester) async {
    final AppController controller = await _controller();
    await controller.saveCustomSource(SourceRule.tryParse(kSampleSource)!);
    await _pumpScreen(tester, controller, const CustomSourcesPage());
    await _expectScreen(tester, '15-custom-sources.png');
  });

  testWidgets('设置页', (WidgetTester tester) async {
    final AppController controller = await _controller();
    await _pumpScreen(tester, controller, const SettingsPage());
    await _expectScreen(tester, '12-settings-light.png');
  });

  /// 一屏放得下：封面按剩余高度算，三档屏幕上的常用外观都不该需要滚动。
  testWidgets('播放页在三档屏幕上不用滚动', (WidgetTester tester) async {
    const List<({Size size, EdgeInsets safeArea})>
    screens = <({Size size, EdgeInsets safeArea})>[
      (size: Size(360, 640), safeArea: EdgeInsets.only(top: 24, bottom: 16)),
      (size: Size(390, 844), safeArea: EdgeInsets.only(top: 47, bottom: 34)),
      (size: Size(320, 568), safeArea: EdgeInsets.only(top: 20)),
    ];
    for (final ({Size size, EdgeInsets safeArea}) screen in screens) {
      for (final String appearance in <String>[
        'classic',
        'immersive',
        'vinyl',
        'minimal',
      ]) {
        final AppController controller = await _controller();
        await controller.setPlayerAppearance(appearance);
        await _pumpScreen(
          tester,
          controller,
          const PlayerPage(),
          size: screen.size,
          safeArea: screen.safeArea,
          settle: appearance != 'vinyl',
        );
        final String label =
            '$appearance ${screen.size.width}×'
            '${screen.size.height}';
        expect(tester.takeException(), isNull, reason: label);
        final ScrollableState scrollable = tester.state<ScrollableState>(
          find.descendant(
            of: find.byType(SingleChildScrollView),
            matching: find.byType(Scrollable),
          ),
        );
        final ScrollPosition position = scrollable.position;
        expect(position.maxScrollExtent, 0, reason: label);
        controller.dispose();
      }
    }
  });

  /// 直播没有进度条和缓存，同样要一屏放得下。
  testWidgets('直播页在三档屏幕上不用滚动', (WidgetTester tester) async {
    const List<({Size size, EdgeInsets safeArea})>
    screens = <({Size size, EdgeInsets safeArea})>[
      (size: Size(360, 640), safeArea: EdgeInsets.only(top: 24, bottom: 16)),
      (size: Size(390, 844), safeArea: EdgeInsets.only(top: 47, bottom: 34)),
      (size: Size(320, 568), safeArea: EdgeInsets.only(top: 20)),
    ];
    for (final ({Size size, EdgeInsets safeArea}) screen in screens) {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final AppController controller = await createDemoController();
      loadDemoRadioPlayback(controller);
      await _pumpScreen(
        tester,
        controller,
        const PlayerPage(),
        size: screen.size,
        safeArea: screen.safeArea,
      );
      final String label =
          'live ${screen.size.width}×'
          '${screen.size.height}';
      expect(tester.takeException(), isNull, reason: label);
      expect(find.text('直播中 · 不支持拖动进度'), findsOneWidget, reason: label);
      final ScrollableState scrollable = tester.state<ScrollableState>(
        find.descendant(
          of: find.byType(SingleChildScrollView),
          matching: find.byType(Scrollable),
        ),
      );
      expect(scrollable.position.maxScrollExtent, 0, reason: label);
      controller.dispose();
    }
  });
}
