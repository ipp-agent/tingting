import 'package:material_ui/material_ui.dart';

import '../app_info.dart';
import '../services/app_controller.dart';
import '../services/background_audio.dart';
import '../services/notification_permission.dart';
import '../services/settings_store.dart';
import '../sources/source.dart';
import 'app_scope.dart';
import 'book_detail_page.dart';
import 'cache_page.dart';
import 'custom_sources_page.dart';
import 'import_dialog.dart';
import 'launch_utils.dart';
import 'theme.dart';
import 'widgets.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late SettingsStore _settings;
  bool _initialized = false;

  final TextEditingController _bili = TextEditingController();
  final TextEditingController _webdavUrl = TextEditingController();
  final TextEditingController _webdavUser = TextEditingController();
  final TextEditingController _webdavPass = TextEditingController();
  final TextEditingController _localPath = TextEditingController();
  final TextEditingController _newFeed = TextEditingController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _settings = AppScope.of(context).settings;
    _bili.text = _settings.biliSessData;
    _webdavUrl.text = _settings.webdavUrl;
    _webdavUser.text = _settings.webdavUser;
    _webdavPass.text = _settings.webdavPassword;
    _localPath.text = _settings.localPath;
    _initialized = true;
  }

  @override
  void dispose() {
    _bili.dispose();
    _webdavUrl.dispose();
    _webdavUser.dispose();
    _webdavPass.dispose();
    _localPath.dispose();
    _newFeed.dispose();
    super.dispose();
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _import() async {
    final String? input = await showImportDialog(context);
    if (input == null || input.isEmpty) return;
    try {
      // ignore: use_build_context_synchronously
      final book = await AppScope.of(context).importLink(input);
      if (book == null) {
        // ignore: use_build_context_synchronously
        _toast('没有数据源能识别这个链接');
        return;
      }
      if (!mounted) return;
      // ignore: use_build_context_synchronously
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (BuildContext context) => BookDetailPage(book: book),
        ),
      );
    } catch (error) {
      _toast('导入失败：$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: <Widget>[
            PageHeader(
              title: '设置',
              subtitle: '外观、数据源与播放偏好',
              leading: Navigator.canPop(context)
                  ? TonalIconButton(
                      icon: Icons.arrow_back_rounded,
                      tooltip: '返回',
                      size: 44,
                      iconSize: 22,
                      onPressed: () => Navigator.maybePop(context),
                    )
                  : null,
              action: TonalIconButton(
                icon: Icons.add_link_rounded,
                tooltip: '导入链接',
                size: 48,
                iconSize: 22,
                onPressed: _import,
              ),
            ),
            _section(
              title: '外观',
              subtitle: 'Material 3 配色随主题切换',
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      _themeChip('跟随系统', 'system'),
                      _themeChip('浅色', 'light'),
                      _themeChip('深色', 'dark'),
                    ],
                  ),
                ),
              ],
            ),
            _section(
              title: '播放偏好',
              subtitle: '自动连播与播放行为',
              children: <Widget>[
                SwitchListTile(
                  value: app.settings.autoPlayNext,
                  onChanged: (bool value) =>
                      app.settings.setAutoPlayNext(value),
                  title: Text('自动连播下一集', style: theme.textTheme.titleSmall),
                  subtitle: Text(
                    '一集播完自动播放同书的下一集；最后一集播完后停止',
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  secondary: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: app.settings.autoPlayNext
                          ? scheme.primaryContainer
                          : AppTheme.containerOf(scheme),
                      borderRadius: BorderRadius.circular(AppTheme.rSm),
                    ),
                    child: Icon(
                      Icons.playlist_play_rounded,
                      size: 20,
                      color: app.settings.autoPlayNext
                          ? scheme.onPrimaryContainer
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            _section(
              title: '缓存',
              subtitle: '自动缓存、空间上限与清理',
              children: const <Widget>[_CacheSettings()],
            ),
            _section(
              title: '播放通知',
              subtitle: '通知栏与锁屏的播放控制依赖系统通知权限',
              children: const <Widget>[_NotificationTile()],
            ),
            _section(
              title: '书源管理',
              subtitle: '关闭后不再出现在书源列表、搜索与导入里',
              children: <Widget>[
                ListTile(
                  title: Text('自定义书源', style: theme.textTheme.titleSmall),
                  subtitle: Text(
                    app.customSources.rules.isEmpty
                        ? '用 JSON 规则接入任意站点，支持增删改'
                        : '已添加 ${app.customSources.rules.length} 个',
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (BuildContext context) =>
                          const CustomSourcesPage(),
                    ),
                  ),
                ),
                const Divider(height: 1),
                for (int i = 0; i < app.sources.length; i++) ...<Widget>[
                  if (i > 0)
                    const Divider(height: 1, indent: 16, endIndent: 16),
                  _sourceTile(app.sources[i]),
                ],
              ],
            ),
            _section(
              title: '哔哩哔哩',
              subtitle: '可选：仅用于读取你自己账号已有的清晰度',
              children: <Widget>[
                _field('SESSDATA', _bili, obscure: true),
                _saveRow('保存', () async {
                  await _settings.setBiliSessData(_bili.text);
                  _toast('B 站设置已保存');
                }),
              ],
            ),
            _section(
              title: 'WebDAV / NAS',
              subtitle: '每个文件夹会被当作一本书',
              children: <Widget>[
                _field('地址', _webdavUrl, hint: 'https://nas.example.com/dav/'),
                const SizedBox(height: 10),
                _field('用户名', _webdavUser),
                const SizedBox(height: 10),
                _field('密码', _webdavPass, obscure: true),
                _saveRow('保存', () async {
                  await _settings.setWebdav(
                    _webdavUrl.text,
                    _webdavUser.text,
                    _webdavPass.text,
                  );
                  _toast('WebDAV 设置已保存');
                }),
              ],
            ),
            _section(
              title: '本地音频目录',
              subtitle: '桌面端填写绝对路径；手机端受系统权限限制',
              children: <Widget>[
                _field('目录路径', _localPath),
                _saveRow('保存', () async {
                  await _settings.setLocalPath(_localPath.text);
                  _toast('本地目录已保存');
                }),
              ],
            ),
            _section(
              title: '自定义 RSS 订阅',
              subtitle: '公开音频 RSS，例如 .xml / .rss',
              children: <Widget>[
                if (_settings.customFeeds.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Text(
                      '还没有添加订阅。',
                      style: theme.textTheme.bodySmall!.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                for (final String feed in _settings.customFeeds)
                  ListTile(
                    leading: Icon(
                      Icons.rss_feed_rounded,
                      size: 20,
                      color: scheme.onSurfaceVariant,
                    ),
                    title: Text(
                      feed,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline_rounded),
                      tooltip: '删除',
                      onPressed: () => _settings.removeCustomFeed(feed),
                    ),
                  ),
                if (_settings.customFeeds.isNotEmpty)
                  const Divider(height: 1, indent: 16, endIndent: 16),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Row(
                    children: <Widget>[
                      Expanded(child: _field('RSS 地址', _newFeed, dense: true)),
                      const SizedBox(width: 10),
                      TonalButton(
                        label: '添加',
                        onPressed: () async {
                          if (_newFeed.text.trim().isEmpty) return;
                          await _settings.addCustomFeed(_newFeed.text);
                          _newFeed.clear();
                          _toast('RSS 已添加');
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
            _section(
              title: '关于',
              subtitle:
                  '${AppInfo.name} v${AppInfo.version} · Flutter + Material 3',
              children: <Widget>[
                ListTile(
                  leading: Icon(
                    Icons.code_rounded,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                  title: Text('GitHub 仓库', style: theme.textTheme.bodyMedium),
                  subtitle: Text(
                    'github.com/ipp-agent/tingting',
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                  onTap: () => launchExternal(
                    context,
                    'https://github.com/ipp-agent/tingting',
                  ),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    '本应用不内置任何音频内容，只负责播放与数据源管理。'
                    '请只接入你有权访问的内容，并遵守各站点的服务条款。'
                    '需要登录或付费的内容会跳转官方页面，不做解密或绕过。',
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.7,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _section({
    required String title,
    required String subtitle,
    required List<Widget> children,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SectionHeader(title: title, subtitle: subtitle),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppTheme.gutter),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _sourceTile(ContentSource source) {
    final app = AppScope.of(context);
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final bool enabled = app.settings.isEnabled(source.id);
    return SwitchListTile(
      value: enabled,
      onChanged: (bool value) =>
          app.settings.setSourceEnabled(source.id, value),
      title: Text(source.name, style: theme.textTheme.titleSmall),
      subtitle: Text(
        source.description,
        style: theme.textTheme.bodySmall!.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
      secondary: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: enabled
              ? scheme.primaryContainer
              : AppTheme.containerOf(scheme),
          borderRadius: BorderRadius.circular(AppTheme.rSm),
        ),
        child: Icon(
          source.supportsImport
              ? Icons.link_rounded
              : (source.supportsSearch
                    ? Icons.search_rounded
                    : Icons.folder_outlined),
          size: 18,
          color: enabled ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
        ),
      ),
      contentPadding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
    );
  }

  Widget _themeChip(String label, String value) {
    return ChoicePill(
      label: label,
      selected: _settings.themeMode == value,
      onTap: () => _settings.setThemeMode(value),
    );
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    bool obscure = false,
    String? hint,
    bool dense = false,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      style: Theme.of(context).textTheme.bodyMedium,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        isDense: dense,
        contentPadding: EdgeInsets.symmetric(
          horizontal: 14,
          vertical: dense ? 12 : 16,
        ),
      ),
    );
  }

  Widget _saveRow(String label, Future<void> Function() onSave) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Align(
        alignment: Alignment.centerRight,
        child: TonalButton(onPressed: onSave, label: label),
      ),
    );
  }
}

/// 通知权限状态行：未开启时直接申请，申请不到再引导去系统设置。
class _NotificationTile extends StatefulWidget {
  const _NotificationTile();

  @override
  State<_NotificationTile> createState() => _NotificationTileState();
}

class _NotificationTileState extends State<_NotificationTile> {
  bool? _enabled;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final bool enabled = await NotificationPermission.areEnabled();
    if (!mounted) return;
    setState(() => _enabled = enabled);
  }

  Future<void> _sendTest() async {
    final bool ok = await NotificationPermission.showTest();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ok ? '已发送测试通知，看看通知栏有没有' : '发送失败：通知权限或渠道被系统关闭')),
    );
  }

  Future<void> _request() async {
    setState(() => _asking = true);
    await NotificationPermission.request();
    if (!mounted) return;
    setState(() => _asking = false);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final bool enabled = _enabled ?? true;
    return ListTile(
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: enabled
              ? scheme.primaryContainer
              : AppTheme.containerOf(scheme),
          borderRadius: BorderRadius.circular(AppTheme.rSm),
        ),
        child: Icon(
          enabled
              ? Icons.notifications_active_rounded
              : Icons.notifications_off_rounded,
          size: 20,
          color: enabled ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
        ),
      ),
      title: Text('允许通知', style: theme.textTheme.titleSmall),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            enabled ? '已开启，播放时会在通知栏和锁屏显示控制卡片' : '未开启，通知栏不会显示播放控制；部分系统还会限制后台播放',
            style: theme.textTheme.bodySmall!.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '播放服务：${BackgroundAudioStatus.summary}',
            style: theme.textTheme.bodySmall!.copyWith(
              color: BackgroundAudioStatus.ready
                  ? scheme.onSurfaceVariant
                  : scheme.error,
            ),
          ),
        ],
      ),
      trailing: enabled
          ? TextButton(onPressed: _sendTest, child: const Text('测试通知'))
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                TextButton(
                  onPressed: NotificationPermission.openSettings,
                  child: const Text('系统设置'),
                ),
                const SizedBox(width: 4),
                FilledButton(
                  onPressed: _asking ? null : _request,
                  child: Text(_asking ? '申请中…' : '去开启'),
                ),
              ],
            ),
    );
  }
}

/// 缓存设置：自动缓存开关、预取集数、空间上限、当前占用。
class _CacheSettings extends StatelessWidget {
  const _CacheSettings();

  Future<void> _pickCount(BuildContext context, AppController app) async {
    final int? picked = await showDialog<int>(
      context: context,
      builder: (BuildContext context) => SimpleDialog(
        title: const Text('自动缓存集数'),
        children: <Widget>[
          for (final int value in <int>[1, 3, 5, 10, 20])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, value),
              child: Text('$value 集'),
            ),
        ],
      ),
    );
    if (picked != null) await app.settings.setAutoCacheCount(picked);
  }

  Future<void> _pickLimit(BuildContext context, AppController app) async {
    final int? picked = await showDialog<int>(
      context: context,
      builder: (BuildContext context) => SimpleDialog(
        title: const Text('缓存空间上限'),
        children: <Widget>[
          for (final MapEntry<String, int> item in <String, int>{
            '512 MB': 512,
            '1 GB': 1024,
            '2 GB': 2048,
            '4 GB': 4096,
            '不限制': 0,
          }.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, item.value),
              child: Text(item.key),
            ),
        ],
      ),
    );
    if (picked != null) await app.settings.setCacheLimitMb(picked);
  }

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[app.settings, app.cache]),
      builder: (BuildContext context, Widget? child) {
        final int limitMb = app.settings.cacheLimitMb;
        final String limit = limitMb == 0
            ? '不限制'
            : limitMb % 1024 == 0
            ? '${limitMb ~/ 1024} GB'
            : '$limitMb MB';
        return Column(
          children: <Widget>[
            SwitchListTile(
              value: app.settings.autoCache,
              onChanged: app.settings.setAutoCache,
              title: Text('自动缓存', style: theme.textTheme.titleSmall),
              subtitle: Text(
                '播放时缓存当前集，并预取后续 ${app.settings.autoCacheCount} 集',
                style: theme.textTheme.bodySmall!.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            ListTile(
              title: Text('预取集数', style: theme.textTheme.titleSmall),
              subtitle: Text(
                '${app.settings.autoCacheCount} 集（含当前集）',
                style: theme.textTheme.bodySmall!.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _pickCount(context, app),
            ),
            ListTile(
              title: Text('空间上限', style: theme.textTheme.titleSmall),
              subtitle: Text(
                '$limit，超出后按最久远的缓存逐条清理',
                style: theme.textTheme.bodySmall!.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _pickLimit(context, app),
            ),
            ListTile(
              title: Text('已用空间', style: theme.textTheme.titleSmall),
              subtitle: Text(
                '${app.cache.books.length} 本 · ${formatBytes(app.cache.totalBytes)}',
                style: theme.textTheme.bodySmall!.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              trailing: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (BuildContext context) => const CachePage(),
                  ),
                ),
                child: const Text('管理'),
              ),
            ),
          ],
        );
      },
    );
  }
}
