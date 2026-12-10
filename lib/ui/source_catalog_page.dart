import 'package:material_ui/material_ui.dart';

import '../services/app_controller.dart';
import '../sources/source.dart';
import 'app_scope.dart';
import 'theme.dart';

/// 源仓库：列出应用支持的全部书源实现，由用户自行添加 / 移除。
///
/// 应用出厂不带任何启用的书源，这里就是「货架」。
class SourceCatalogPage extends StatelessWidget {
  const SourceCatalogPage({super.key});

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('源仓库'),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: Text(
                '已添加 ${app.enabledSources.length}',
                style: theme.textTheme.bodySmall!.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: app,
        builder: (BuildContext context, Widget? child) {
          final Map<String, List<ContentSource>> groups =
              <String, List<ContentSource>>{};
          for (final ContentSource source in app.sources) {
            groups
                .putIfAbsent(source.group, () => <ContentSource>[])
                .add(source);
          }
          final List<String> groupNames = groups.keys.toList()..sort();
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 12),
                child: Text(
                  '应用不带内容，书源在这里自己挑。随时可以移除。',
                  style: theme.textTheme.bodySmall!.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              for (final String group in groupNames) ...<Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
                  child: Text(
                    group,
                    style: theme.textTheme.labelLarge!.copyWith(
                      color: scheme.primary,
                    ),
                  ),
                ),
                for (final ContentSource source in groups[group]!)
                  _tile(context, app, source),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _tile(BuildContext context, AppController app, ContentSource source) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final bool added = app.settings.isEnabled(source.id);
    final List<String> abilities = <String>[
      if (source.supportsSearch) '搜索',
      if (source.supportsCatalog) '${source.categories.length} 个模块',
      if (source.supportsImport) '链接导入',
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppTheme.containerOf(scheme),
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          title: Text(source.name, style: theme.textTheme.titleSmall),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const SizedBox(height: 2),
              Text(
                source.description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall!.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                abilities.isEmpty ? '按链接打开' : abilities.join(' · '),
                style: theme.textTheme.labelSmall!.copyWith(
                  color: scheme.primary,
                ),
              ),
            ],
          ),
          trailing: added
              ? OutlinedButton(
                  onPressed: () async {
                    await app.settings.setSourceEnabled(source.id, false);
                  },
                  child: const Text('移除'),
                )
              : FilledButton(
                  onPressed: () async {
                    await app.settings.setSourceEnabled(source.id, true);
                  },
                  child: const Text('添加'),
                ),
        ),
      ),
    );
  }
}
