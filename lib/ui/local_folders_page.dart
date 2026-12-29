import 'package:material_ui/material_ui.dart';

import '../services/local_folder_store.dart';
import 'theme.dart';
import 'widgets.dart';

class LocalFoldersPage extends StatelessWidget {
  const LocalFoldersPage({super.key, required this.store});

  final LocalFolderStore store;

  Future<void> _edit(BuildContext context, [LocalFolder? existing]) async {
    final TextEditingController name = TextEditingController(
      text: existing?.name ?? '',
    );
    final TextEditingController path = TextEditingController(
      text: existing?.path ?? '',
    );
    String? error;
    final LocalFolder? folder = await showDialog<LocalFolder>(
      context: context,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setDialogState) {
          return AlertDialog(
            title: Text(existing == null ? '添加本地目录' : '编辑本地目录'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                TextField(
                  controller: name,
                  decoration: const InputDecoration(
                    labelText: '显示名称',
                    hintText: '留空则使用目录名',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: path,
                  decoration: const InputDecoration(
                    labelText: '绝对路径',
                    hintText: '/storage/emulated/0/Audiobooks',
                  ),
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () {
                  if (path.text.trim().isEmpty) {
                    setDialogState(() => error = '目录路径不能为空');
                    return;
                  }
                  Navigator.pop(
                    dialogContext,
                    LocalFolder(
                      id:
                          existing?.id ??
                          DateTime.now().microsecondsSinceEpoch.toRadixString(
                            16,
                          ),
                      name: name.text.trim(),
                      path: path.text.trim(),
                      enabled: existing?.enabled ?? true,
                    ),
                  );
                },
                child: const Text('保存'),
              ),
            ],
          );
        },
      ),
    );
    name.dispose();
    path.dispose();
    if (folder == null || !context.mounted) return;
    final String? saveError = await store.save(folder);
    if (saveError != null && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(saveError)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('本地文件夹'),
        actions: <Widget>[
          IconButton(
            tooltip: '添加目录',
            icon: const Icon(Icons.create_new_folder_outlined),
            onPressed: () => _edit(context),
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: store,
        builder: (BuildContext context, Widget? child) {
          if (store.folders.isEmpty) {
            return EmptyView(
              icon: Icons.folder_open_rounded,
              title: '还没有本地目录',
              message: '可以分别添加多个有声书目录；Android 可访问范围受系统权限限制。',
              actionLabel: '添加目录',
              onAction: () => _edit(context),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(AppTheme.gutter),
            itemCount: store.folders.length,
            separatorBuilder: (BuildContext context, int index) =>
                const SizedBox(height: 8),
            itemBuilder: (BuildContext context, int index) {
              final LocalFolder folder = store.folders[index];
              return Card(
                child: ListTile(
                  leading: Icon(
                    folder.enabled
                        ? Icons.folder_rounded
                        : Icons.folder_off_outlined,
                  ),
                  title: Text(folder.name),
                  subtitle: Text(folder.path),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Switch(
                        value: folder.enabled,
                        onChanged: (bool value) =>
                            store.setEnabled(folder.id, value),
                      ),
                      PopupMenuButton<String>(
                        onSelected: (String action) {
                          if (action == 'edit') _edit(context, folder);
                          if (action == 'delete') store.delete(folder.id);
                        },
                        itemBuilder: (BuildContext context) =>
                            const <PopupMenuEntry<String>>[
                              PopupMenuItem<String>(
                                value: 'edit',
                                child: Text('编辑'),
                              ),
                              PopupMenuItem<String>(
                                value: 'delete',
                                child: Text('移除'),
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
