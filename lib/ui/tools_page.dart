import 'package:material_ui/material_ui.dart';

import '../services/app_controller.dart';
import 'app_scope.dart';
import 'cloud_sync_page.dart';
import 'ebook_library_page.dart';
import 'local_folders_page.dart';
import 'mcp_settings_page.dart';
import 'plugins_page.dart';
import 'radio_stations_page.dart';
import 'smb_accounts_page.dart';
import 'storage_accounts_page.dart';

/// 抽屉里的二级入口：内容库、本地/网盘存储与扩展能力。
///
/// 这些入口都只在需要时用一次，放进抽屉会把「源仓库 / 设置」挤出首屏，
/// 所以集中到这一页，抽屉保持短小。
class ToolsPage extends StatelessWidget {
  const ToolsPage({super.key});

  void _push(BuildContext context, Widget page) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (BuildContext context) => page),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    Widget section(String title, List<Widget> children) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
            child: Text(
              title,
              style: theme.textTheme.labelLarge?.copyWith(
                color: scheme.primary,
              ),
            ),
          ),
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ],
      );
    }

    Widget entry({
      required IconData icon,
      required String title,
      String? subtitle,
      required VoidCallback onTap,
    }) {
      return ListTile(
        leading: Icon(icon, size: 22),
        title: Text(title, style: theme.textTheme.titleSmall),
        subtitle: subtitle == null
            ? null
            : Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
        trailing: const Icon(Icons.chevron_right_rounded, size: 20),
        onTap: onTap,
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('内容与扩展')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: <Widget>[
          section('内容库', <Widget>[
            entry(
              icon: Icons.menu_book_outlined,
              title: '电子书与朗读',
              subtitle: 'TXT、EPUB、PDF、MOBI / AZW，支持系统 TTS 朗读',
              onTap: () => _push(
                context,
                EbookLibraryPage(store: app.ebooks, tts: app.tts),
              ),
            ),
            const Divider(height: 1),
            entry(
              icon: Icons.radio_rounded,
              title: '我的电台',
              subtitle: '${app.radioStations.stations.length} 个自定义直播地址',
              onTap: () => _push(
                context,
                RadioStationsPage(
                  store: app.radioStations,
                  onPlay: app.playRadio,
                ),
              ),
            ),
          ]),
          section('本地与网盘', <Widget>[
            entry(
              icon: Icons.create_new_folder_outlined,
              title: '本地文件夹',
              subtitle: '${app.localFolders.folders.length} 个目录',
              onTap: () =>
                  _push(context, LocalFoldersPage(store: app.localFolders)),
            ),
            const Divider(height: 1),
            entry(
              icon: Icons.cloud_outlined,
              title: 'WebDAV 账号',
              subtitle: '${app.storageAccounts.accounts.length} 个账号',
              onTap: () => _push(
                context,
                StorageAccountsPage(
                  store: app.storageAccounts,
                  connectionTester: app.multiWebDav.testConnection,
                ),
              ),
            ),
            const Divider(height: 1),
            entry(
              icon: Icons.lan_outlined,
              title: 'SMB / Samba',
              subtitle: '${app.smbAccounts.accounts.length} 个账号，按需流式读取',
              onTap: () => _push(
                context,
                SmbAccountsPage.fromSource(
                  store: app.smbAccounts,
                  source: app.smbSource,
                ),
              ),
            ),
          ]),
          section('扩展与自动化', <Widget>[
            entry(
              icon: Icons.extension_outlined,
              title: 'ZIP / JS 插件',
              subtitle: '${app.plugins.plugins.length} 个已安装',
              onTap: () => _push(
                context,
                PluginsPage(
                  store: app.plugins,
                  engineFactory: app.pluginSources.engineFactory,
                ),
              ),
            ),
            if (app.cloudSync != null) ...<Widget>[
              const Divider(height: 1),
              entry(
                icon: Icons.sync_rounded,
                title: 'WebDAV 云同步',
                subtitle: '书库、进度、书签与播放设置',
                onTap: () =>
                    _push(context, CloudSyncPage(manager: app.cloudSync!)),
              ),
            ],
            if (app.mcp != null) ...<Widget>[
              const Divider(height: 1),
              entry(
                icon: Icons.terminal_rounded,
                title: 'MCP 应用控制',
                subtitle: '仅监听本机 127.0.0.1',
                onTap: () => _push(context, McpSettingsPage(service: app.mcp!)),
              ),
            ],
          ]),
        ],
      ),
    );
  }
}
