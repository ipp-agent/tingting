import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../services/app_controller.dart';
import '../services/http_client.dart';
import '../sources/dynamic/source_rule.dart';
import '../sources/source.dart';
import 'app_scope.dart';
import 'custom_sources_page.dart';
import 'theme.dart';

/// 预设规则包的目录地址：规则 JSON 全部放在 GitHub 仓库的 `presets/` 里，
/// 应用不内置任何内容源。
const String _presetIndexUrl =
    'https://raw.githubusercontent.com/ipp-agent/tingting/main/presets/index.json';
const String _presetBase =
    'https://raw.githubusercontent.com/ipp-agent/tingting/main/presets/';

/// 源仓库：应用出厂不带书源，这里负责「进货」——
/// 1) 预设规则包：从 GitHub 仓库拉 JSON 规则，一键添加；
/// 2) 我的书源：已添加的自定义规则，可以编辑 / 删除 / 复制；
/// 3) 基础源：本地音频、WebDAV、自己的 RSS 订阅这类用户自有存储。
class SourceCatalogPage extends StatefulWidget {
  const SourceCatalogPage({super.key});

  @override
  State<SourceCatalogPage> createState() => _SourceCatalogPageState();
}

class _SourceCatalogPageState extends State<SourceCatalogPage> {
  List<Map<String, dynamic>>? _presets;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadPresets();
  }

  Future<void> _loadPresets() async {
    try {
      final String body = await AppHttpClient().getText(
        Uri.parse(_presetIndexUrl),
      );
      final dynamic decoded = jsonDecode(body);
      if (decoded is! List) throw Exception('预设目录格式不对');
      if (!mounted) return;
      setState(() {
        _presets = <Map<String, dynamic>>[
          for (final dynamic item in decoded)
            if (item is Map<String, dynamic>) item,
        ];
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    }
  }

  Future<void> _addPreset(Map<String, dynamic> preset) async {
    final AppController app = AppScope.of(context);
    setState(() => _busy = true);
    try {
      final String body = await AppHttpClient().getText(
        Uri.parse('$_presetBase${preset['file']}'),
      );
      final SourceRule? rule = SourceRule.tryParse(body);
      if (rule == null) throw Exception('规则文件解析失败');
      final String? error = await app.saveCustomSource(rule);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error ?? '「${preset['name']}」已添加，可在书源列表看到')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('添加失败：$error')));
    }
    if (!mounted) return;
    setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('源仓库')),
      body: AnimatedBuilder(
        animation: Listenable.merge(<Listenable>[app, app.customSources]),
        builder: (BuildContext context, Widget? child) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                child: Text(
                  '应用不带内容源。从下面的预设规则包添加，或自己写 JSON 规则；'
                  '添加后随时可以编辑或移除。',
                  style: theme.textTheme.bodySmall!.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.6,
                  ),
                ),
              ),
              _label(context, '预设规则包（来自 GitHub 仓库）'),
              if (_presets == null && _error == null)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null)
                Material(
                  color: AppTheme.containerOf(scheme),
                  borderRadius: BorderRadius.circular(AppTheme.rLg),
                  child: ListTile(
                    leading: Icon(Icons.cloud_off_rounded, color: scheme.error),
                    title: Text('预设目录拉取失败', style: theme.textTheme.titleSmall),
                    subtitle: Text(
                      '$_error\n可以稍后重试，或用「我的书源」手动粘贴规则 JSON。',
                      style: theme.textTheme.bodySmall,
                    ),
                    trailing: TextButton(
                      onPressed: _loadPresets,
                      child: const Text('重试'),
                    ),
                  ),
                )
              else
                for (final Map<String, dynamic> preset in _presets!)
                  _presetTile(context, preset),
              _label(context, '我的书源（可编辑）'),
              for (final SourceRule rule in app.customSources.rules)
                _ruleTile(context, rule),
              if (app.customSources.rules.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                  child: Text(
                    '还没有添加书源。上面的预设一键添加；也可以点「新增」自己写一份 JSON 规则。',
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              OutlinedButton.icon(
                onPressed: () => showSourceEditor(context),
                icon: const Icon(Icons.add_rounded),
                label: const Text('新增自定义书源（JSON）'),
              ),
              _label(context, '基础源（用户自有存储）'),
              for (final ContentSource source in app.sources)
                _basicTile(context, app, source),
            ],
          );
        },
      ),
    );
  }

  Widget _label(BuildContext context, String text) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
      child: Text(
        text,
        style: theme.textTheme.labelLarge!.copyWith(
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }

  Widget _presetTile(BuildContext context, Map<String, dynamic> preset) {
    final AppController app = AppScope.of(context);
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final String presetId = '${preset['id']}';
    final bool added = app.customSources.rules.any(
      (SourceRule rule) => rule.id == presetId,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppTheme.containerOf(scheme),
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          title: Text('${preset['name']}', style: theme.textTheme.titleSmall),
          subtitle: Text(
            '${preset['description']}',
            style: theme.textTheme.bodySmall!.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
          trailing: added
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    IconButton(
                      tooltip: '编辑规则',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () {
                        final SourceRule rule = app.customSources.rules
                            .firstWhere(
                              (SourceRule item) => item.id == presetId,
                            );
                        showSourceEditor(context, existing: rule);
                      },
                    ),
                    OutlinedButton(
                      onPressed: _busy
                          ? null
                          : () async {
                              await app.deleteCustomSource(presetId);
                            },
                      child: const Text('移除'),
                    ),
                  ],
                )
              : FilledButton(
                  onPressed: _busy ? null : () => _addPreset(preset),
                  child: const Text('添加'),
                ),
        ),
      ),
    );
  }

  Widget _ruleTile(BuildContext context, SourceRule rule) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppTheme.containerOf(scheme),
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
          title: Text(rule.name, style: theme.textTheme.titleSmall),
          subtitle: Text(
            <String>[
              rule.group,
              if (rule.supportsSearch) '搜索',
              if (rule.supportsCatalog) '${rule.categories.length} 个模块',
            ].join(' · '),
            style: theme.textTheme.bodySmall!.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              IconButton(
                tooltip: '编辑',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => showSourceEditor(context, existing: rule),
              ),
              IconButton(
                tooltip: '删除',
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: () => confirmDeleteSource(context, rule),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _basicTile(
    BuildContext context,
    AppController app,
    ContentSource source,
  ) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final bool added = app.settings.isEnabled(source.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppTheme.containerOf(scheme),
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
          title: Text(source.name, style: theme.textTheme.titleSmall),
          subtitle: Text(
            source.description,
            style: theme.textTheme.bodySmall!.copyWith(
              color: scheme.onSurfaceVariant,
            ),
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
