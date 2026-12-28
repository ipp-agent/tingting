import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tingshu_app/app.dart';
import 'package:tingshu_app/demo/demo_data.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/app_controller.dart';
import 'package:tingshu_app/services/library_store.dart';
import 'package:tingshu_app/services/player_service.dart';
import 'package:tingshu_app/services/settings_store.dart';
import 'package:tingshu_app/sources/registry.dart';
import 'package:tingshu_app/sources/source.dart';
import 'package:tingshu_app/ui/app_scope.dart';
import 'package:tingshu_app/ui/home_page.dart';
import 'package:tingshu_app/ui/player_page.dart';
import 'package:tingshu_app/ui/source_browse_page.dart';
import 'package:tingshu_app/ui/theme.dart';

/// 目录永远失败的书源：用来验证「加载失败」空态和快捷取消订阅。
class _BrokenSource extends ContentSource {
  _BrokenSource({this.id = 'nianyin', this.name = '念音网'});

  @override
  final String id;

  @override
  final String name;

  @override
  String get description => '故意加载失败的书源。';

  @override
  bool get supportsSearch => false;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => const <String>['武侠玄幻', '恐怖灵异'];

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    throw Exception('模拟站点不可达');
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) =>
      throw UnimplementedError();
}

/// 可记录目录参数的两级分类假源。
class _GroupedSource extends ContentSource {
  _GroupedSource({this.id = 'groups', this.needsLogin = false});

  @override
  final String id;

  @override
  final bool needsLogin;

  final List<String> catalogCategories = <String>[];

  @override
  String get name => '分组源';

  @override
  String get description => '用于验证通用两级目录。';

  @override
  bool get supportsSearch => false;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  String get loginUrl => needsLogin ? 'https://example.com/login' : '';

  @override
  Future<List<SourceCategoryGroup>> categoryGroups() async =>
      const <SourceCategoryGroup>[
        SourceCategoryGroup(
          title: '推荐',
          tabs: <SourceCategoryTab>[
            SourceCategoryTab(title: '有声小说', value: 'search:有声小说'),
            SourceCategoryTab(title: '广播剧', value: 'search:广播剧'),
          ],
        ),
        SourceCategoryGroup(
          title: '我的',
          tabs: <SourceCategoryTab>[
            SourceCategoryTab(title: '收藏夹', value: 'account:favorites'),
            SourceCategoryTab(title: '订阅合集', value: 'account:collections'),
          ],
        ),
      ];

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    catalogCategories.add(category);
    return <Book>[];
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) =>
      throw UnimplementedError();
}

/// 首页上一页的占位页：取消订阅后应该回到这里。
class _HostPage extends StatelessWidget {
  const _HostPage({required this.sourceId});

  final String sourceId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (BuildContext context) =>
                  SourceBrowsePage(sourceId: sourceId),
            ),
          ),
          child: const Text('书源列表'),
        ),
      ),
    );
  }
}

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
    expect(find.text('源仓库'), findsOneWidget);

    await tester.tap(find.text('源仓库'));
    await tester.pumpAndSettle();
    expect(find.text('源仓库'), findsOneWidget);
    // 演示控制器已把全部演示源标记为已添加，这里应看到「移除」。
    expect(find.text('移除'), findsWidgets);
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

  testWidgets('LoginGate 位于 MaterialApp 的 Navigator 内', (
    WidgetTester tester,
  ) async {
    final AppController app = await controller();
    await tester.pumpWidget(TingshuApp(controller: app));
    await tester.pumpAndSettle();

    final BuildContext gateContext = tester.element(find.byType(LoginGate));
    expect(Navigator.maybeOf(gateContext), isNotNull);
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

  group('书源页的快捷取消订阅', () {
    /// 只装一个「永远失败」的书源，并把它标记为已添加。
    Future<AppController> brokenController({ContentSource? source}) async {
      final ContentSource target = source ?? _BrokenSource();
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final SettingsStore settings = SettingsStore(prefs);
      await settings.setSourceEnabled(target.id, true);
      final SourceRegistry registry = SourceRegistry(
        sources: <ContentSource>[target],
      );
      registry.configure(settings.context);
      final AppController app = AppController.preview(
        settings: settings,
        library: LibraryStore(prefs),
        player: PlayerService(),
        registry: registry,
      );
      addTearDown(app.dispose);
      return app;
    }

    Future<void> pumpBrowse(
      WidgetTester tester,
      AppController app, {
      String sourceId = 'nianyin',
    }) async {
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
            home: _HostPage(sourceId: sourceId),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('书源列表'));
      await tester.pumpAndSettle();
    }

    testWidgets('两级目录显示频道和筛选，切换后传递正确分类值', (WidgetTester tester) async {
      final _GroupedSource source = _GroupedSource();
      final AppController app = await brokenController(source: source);
      await pumpBrowse(tester, app, sourceId: source.id);

      expect(find.text('推荐'), findsOneWidget);
      expect(find.text('我的'), findsOneWidget);
      expect(find.text('有声小说'), findsOneWidget);
      expect(find.text('广播剧'), findsOneWidget);
      expect(find.byType(ChoiceChip), findsNWidgets(2));
      expect(source.catalogCategories, <String>['search:有声小说']);

      await tester.tap(find.text('广播剧'));
      await tester.pumpAndSettle();
      expect(source.catalogCategories.last, 'search:广播剧');

      await tester.tap(find.text('我的'));
      await tester.pumpAndSettle();
      expect(find.text('收藏夹'), findsOneWidget);
      expect(source.catalogCategories.last, 'account:favorites');

      await tester.tap(find.text('订阅合集'));
      await tester.pumpAndSettle();
      expect(source.catalogCategories.last, 'account:collections');
    });

    test('主动 openLogin 会设置 loginRequest，取消后清空', () async {
      final _GroupedSource source = _GroupedSource(
        id: 'account',
        needsLogin: true,
      );
      final AppController app = await brokenController(source: source);

      final Future<void> pending = app.openLogin(source.id);
      expect(app.loginRequest.value?.sourceId, 'account');
      expect(app.loginRequest.value?.url, 'https://example.com/login');
      app.cancelLogin();
      await pending;
      expect(app.loginRequest.value, isNull);
    });

    testWidgets('书源页登录按钮使用当前三方源 id', (WidgetTester tester) async {
      final _GroupedSource source = _GroupedSource(
        id: 'shun_bilibili',
        needsLogin: true,
      );
      final AppController app = await brokenController(source: source);
      await pumpBrowse(tester, app, sourceId: source.id);

      await tester.tap(find.byIcon(Icons.login_rounded));
      await tester.pump();
      expect(app.loginRequest.value?.sourceId, 'shun_bilibili');
      app.cancelLogin();
      await tester.pumpAndSettle();
    });

    testWidgets('AppBar 溢出菜单里有取消订阅与在源仓库中管理', (WidgetTester tester) async {
      final AppController app = await brokenController();
      await pumpBrowse(tester, app);

      await tester.tap(find.byIcon(Icons.more_vert_rounded));
      await tester.pumpAndSettle();

      // 失败空态里也有「取消订阅」，这里只看菜单里的那一项。
      final Finder menu = find.byType(PopupMenuItem<String>);
      expect(
        find.descendant(of: menu, matching: find.text('取消订阅')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: menu, matching: find.text('在源仓库中管理')),
        findsOneWidget,
      );
    });

    testWidgets('确认取消订阅后停用书源并回到上一页', (WidgetTester tester) async {
      final AppController app = await brokenController();
      await pumpBrowse(tester, app);
      expect(app.settings.isEnabled('nianyin'), isTrue);

      await tester.tap(find.byIcon(Icons.more_vert_rounded));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(PopupMenuItem<String>),
          matching: find.text('取消订阅'),
        ),
      );
      await tester.pumpAndSettle();
      // 菜单项和确认按钮文案一样，这里点弹窗里的那个。
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('取消订阅'),
        ),
      );
      await tester.pumpAndSettle();

      expect(app.settings.isEnabled('nianyin'), isFalse);
      expect(find.text('书源列表'), findsOneWidget);
      expect(find.byType(SourceBrowsePage), findsNothing);
      expect(find.text('已取消订阅念音网'), findsOneWidget);
    });

    testWidgets('加载失败的空态除了重试还给一个取消订阅入口', (WidgetTester tester) async {
      final AppController app = await brokenController();
      await pumpBrowse(tester, app);

      expect(find.text('加载失败'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
      expect(find.text('取消订阅'), findsOneWidget);

      await tester.tap(find.text('取消订阅'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('取消订阅'),
        ),
      );
      await tester.pumpAndSettle();

      expect(app.settings.isEnabled('nianyin'), isFalse);
      expect(find.text('书源列表'), findsOneWidget);
    });

    testWidgets('自定义规则源只停用、不删规则，文案区分「停用」', (WidgetTester tester) async {
      final _BrokenSource custom = _BrokenSource(
        id: 'custom_my_rule',
        name: '我的规则源',
      );
      final AppController app = await brokenController(source: custom);
      await pumpBrowse(tester, app, sourceId: custom.id);

      await tester.tap(find.byIcon(Icons.more_vert_rounded));
      await tester.pumpAndSettle();
      final Finder menu = find.byType(PopupMenuItem<String>);
      expect(
        find.descendant(of: menu, matching: find.text('停用这个书源')),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(of: menu, matching: find.text('停用这个书源')),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('规则仍然保留在源仓库'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('停用'),
        ),
      );
      await tester.pumpAndSettle();

      expect(app.settings.isEnabled(custom.id), isFalse);
      expect(find.text('已停用我的规则源，规则仍保留在源仓库'), findsOneWidget);
    });
  });
}
