import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tingshu_app/demo/demo_data.dart';
import 'package:tingshu_app/services/app_controller.dart';
import 'package:tingshu_app/ui/app_scope.dart';
import 'package:tingshu_app/ui/home_page.dart';
import 'package:tingshu_app/ui/player_page.dart';
import 'package:tingshu_app/ui/source_browse_page.dart';
import 'package:tingshu_app/ui/theme.dart';

/// 导航结构的回归用例：首页是书源列表，点某个书源后二级导航换成它的模块。
void main() {
  Future<AppController> controller() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final AppController app = await createDemoController();
    addTearDown(app.dispose);
    return app;
  }

  Future<void> pumpApp(WidgetTester tester, AppController app) async {
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      AppScope(
        controller: app,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          home: const HomePage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('底部只有书源 / 收藏 / 历史三格', (WidgetTester tester) async {
    final AppController app = await controller();
    await pumpApp(tester, app);

    expect(find.text('书源'), findsWidgets);
    expect(find.text('收藏'), findsWidgets);
    expect(find.text('历史'), findsWidgets);
    // 本地音频是书源的一种，不应再单独占一个入口。
    expect(find.text('本地书库'), findsNothing);
  });

  testWidgets('点开书源后二级导航换成该源的模块', (WidgetTester tester) async {
    final AppController app = await controller();
    await pumpApp(tester, app);

    expect(find.text('喜马拉雅'), findsOneWidget);
    await tester.tap(find.text('喜马拉雅'));
    await tester.pumpAndSettle();

    // 喜马拉雅这个源自己声明的模块
    expect(find.text('悬疑'), findsOneWidget);
    expect(find.text('有声小说'), findsOneWidget);
    // 别的源的模块不应该混进来
    expect(find.text('广播剧'), findsNothing);
  });

  testWidgets('抽屉里能进源管理与设置', (WidgetTester tester) async {
    final AppController app = await controller();
    await pumpApp(tester, app);

    await tester.tap(find.byIcon(Icons.menu_rounded).first);
    await tester.pumpAndSettle();
    expect(find.text('源管理'), findsOneWidget);

    await tester.tap(find.text('源管理'));
    await tester.pumpAndSettle();
    // 设置页变长后，书源管理在下面，需要滚动到可见。
    await tester.scrollUntilVisible(
      find.text('书源管理'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('书源管理'), findsOneWidget);
  });

  testWidgets('只有链接的源也有模块导航', (WidgetTester tester) async {
    final AppController app = await controller();
    await pumpApp(tester, app);
    await tester.pumpWidget(
      AppScope(
        controller: app,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const SourceBrowsePage(sourceId: 'demo-xyz'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('导入链接'), findsOneWidget);
    expect(find.text('最近收听'), findsOneWidget);
  });

  testWidgets('播放页能打开待播放列表', (WidgetTester tester) async {
    final AppController app = await controller();
    loadDemoPlayback(app);
    await pumpApp(tester, app);
    await tester.pumpWidget(
      AppScope(
        controller: app,
        child: MaterialApp(theme: AppTheme.light(), home: const PlayerPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.queue_music_rounded));
    await tester.pumpAndSettle();
    expect(find.text('待播放列表'), findsOneWidget);
    expect(find.text('自动连播下一集'), findsOneWidget);
  });
}
