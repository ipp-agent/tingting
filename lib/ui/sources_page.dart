import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/app_controller.dart';
import '../sources/source.dart';
import 'app_scope.dart';
import 'book_detail_page.dart';
import 'import_dialog.dart';
import 'search_page.dart';
import 'source_catalog_page.dart';
import 'source_browse_page.dart';
import 'theme.dart';
import 'widgets.dart';

/// 首页「书源」。
///
/// 公开站点源与用户自己的订阅、文件和存储源分开显示；支持按名称/说明筛选，
/// 以及 1–5 列网格（列数持久化在设置里）。
class SourcesPage extends StatefulWidget {
  const SourcesPage({super.key});

  @override
  State<SourcesPage> createState() => _SourcesPageState();
}

class _SourcesPageState extends State<SourcesPage> {
  final TextEditingController _filter = TextEditingController();
  bool _filtering = false;

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  Future<void> _import(BuildContext context) async {
    final AppController app = AppScope.of(context);
    final String? input = await showImportDialog(context);
    if (input == null || input.isEmpty) return;
    if (!context.mounted) return;
    try {
      final Book? book = await app.importLink(input);
      if (!context.mounted) return;
      if (book == null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('没有数据源能识别这个链接')));
        return;
      }
      final Book detailed = await app.openBook(book);
      if (!context.mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (BuildContext context) => BookDetailPage(book: detailed),
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('导入失败：$error')));
    }
  }

  void _openSearch(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const SearchPage(),
      ),
    );
  }

  void _toggleFilter() {
    setState(() {
      _filtering = !_filtering;
      if (!_filtering) _filter.clear();
    });
  }

  Future<void> _pickColumns(BuildContext context, int current) async {
    final int? picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        final ThemeData theme = Theme.of(sheetContext);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('书源列数', style: theme.textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(
                  '每行显示几个书源，选好后自动保存',
                  style: theme.textTheme.bodySmall!.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (int columns = 1; columns <= 5; columns++)
                      ChoicePill(
                        label: '$columns 列',
                        selected: columns == current,
                        onTap: () => Navigator.pop(sheetContext, columns),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    if (picked != null && context.mounted) {
      await AppScope.of(context).settings.setSourceColumns(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    final List<ContentSource> enabled = app.sources
        .where((ContentSource source) => app.settings.isEnabled(source.id))
        .toList();
    final String query = _filtering ? _filter.text.trim().toLowerCase() : '';
    final List<ContentSource> visible = query.isEmpty
        ? enabled
        : enabled
              .where(
                (ContentSource source) =>
                    source.name.toLowerCase().contains(query) ||
                    source.description.toLowerCase().contains(query),
              )
              .toList();
    final int columns = app.settings.sourceColumns;

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: <Widget>[
          SliverToBoxAdapter(
            child: PageHeader(
              title: '书源',
              subtitle: enabled.isEmpty
                  ? '空壳状态：去源仓库添加书源'
                  : query.isNotEmpty
                  ? '匹配 ${visible.length} / 共 ${enabled.length} 个书源'
                  : '${enabled.length} 个书源 · 点开一个看它的内容',
              leading: const NavDrawerButton(),
              action: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  TonalIconButton(
                    icon: _filtering
                        ? Icons.filter_alt_rounded
                        : Icons.filter_alt_outlined,
                    tooltip: _filtering ? '关闭筛选' : '筛选书源',
                    size: 40,
                    iconSize: 20,
                    filled: _filtering,
                    onPressed: _toggleFilter,
                  ),
                  const SizedBox(width: 4),
                  TonalIconButton(
                    icon: Icons.grid_view_rounded,
                    tooltip: '书源列数（当前 $columns 列）',
                    size: 40,
                    iconSize: 20,
                    onPressed: () => _pickColumns(context, columns),
                  ),
                  const SizedBox(width: 4),
                  TonalIconButton(
                    icon: Icons.search_rounded,
                    tooltip: '搜索',
                    size: 40,
                    iconSize: 20,
                    onPressed: () => _openSearch(context),
                  ),
                  const SizedBox(width: 4),
                  TonalIconButton(
                    icon: Icons.add_link_rounded,
                    tooltip: '导入链接',
                    size: 40,
                    iconSize: 20,
                    filled: true,
                    onPressed: () => _import(context),
                  ),
                ],
              ),
            ),
          ),
          if (_filtering)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppTheme.gutter,
                  8,
                  AppTheme.gutter,
                  0,
                ),
                child: TextField(
                  controller: _filter,
                  autofocus: true,
                  onChanged: (String value) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: '筛选书源名称或说明',
                    prefixIcon: const Icon(Icons.search_rounded),
                    isDense: true,
                    suffixIcon: _filter.text.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.clear_rounded),
                            tooltip: '清空',
                            onPressed: () {
                              _filter.clear();
                              setState(() {});
                            },
                          ),
                  ),
                ),
              ),
            ),
          if (enabled.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyView(
                icon: Icons.storefront_rounded,
                title: '应用不带书源',
                message: '到源仓库里挑选要用的书源，添加后立刻出现在这里。',
                actionLabel: '打开源仓库',
                onAction: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (BuildContext context) =>
                        const SourceCatalogPage(),
                  ),
                ),
              ),
            )
          else if (visible.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyView(
                icon: Icons.filter_alt_off_rounded,
                title: '没有匹配的书源',
                message: '换个关键词，或到源仓库里添加更多书源。',
                actionLabel: '清空筛选',
                onAction: () {
                  _filter.clear();
                  setState(() {});
                },
              ),
            )
          else
            ..._sourceSlivers(app, visible, columns),
        ],
      ),
    );
  }

  List<Widget> _sourceSlivers(
    AppController app,
    List<ContentSource> sources,
    int columns,
  ) {
    final Map<String, List<ContentSource>> groups =
        <String, List<ContentSource>>{
          '公开站点源': sources
              .where((ContentSource source) => !source.isPersonalResource)
              .toList(),
          '自有资源': sources
              .where((ContentSource source) => source.isPersonalResource)
              .toList(),
        };
    final List<Widget> slivers = <Widget>[];
    int index = 0;
    for (final MapEntry<String, List<ContentSource>> group in groups.entries) {
      final List<ContentSource> items = group.value;
      if (items.isEmpty) continue;
      slivers.add(
        SliverToBoxAdapter(
          child: SectionHeader(
            title: group.key,
            subtitle: '${items.length} 个书源',
          ),
        ),
      );
      slivers.add(
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: AppTheme.gutter),
          sliver: columns <= 1
              ? SliverList.separated(
                  itemCount: items.length,
                  separatorBuilder: (BuildContext context, int i) =>
                      const SizedBox(height: 10),
                  itemBuilder: (BuildContext context, int i) => SourceCard(
                    source: items[i],
                    tint: (index + i) % 3,
                    loggedIn: app.logins.isLoggedIn(items[i].id),
                  ),
                )
              : SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisExtent: columns == 2
                        ? 176
                        : (columns == 3 ? 126 : 112),
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (BuildContext context, int i) => _SourceGridCard(
                      source: items[i],
                      tint: (index + i) % 3,
                      columns: columns,
                      loggedIn: app.logins.isLoggedIn(items[i].id),
                    ),
                    childCount: items.length,
                  ),
                ),
        ),
      );
      index += items.length;
    }
    slivers.add(
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppTheme.gutter,
            24,
            AppTheme.gutter,
            28,
          ),
          child: _SourceFooter(),
        ),
      ),
    );
    return slivers;
  }
}

class _SourceFooter extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppTheme.containerOf(scheme),
        borderRadius: BorderRadius.circular(AppTheme.rMd),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '书源只读取公开页面与公开接口；需要登录或付费的内容会跳转官方页面。',
              style: theme.textTheme.bodySmall!.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 一个书源卡片：名称、说明、能力标签，以及可选的评分 / 热度 / 广告 / 登录标记。
class SourceCard extends StatelessWidget {
  const SourceCard({
    super.key,
    required this.source,
    this.tint = 0,
    this.loggedIn = false,
  });

  final ContentSource source;
  final int tint;

  /// 需要登录的源当前是否已登录。
  final bool loggedIn;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final List<String> capabilities = <String>[
      if (source.supportsSearch) '搜索',
      if (source.categories.isNotEmpty) '${source.categories.length} 个模块',
      if (source.supportsImport) '链接导入',
    ];
    final List<Widget> meta = _sourceMetaPills(source, loggedIn);

    return Material(
      color: AppTheme.containerOf(scheme),
      borderRadius: BorderRadius.circular(AppTheme.rLg),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (BuildContext context) =>
                SourceBrowsePage(sourceId: source.id),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: <Widget>[
              SourceGlyph(name: source.name, tint: tint),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      source.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      source.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall!.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (capabilities.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: <Widget>[
                          for (final String label in capabilities)
                            InfoPill(label: label),
                        ],
                      ),
                    ],
                    if (meta.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 6),
                      Wrap(spacing: 6, runSpacing: 6, children: meta),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

/// 网格视图里的紧凑书源卡片。
class _SourceGridCard extends StatelessWidget {
  const _SourceGridCard({
    required this.source,
    required this.tint,
    required this.columns,
    required this.loggedIn,
  });

  final ContentSource source;
  final int tint;
  final int columns;
  final bool loggedIn;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final bool dense = columns >= 3;
    final List<String> meta = <String>[
      if (source.rating > 0) _ratingLabel(source.rating),
      if (source.popularity > 0) _compactCount(source.popularity),
      if (source.hasAds) '含广告',
      if (source.needsLogin) (loggedIn ? '已登录' : '需登录'),
    ];
    return Material(
      color: AppTheme.containerOf(scheme),
      borderRadius: BorderRadius.circular(AppTheme.rLg),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (BuildContext context) =>
                SourceBrowsePage(sourceId: source.id),
          ),
        ),
        child: Padding(
          padding: EdgeInsets.all(dense ? 8 : 12),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              SourceGlyph(name: source.name, tint: tint, size: dense ? 34 : 44),
              SizedBox(height: dense ? 4 : 8),
              Text(
                source.name,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style:
                    (dense
                            ? theme.textTheme.bodySmall
                            : theme.textTheme.titleSmall)
                        ?.copyWith(fontWeight: FontWeight.w600),
              ),
              if (!dense) ...<Widget>[
                const SizedBox(height: 4),
                Expanded(
                  child: Text(
                    source.description,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
              if (meta.isNotEmpty) ...<Widget>[
                SizedBox(height: dense ? 2 : 4),
                Text(
                  meta.join(' · '),
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall!.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

List<Widget> _sourceMetaPills(ContentSource source, bool loggedIn) {
  return <Widget>[
    if (source.rating > 0)
      InfoPill(label: _ratingLabel(source.rating), icon: Icons.star_rounded),
    if (source.popularity > 0)
      InfoPill(
        label: '🔥 ${_compactCount(source.popularity)}',
        icon: Icons.local_fire_department_rounded,
      ),
    if (source.hasAds) const InfoPill(label: '含广告'),
    if (source.needsLogin)
      InfoPill(label: loggedIn ? '已登录' : '需登录', icon: Icons.login_rounded),
  ];
}

String _ratingLabel(double rating) {
  final String value = rating == rating.roundToDouble()
      ? rating.toStringAsFixed(0)
      : rating.toStringAsFixed(1);
  return '★ $value';
}

String _compactCount(int count) {
  if (count >= 100000000) {
    return '${(count / 100000000).toStringAsFixed(1)} 亿';
  }
  if (count >= 10000) {
    return '${(count / 10000).toStringAsFixed(1)} 万';
  }
  return '$count';
}

/// 书源图标：没有现成 logo，用名称首字 + 主题容器色做一块确定的方块。
class SourceGlyph extends StatelessWidget {
  const SourceGlyph({
    super.key,
    required this.name,
    this.tint = 0,
    this.size = 48,
  });

  final String name;
  final int tint;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final List<Color> backgrounds = <Color>[
      scheme.primaryContainer,
      scheme.secondaryContainer,
      scheme.tertiaryContainer,
    ];
    final List<Color> foregrounds = <Color>[
      scheme.onPrimaryContainer,
      scheme.onSecondaryContainer,
      scheme.onTertiaryContainer,
    ];
    final Color background = backgrounds[tint % backgrounds.length];
    final Color foreground = foregrounds[tint % foregrounds.length];
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.3),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            background,
            Color.alphaBlend(
              scheme.surface.withValues(alpha: 0.35),
              background,
            ),
          ],
        ),
      ),
      child: Text(
        name.characters.first,
        style: Theme.of(context).textTheme.titleLarge!
            .copyWith(color: foreground, fontWeight: FontWeight.w600),
      ),
    );
  }
}
