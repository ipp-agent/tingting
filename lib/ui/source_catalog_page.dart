import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/app_controller.dart';
import '../services/http_client.dart';
import '../sources/dynamic/source_rule.dart';
import '../sources/source.dart';
import 'app_scope.dart';
import 'custom_sources_page.dart';
import 'theme.dart';

/// 源仓库：应用不带任何内容源，所有书源都从这里以 JSON 规则进来——
/// 导入一份完整的规则 JSON（剪贴板 / URL），或者手动编辑；已添加的规则可随时编辑或移除。
/// 仓库 `presets/` 目录里的规则可以直接用 URL 导入（raw 链接）。
class SourceCatalogPage extends StatelessWidget {
  const SourceCatalogPage({super.key});

  /// 导入完整规则 JSON：优先剪贴板，为空时提示。
  Future<void> _importFromClipboard(BuildContext context) async {
    final ClipboardData? data = await Clipboard.getData(Clipboard.kTextPlain);
    final String text = data?.text ?? '';
    if (!context.mounted) return;
    if (text.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('剪贴板是空的：先复制一份规则 JSON 再导入')));
      return;
    }
    await showSourceEditor(context, initial: text);
  }

  /// 从 URL 拉取规则 JSON（例如仓库 raw 链接、自建托管），拉回后进编辑器确认。
  Future<void> _importFromUrl(BuildContext context) async {
    final TextEditingController controller = TextEditingController();
    final String? url = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('从 URL 导入规则'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '规则 JSON 的 URL',
            hintText: 'https://example.com/my-source.json',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('获取'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (url == null || url.isEmpty || !context.mounted) return;
    try {
      final String body = await AppHttpClient().getText(Uri.parse(url));
      if (!context.mounted) return;
      final SourceRule? rule = SourceRule.tryParse(body);
      if (rule == null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('拉取成功，但内容不是合法的书源规则')));
        return;
      }
      await showSourceEditor(context, initial: body);
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('拉取失败：$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('源仓库')),
      body: AnimatedBuilder(
        animation: Listenable.merge(<Listenable>[
          app,
          app.customSources,
          app.logins,
        ]),
        builder: (BuildContext context, Widget? child) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                child: Text(
                  '应用不带任何内容源。所有书源都由你导入或编写 JSON 规则；'
                  '添加后随时可以编辑或移除。',
                  style: theme.textTheme.bodySmall!.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.6,
                  ),
                ),
              ),
              _label(context, '添加书源'),
              Text(
                '仓库 presets/ 目录里有可参考的示例规则，复制内容后用「导入 JSON」粘贴，'
                '或直接用 raw 链接「从 URL 导入」。',
                style: theme.textTheme.bodySmall!.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _importFromClipboard(context),
                      icon: const Icon(Icons.content_paste_rounded),
                      label: const Text('导入 JSON'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _importFromUrl(context),
                      icon: const Icon(Icons.link_rounded),
                      label: const Text('从 URL 导入'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => showSourceEditor(context),
                      icon: const Icon(Icons.edit_note_rounded),
                      label: const Text('手动编辑'),
                    ),
                  ),
                ],
              ),
              _label(context, '我的书源（可编辑）'),
              for (final SourceRule rule in app.customSources.rules)
                _ruleTile(context, rule),
              if (app.customSources.rules.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                  child: Text(
                    '还没有书源。用上面三个入口添加一个试试。',
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              _label(context, '高级源（需要账号登录）'),
              for (final ContentSource source in app.sources)
                if (source.needsLogin) _advancedTile(context, app, source),
              _label(context, '内置内容源（公开接口）'),
              for (final ContentSource source in app.sources)
                if (source.id.startsWith('builtin_'))
                  _basicTile(context, app, source),
              _label(context, '基础源（用户自有存储）'),
              for (final ContentSource source in app.sources)
                if (!source.needsLogin && !source.id.startsWith('builtin_'))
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

  Widget _advancedTile(
    BuildContext context,
    AppController app,
    ContentSource source,
  ) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final bool added = app.settings.isEnabled(source.id);
    final bool loggedIn = app.logins.isLoggedIn(source.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppTheme.containerOf(scheme),
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
          leading: Icon(
            loggedIn
                ? Icons.verified_user_outlined
                : Icons.account_circle_outlined,
            color: loggedIn ? scheme.primary : scheme.onSurfaceVariant,
          ),
          title: Text(source.name, style: theme.textTheme.titleSmall),
          subtitle: Text(
            '$source.description\n'
            '${loggedIn ? "已登录" : "未登录 · 添加后播放时会自动打开登录页"}',
            style: theme.textTheme.bodySmall!.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          isThreeLine: true,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (added && loggedIn)
                IconButton(
                  tooltip: '退出登录',
                  icon: const Icon(Icons.logout_outlined),
                  onPressed: () => app.logout(source.id),
                ),
              if (added && !loggedIn)
                IconButton(
                  tooltip: '登录',
                  icon: const Icon(Icons.login_rounded),
                  onPressed: () => app.openLogin(source.id),
                ),
              added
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
