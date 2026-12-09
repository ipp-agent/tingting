import 'package:material_ui/material_ui.dart';

import 'widgets.dart';

/// MD3 基础对话框：图标 + 标题 + 输入 + 两个动作。
Future<String?> showImportDialog(BuildContext context) {
  final TextEditingController controller = TextEditingController();
  final ColorScheme scheme = Theme.of(context).colorScheme;
  return showDialog<String>(
    context: context,
    builder: (BuildContext context) {
      final ThemeData theme = Theme.of(context);
      return AlertDialog(
        title: Row(
          children: <Widget>[
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.link_rounded,
                size: 20,
                color: scheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(child: Text('导入链接')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '粘贴分享链接或 RSS 地址，自动匹配已启用的数据源。',
              style: theme.textTheme.bodySmall!.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              autofocus: true,
              maxLines: 3,
              minLines: 2,
              style: theme.textTheme.bodyMedium,
              decoration: const InputDecoration(
                hintText: 'B 站视频链接、红果分享文本、RSS 地址…',
              ),
            ),
          ],
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          PrimaryButton(
            label: '导入',
            onPressed: () => Navigator.pop(context, controller.text.trim()),
          ),
        ],
      );
    },
  );
}
