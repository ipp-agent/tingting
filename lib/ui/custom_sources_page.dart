import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/app_controller.dart';
import '../sources/dynamic/source_rule.dart';
import 'app_scope.dart';
import 'theme.dart';
import 'widgets.dart';

/// 示例书源：直接可用的电台目录，用来演示规则怎么写。
const String kSampleSource = '''{
  "id": "sample_radio",
  "name": "示例：radio-browser 电台",
  "group": "自定义",
  "description": "按关键词搜索公开电台，点开直接播放",
  "home": "https://de1.api.radio-browser.info",
  "search": {
    "url": "/json/stations/search?name={keyword}&limit=20&hidebroken=true",
    "items": "\$",
    "id": "\$.stationuuid",
    "title": "\$.name",
    "cover": "\$.favicon",
    "description": "\$.tags"
  },
  "detail": {
    "url": "/json/stations/byuuid/{id}",
    "title": "\$[0].name",
    "cover": "\$[0].favicon",
    "description": "\$[0].tags",
    "chapters": "\$[0]",
    "chapterId": "\$.stationuuid",
    "chapterTitle": "\$.name"
  },
  "play": { "audio": "\$.url_resolved" }
}''';

/// 自定义书源管理：列表 + JSON 编辑器（增删改）。
class CustomSourcesPage extends StatelessWidget {
  const CustomSourcesPage({super.key});

  Future<void> _edit(
    BuildContext context, {
    SourceRule? existing,
    String initial = '',
  }) async {
    final AppController app = AppScope.of(context);
    final TextEditingController controller = TextEditingController(
      text: existing?.encode() ?? initial,
    );
    String? error;
    final bool? saved = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setDialogState) {
          return AlertDialog(
            title: Text(existing == null ? '新增书源' : '编辑书源'),
            content: SizedBox(
              width: 560,
              height: 460,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: controller,
                      maxLines: null,
                      expands: true,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        height: 1.5,
                      ),
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        alignLabelWithHint: true,
                        labelText: '书源 JSON',
                      ),
                    ),
                  ),
                  if (error != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () {
                  controller.text = kSampleSource;
                  setDialogState(() => error = null);
                },
                child: const Text('填入示例'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () async {
                  final SourceRule? rule = SourceRule.tryParse(controller.text);
                  if (rule == null) {
                    setDialogState(() => error = 'JSON 解析失败，检查括号与引号');
                    return;
                  }
                  final String? result = await app.saveCustomSource(rule);
                  if (result != null) {
                    setDialogState(() => error = result);
                    return;
                  }
                  if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                },
                child: const Text('保存'),
              ),
            ],
          );
        },
      ),
    );
    controller.dispose();
    if (saved == true && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('书源已保存，可在书源列表里看到')));
    }
  }

  Future<void> _delete(BuildContext context, SourceRule rule) async {
    final AppController app = AppScope.of(context);
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text('删除「${rule.name}」？'),
        content: const Text('只删除这份规则，已收藏的内容不受影响。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed == true) await app.deleteCustomSource(rule.id);
  }

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('自定义书源'),
        actions: <Widget>[
          IconButton(
            tooltip: '从剪贴板导入',
            icon: const Icon(Icons.content_paste_rounded),
            onPressed: () async {
              final ClipboardData? data = await Clipboard.getData(
                Clipboard.kTextPlain,
              );
              final String text = data?.text ?? '';
              if (!context.mounted) return;
              await _edit(
                context,
                initial: text.trim().isEmpty ? kSampleSource : text,
              );
            },
          ),
          IconButton(
            tooltip: '新增',
            icon: const Icon(Icons.add_rounded),
            onPressed: () => _edit(context, initial: kSampleSource),
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: app.customSources,
        builder: (BuildContext context, Widget? child) {
          final List<SourceRule> rules = app.customSources.rules;
          if (rules.isEmpty) {
            return EmptyView(
              icon: Icons.extension_outlined,
              title: '还没有自定义书源',
              message:
                  '书源是一份 JSON：描述搜索、目录、详情和音频地址怎么取。'
                  '先填入示例看看，能跑通再改成你要的站点。',
              actionLabel: '新增书源',
              onAction: () => _edit(context, initial: kSampleSource),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
            itemCount: rules.length + 1,
            separatorBuilder: (BuildContext context, int index) =>
                const SizedBox(height: 10),
            itemBuilder: (BuildContext context, int index) {
              if (index == rules.length) {
                return Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: OutlinedButton.icon(
                    onPressed: () => _edit(context, initial: kSampleSource),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('新增书源'),
                  ),
                );
              }
              final SourceRule rule = rules[index];
              return Material(
                color: AppTheme.containerOf(Theme.of(context).colorScheme),
                borderRadius: BorderRadius.circular(AppTheme.rLg),
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  title: Text(rule.name),
                  subtitle: Text(
                    <String>[
                      rule.group,
                      if (rule.supportsSearch) '搜索',
                      if (rule.supportsCatalog) '${rule.categories.length} 个模块',
                      if (rule.play != null) '可播放',
                    ].join(' · '),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      IconButton(
                        tooltip: '编辑',
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () => _edit(context, existing: rule),
                      ),
                      PopupMenuButton<String>(
                        tooltip: '更多',
                        onSelected: (String value) async {
                          if (value == 'copy') {
                            await Clipboard.setData(
                              ClipboardData(text: rule.encode()),
                            );
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('已复制到剪贴板')),
                            );
                          } else if (value == 'delete') {
                            await _delete(context, rule);
                          }
                        },
                        itemBuilder: (BuildContext context) =>
                            const <PopupMenuEntry<String>>[
                              PopupMenuItem<String>(
                                value: 'copy',
                                child: Text('复制 JSON'),
                              ),
                              PopupMenuItem<String>(
                                value: 'delete',
                                child: Text('删除'),
                              ),
                            ],
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
