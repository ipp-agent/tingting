import 'package:material_ui/material_ui.dart';

import '../app_info.dart';
import '../services/app_controller.dart';
import 'app_scope.dart';
import 'bookmarks_page.dart';
import 'cache_page.dart';
import 'player_page.dart';
import 'settings_page.dart';
import 'source_catalog_page.dart';
import 'stats_page.dart';
import 'theme.dart';
import 'tools_page.dart';

/// 侧边导航：播放、工具两组。
///
/// 底部 Tab 已承担「书源 / 收藏 / 历史」，抽屉只保留底栏放不下的功能，
/// 避免同一入口出现两次。
class AppDrawer extends StatelessWidget {
  const AppDrawer({super.key, required this.onSelectTab});

  /// 0 = 书源，1 = 收藏，2 = 历史。
  final ValueChanged<int> onSelectTab;

  void _go(BuildContext context, int index) {
    Navigator.pop(context);
    onSelectTab(index);
  }

  void _push(BuildContext context, Widget page) {
    Navigator.pop(context);
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (BuildContext context) => page),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppController app = AppScope.of(context);

    return Drawer(
      backgroundColor: scheme.surface,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _header(context, app),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 16),
                children: <Widget>[
                  _label(context, '播放'),
                  ListTile(
                    leading: const Icon(Icons.play_circle_outline_rounded),
                    title: const Text('正在播放'),
                    enabled: app.player.book != null,
                    onTap: app.player.book == null
                        ? null
                        : () => _push(context, const PlayerPage()),
                  ),
                  ListTile(
                    leading: const Icon(Icons.history_rounded),
                    title: const Text('继续收听'),
                    enabled: app.library.history.isNotEmpty,
                    onTap: app.library.history.isEmpty
                        ? null
                        : () => _go(context, 2),
                  ),
                  ListTile(
                    leading: const Icon(Icons.bookmarks_outlined),
                    title: const Text('书签'),
                    enabled: app.library.bookmarks.isNotEmpty,
                    onTap: app.library.bookmarks.isEmpty
                        ? null
                        : () => _push(context, const BookmarksPage()),
                  ),
                  ListTile(
                    leading: const Icon(Icons.insights_outlined),
                    title: const Text('听书统计'),
                    subtitle: Text(
                      app.listeningStats.totalSeconds == 0
                          ? '时长、打卡与收听习惯'
                          : '累计 ${app.listeningStats.totalDuration.inMinutes} 分钟',
                      style: theme.textTheme.bodySmall,
                    ),
                    onTap: () =>
                        _push(context, StatsPage(store: app.listeningStats)),
                  ),
                  _label(context, '工具'),
                  ListTile(
                    leading: const Icon(Icons.storefront_rounded),
                    title: const Text('源仓库'),
                    subtitle: Text(
                      '已添加 ${app.enabledSources.length} 个书源',
                      style: theme.textTheme.bodySmall,
                    ),
                    onTap: () => _push(context, const SourceCatalogPage()),
                  ),
                  ListTile(
                    leading: const Icon(Icons.download_done_rounded),
                    title: const Text('缓存管理'),
                    subtitle: Text(
                      AppScope.of(context).cache.isEmpty
                          ? '还没有缓存'
                          : '已用 ${formatBytes(AppScope.of(context).cache.totalBytes)}',
                      style: theme.textTheme.bodySmall,
                    ),
                    onTap: () => _push(context, const CachePage()),
                  ),
                  ListTile(
                    leading: const Icon(Icons.dashboard_customize_outlined),
                    title: const Text('内容与扩展'),
                    subtitle: Text(
                      '电子书、电台、网盘、插件与同步',
                      style: theme.textTheme.bodySmall,
                    ),
                    onTap: () => _push(context, const ToolsPage()),
                  ),
                  ListTile(
                    leading: const Icon(Icons.settings_outlined),
                    title: const Text('设置'),
                    onTap: () => _push(context, const SettingsPage()),
                  ),
                  ListTile(
                    leading: const Icon(Icons.info_outline_rounded),
                    title: const Text('关于'),
                    onTap: () {
                      Navigator.pop(context);
                      showAboutDialog(
                        context: context,
                        applicationName: AppInfo.name,
                        applicationVersion: AppInfo.version,
                        applicationLegalese: '插件化数据源 · 仅调用公开接口与公开 RSS',
                        children: const <Widget>[
                          SizedBox(height: 8),
                          Text('内容来自你添加的书源，版权归原平台与创作者所有。'),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context, AppController app) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 52,
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(AppTheme.rMd),
            ),
            child: Icon(
              Icons.graphic_eq_rounded,
              color: scheme.onPrimaryContainer,
              size: 28,
            ),
          ),
          const SizedBox(height: 12),
          Text(AppInfo.name, style: theme.textTheme.titleLarge),
          const SizedBox(height: 2),
          Text(
            '已添加 ${app.enabledSources.length} 个书源 · 内容由你决定',
            style: theme.textTheme.bodySmall!.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _label(BuildContext context, String text) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
      child: Text(
        text,
        style: theme.textTheme.labelMedium!.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
