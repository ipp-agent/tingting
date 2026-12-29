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
/// 公开站点源与用户自己的订阅、文件和存储源分开显示。
class SourcesPage extends StatelessWidget {
  const SourcesPage({super.key});

  Future<void> _import(BuildContext context) async {
    final AppController app = AppScope.of(context);
    final String? input = await showImportDialog(context);
    if (input == null || input.isEmpty) return;
    if (!context.mounted) return;
    try {
      final Book? book = await app.importLink(input);
      if (!context.mounted) return;
      if (book == null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('没有数据源能识别这个链接')));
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('导入失败：$error')));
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

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    final List<ContentSource> enabled = app.sources
        .where((ContentSource source) => app.settings.isEnabled(source.id))
        .toList();

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: <Widget>[
          SliverToBoxAdapter(
            child: PageHeader(
              title: '书源',
              subtitle: enabled.isEmpty
                  ? '空壳状态：去源仓库添加书源'
                  : '${enabled.length} 个书源 · 点开一个看它的内容',
              leading: const NavDrawerButton(),
              action: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  TonalIconButton(
                    icon: Icons.search_rounded,
                    tooltip: '搜索',
                    size: 48,
                    iconSize: 22,
                    onPressed: () => _openSearch(context),
                  ),
                  const SizedBox(width: 8),
                  TonalIconButton(
                    icon: Icons.add_link_rounded,
                    tooltip: '导入链接',
                    size: 48,
                    iconSize: 22,
                    filled: true,
                    onPressed: () => _import(context),
                  ),
                ],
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
          else
            ..._sourceSlivers(context, enabled),
          const SliverToBoxAdapter(child: SizedBox(height: 28)),
        ],
      ),
    );
  }

  List<Widget> _sourceSlivers(
    BuildContext context,
    List<ContentSource> sources,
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
          sliver: SliverList.separated(
            itemCount: items.length,
            separatorBuilder: (BuildContext context, int i) =>
                const SizedBox(height: 10),
            itemBuilder: (BuildContext context, int i) =>
                SourceCard(source: items[i], tint: (index + i) % 3),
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
            0,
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

/// 一个书源卡片：名称、它提供的能力，以及可选的模块数。
class SourceCard extends StatelessWidget {
  const SourceCard({super.key, required this.source, this.tint = 0});

  final ContentSource source;
  final int tint;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final List<String> capabilities = <String>[
      if (source.supportsSearch) '搜索',
      if (source.categories.isNotEmpty) '${source.categories.length} 个模块',
      if (source.supportsImport) '链接导入',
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
        style: Theme.of(context).textTheme.titleLarge!.copyWith(
          color: foreground,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
