import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../app_info.dart';
import '../services/app_controller.dart';
import '../services/background_audio.dart';
import '../services/notification_permission.dart';
import '../services/settings_store.dart';
import 'app_scope.dart';
import 'book_detail_page.dart';
import 'cache_page.dart';
import 'custom_sources_page.dart';
import 'source_catalog_page.dart';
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
  final TextEditingController _webdavUrl = TextEditingController();
  final TextEditingController _webdavUser = TextEditingController();
  final TextEditingController _webdavPass = TextEditingController();
  final TextEditingController _localPath = TextEditingController();
  final TextEditingController _newFeed = TextEditingController();
  final TextEditingController _userAgent = TextEditingController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _settings = AppScope.of(context).settings;
    _webdavUrl.text = _settings.webdavUrl;
    _webdavUser.text = _settings.webdavUser;
    _webdavPass.text = _settings.webdavPassword;
    _localPath.text = _settings.localPath;
    _userAgent.text = _settings.customUserAgent;
    _initialized = true;
  }

  @override
  void dispose() {
    _webdavUrl.dispose();
    _webdavUser.dispose();
    _webdavPass.dispose();
    _localPath.dispose();
    _newFeed.dispose();
    _userAgent.dispose();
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
              subtitle: 'Material 3 配色模式与 7 种品牌种子色',
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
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
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      for (final MapEntry<int, String> item
                          in const <int, String>{
                            0: '松石绿',
                            1: '静谧蓝',
                            2: '罗兰紫',
                            3: '暖金',
                            4: '莓红',
                            5: '青蓝',
                            6: '石墨',
                          }.entries)
                        ChoicePill(
                          label: item.value,
                          selected: _settings.themeSeedIndex == item.key,
                          onTap: () => _settings.setThemeSeedIndex(item.key),
                        ),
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
                const Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  title: Text('恢复播放时后退', style: theme.textTheme.titleSmall),
                  subtitle: Text(
                    app.settings.resumeRewindSeconds == 0
                        ? '从上次停下的位置继续'
                        : '回退 ${app.settings.resumeRewindSeconds} 秒再继续，避免漏听',
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () async {
                    final String? picked = await _pickOption('恢复播放时后退几秒', {
                      for (final int value in <int>[0, 3, 5, 10, 15, 30])
                        '$value': value == 0 ? '不后退' : '$value 秒',
                    }, '${app.settings.resumeRewindSeconds}');
                    if (picked == null) return;
                    await app.settings.setResumeRewindSeconds(
                      int.parse(picked),
                    );
                  },
                ),
                SwitchListTile(
                  value: app.settings.keepAwakeWhilePlaying,
                  onChanged: (bool value) =>
                      app.settings.setKeepAwakeWhilePlaying(value),
                  title: Text('播放时保持屏幕常亮', style: theme.textTheme.titleSmall),
                  subtitle: Text(
                    '播放期间不自动熄屏；暂停或退出播放页后恢复系统熄屏',
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                SwitchListTile(
                  value: app.settings.showPlaybackMode,
                  onChanged: (bool value) =>
                      app.settings.setShowPlaybackMode(value),
                  title: Text('显示播放模式按钮', style: theme.textTheme.titleSmall),
                  subtitle: Text(
                    '在播放页快捷栏显示顺序 / 单曲 / 列表切换',
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                SwitchListTile(
                  value: app.settings.sleepStopService,
                  onChanged: (bool value) =>
                      app.settings.setSleepStopService(value),
                  title: Text('定时关闭后完全停止', style: theme.textTheme.titleSmall),
                  subtitle: Text(
                    '定时关闭到点后停止播放并释放音频服务',
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            _section(
              title: '列表与显示',
              subtitle: '书源 / 章节列数、收藏排序与字幕字号',
              children: <Widget>[
                ListTile(
                  title: Text('书源列数', style: theme.textTheme.titleSmall),
                  subtitle: Text(
                    '${app.settings.sourceColumns} 列',
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () async {
                    final String? picked = await _pickOption(
                      '书源列数',
                      <String, String>{
                        for (int i = 1; i <= 5; i++) '$i': '$i 列',
                      },
                      '${app.settings.sourceColumns}',
                    );
                    if (picked == null) return;
                    await app.settings.setSourceColumns(int.parse(picked));
                  },
                ),
                ListTile(
                  title: Text('章节列数', style: theme.textTheme.titleSmall),
                  subtitle: Text(
                    '${app.settings.chapterColumns} 列',
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () async {
                    final String? picked = await _pickOption(
                      '章节列数',
                      <String, String>{
                        for (int i = 1; i <= 3; i++) '$i': '$i 列',
                      },
                      '${app.settings.chapterColumns}',
                    );
                    if (picked == null) return;
                    await app.settings.setChapterColumns(int.parse(picked));
                  },
                ),
                ListTile(
                  title: Text('收藏默认排序', style: theme.textTheme.titleSmall),
                  subtitle: Text(
                    _favoriteSortLabel(app.settings.favoriteSort),
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () async {
                    final String? picked = await _pickOption(
                      '收藏默认排序',
                      const <String, String>{
                        'recent': '默认顺序',
                        'title': '书名',
                        'author': '作者',
                        'progress': '播放进度',
                      },
                      app.settings.favoriteSort,
                    );
                    if (picked == null) return;
                    await app.settings.setFavoriteSort(picked);
                  },
                ),
                SwitchListTile(
                  value: app.settings.favoriteDirectPlay,
                  onChanged: (bool value) =>
                      app.settings.setFavoriteDirectPlay(value),
                  title: Text('点击收藏直接播放', style: theme.textTheme.titleSmall),
                  subtitle: Text(
                    '关闭时先进入详情页；开启后点击收藏直接开始播放',
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                ListTile(
                  title: Text('字幕与歌词字号', style: theme.textTheme.titleSmall),
                  subtitle: Text(
                    _fontSizeLabel(app.settings.transcriptFontSize),
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () async {
                    final String? picked = await _pickOption(
                      '字幕与歌词字号',
                      const <String, String>{
                        'small': '小',
                        'medium': '中',
                        'large': '大',
                      },
                      app.settings.transcriptFontSize,
                    );
                    if (picked == null) return;
                    await app.settings.setTranscriptFontSize(picked);
                  },
                ),
              ],
            ),
            _section(
              title: '启动与封面',
              subtitle: '打开应用时自动进入的页面与封面显示方式',
              children: <Widget>[
                ListTile(
                  title: Text('启动时自动打开', style: theme.textTheme.titleSmall),
                  subtitle: Text(
                    _startupPageLabel(app.settings.startupPage),
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () async {
                    final String? picked = await _pickOption(
                      '启动时自动打开',
                      const <String, String>{
                        'off': '不自动打开',
                        'sources': '书源',
                        'favorites': '收藏',
                        'history': '历史',
                        'playing': '正在播放',
                      },
                      app.settings.startupPage,
                    );
                    if (picked == null) return;
                    await app.settings.setStartupPage(picked);
                  },
                ),
                SwitchListTile(
                  value: app.settings.lockScreenCover,
                  onChanged: (bool value) =>
                      app.settings.setLockScreenCover(value),
                  title: Text('锁屏 / 通知封面', style: theme.textTheme.titleSmall),
                  subtitle: Text(
                    app.settings.lockScreenCover
                        ? '播放时在锁屏和通知卡片上显示封面'
                        : '不显示封面，避免部分系统锁屏取图失败',
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                SwitchListTile(
                  value: app.settings.forceDefaultCover,
                  onChanged: (bool value) =>
                      app.settings.setForceDefaultCover(value),
                  title: Text('强制使用默认封面', style: theme.textTheme.titleSmall),
                  subtitle: Text(
                    '所有书籍都显示默认封面，不加载网络封面',
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                ListTile(
                  title: Text('默认封面', style: theme.textTheme.titleSmall),
                  subtitle: Text(
                    app.settings.defaultCoverPath.isEmpty
                        ? '未选择，使用标题字体封面'
                        : app.settings.defaultCoverPath,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  trailing: app.settings.defaultCoverPath.isEmpty
                      ? const Icon(Icons.chevron_right_rounded)
                      : IconButton(
                          icon: const Icon(Icons.close_rounded),
                          tooltip: '清除默认封面',
                          onPressed: () => app.settings.setDefaultCoverPath(''),
                        ),
                  onTap: () async {
                    final FilePickerResult? result = await FilePicker.platform
                        .pickFiles(type: FileType.image);
                    final String? path = result?.files.single.path;
                    if (path == null || path.isEmpty) return;
                    await app.settings.setDefaultCoverPath(path);
                    if (!mounted) return;
                    _toast('默认封面已更新');
                  },
                ),
                ListTile(
                  title: Text('清除封面缓存', style: theme.textTheme.titleSmall),
                  subtitle: Text(
                    '清空内存中的网络封面缓存，重新加载封面',
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  onTap: () {
                    PaintingBinding.instance.imageCache.clear();
                    PaintingBinding.instance.imageCache.clearLiveImages();
                    _toast('封面缓存已清除');
                  },
                ),
              ],
            ),
            _section(
              title: '搜索',
              subtitle: '多个书源之间的搜索方式',
              children: <Widget>[
                SwitchListTile(
                  value: app.settings.aggregateSearch,
                  onChanged: (bool value) =>
                      app.settings.setAggregateSearch(value),
                  title: Text('聚合搜索', style: theme.textTheme.titleSmall),
                  subtitle: Text(
                    app.settings.aggregateSearch
                        ? '同时搜索所有已启用的书源并合并结果'
                        : '只搜索第一个已启用的书源，结果更快',
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                SwitchListTile(
                  value: app.settings.exactSearch,
                  onChanged: (bool value) => app.settings.setExactSearch(value),
                  title: Text('精确搜索', style: theme.textTheme.titleSmall),
                  subtitle: Text(
                    '只保留书名或作者包含完整关键词的结果',
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                ListTile(
                  title: Text('清空搜索记录', style: theme.textTheme.titleSmall),
                  subtitle: Text(
                    '已记录 ${app.settings.searchHistory.length} 条',
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  trailing: const Icon(Icons.delete_sweep_outlined),
                  onTap: () async {
                    await app.settings.clearSearchHistory();
                    if (!mounted) return;
                    _toast('搜索记录已清空');
                  },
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
              title: '书源',
              subtitle: '应用不带内容，书源全部来自源仓库或自定义规则',
              children: <Widget>[
                ListTile(
                  title: Text('源仓库', style: theme.textTheme.titleSmall),
                  subtitle: Text(
                    '已添加 ${app.enabledSources.length} 个书源，点击挑选或移除',
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (BuildContext context) =>
                          const SourceCatalogPage(),
                    ),
                  ),
                ),
                const Divider(height: 1),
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
              ],
            ),
            _section(
              title: '网络',
              subtitle: '自定义 User-Agent，留空则使用内置浏览器 UA',
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: _field('User-Agent', _userAgent, hint: '留空使用默认 UA'),
                ),
                _saveRow('保存', () async {
                  await _settings.setCustomUserAgent(_userAgent.text);
                  _toast('User-Agent 已保存');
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

  Future<String?> _pickOption(
    String title,
    Map<String, String> options,
    String current,
  ) {
    return showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => SimpleDialog(
        title: Text(title),
        children: <Widget>[
          for (final MapEntry<String, String> item in options.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, item.key),
              child: Row(
                children: <Widget>[
                  Icon(
                    item.key == current
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 18,
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(item.value)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _favoriteSortLabel(String value) => switch (value) {
    'title' => '按书名',
    'author' => '按作者',
    'progress' => '按播放进度',
    _ => '默认顺序',
  };

  String _fontSizeLabel(String value) => switch (value) {
    'small' => '小',
    'large' => '大',
    _ => '中',
  };

  String _startupPageLabel(String value) => switch (value) {
    'sources' => '打开书源页',
    'favorites' => '打开收藏页',
    'history' => '打开历史页',
    'playing' => '打开正在播放',
    _ => '不自动打开',
  };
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
      SnackBar(
        content: Text(
          ok ? '已发送测试通知：通知栏展开后应能看到上一首 / 暂停 / 下一首三个按钮' : '发送失败：通知权限或渠道被系统关闭',
        ),
      ),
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
