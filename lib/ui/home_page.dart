import 'package:material_ui/material_ui.dart';

import '../services/app_controller.dart';
import 'app_drawer.dart';
import 'app_scope.dart';
import 'favorites_page.dart';
import 'history_page.dart';
import 'player_page.dart';
import 'sources_page.dart';

/// 主框架：底部三格（书源 / 收藏 / 历史）+ 侧边抽屉 + 迷你播放器。
///
/// 内容区的第一个 Tab 是书源列表，点某个书源后进入它自己的内容页；
/// 本地音频、WebDAV 也只是书源中的一项，不单独占一个底栏位置。
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _index = 0;
  bool _startupHandled = false;

  static const List<Widget> _pages = <Widget>[
    SourcesPage(),
    FavoritesPage(),
    HistoryPage(),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_startupHandled) return;
    _startupHandled = true;
    final AppController? app = context
        .dependOnInheritedWidgetOfExactType<AppScope>()
        ?.notifier;
    final String startup = app?.settings.startupPage ?? 'off';
    if (startup == 'off') return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      switch (startup) {
        case 'favorites':
          setState(() => _index = 1);
        case 'history':
          setState(() => _index = 2);
        case 'playing':
          Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (BuildContext context) => const PlayerPage(),
            ),
          );
        default:
          break;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Scaffold(
      drawer: AppDrawer(
        onSelectTab: (int index) => setState(() => _index = index),
      ),
      body: IndexedStack(index: _index, children: _pages),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const MiniPlayer(),
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: scheme.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
            ),
            child: NavigationBar(
              selectedIndex: _index,
              onDestinationSelected: (int index) =>
                  setState(() => _index = index),
              destinations: const <NavigationDestination>[
                NavigationDestination(
                  icon: Icon(Icons.travel_explore_outlined),
                  selectedIcon: Icon(Icons.travel_explore),
                  label: '书源',
                ),
                NavigationDestination(
                  icon: Icon(Icons.favorite_border_rounded),
                  selectedIcon: Icon(Icons.favorite_rounded),
                  label: '收藏',
                ),
                NavigationDestination(
                  icon: Icon(Icons.history_rounded),
                  selectedIcon: Icon(Icons.history_rounded),
                  label: '历史',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
