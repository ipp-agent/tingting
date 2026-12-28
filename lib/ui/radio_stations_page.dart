import 'package:material_ui/material_ui.dart';

import '../services/radio_store.dart';
import 'theme.dart';
import 'widgets.dart';

class RadioStationsPage extends StatelessWidget {
  const RadioStationsPage({super.key, required this.store, this.onPlay});

  final CustomRadioStore store;
  final Future<void> Function(RadioStation station)? onPlay;

  Future<void> _edit(BuildContext context, [RadioStation? existing]) async {
    final TextEditingController name = TextEditingController(
      text: existing?.name ?? '',
    );
    final TextEditingController url = TextEditingController(
      text: existing?.url ?? '',
    );
    final TextEditingController category = TextEditingController(
      text: existing?.category ?? '我的电台',
    );
    final TextEditingController cover = TextEditingController(
      text: existing?.coverUrl ?? '',
    );
    String? error;
    final RadioStation? result = await showDialog<RadioStation>(
      context: context,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setDialogState) {
          return AlertDialog(
            title: Text(existing == null ? '添加电台' : '编辑电台'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  TextField(
                    controller: name,
                    autofocus: true,
                    decoration: const InputDecoration(labelText: '电台名称'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: url,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: '直播地址',
                      hintText: 'https://example.com/live.m3u8',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: category,
                    decoration: const InputDecoration(labelText: '分类'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: cover,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(labelText: '封面 URL（可选）'),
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
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () {
                  final RadioStation station = RadioStation(
                    id:
                        existing?.id ??
                        DateTime.now().microsecondsSinceEpoch.toRadixString(16),
                    name: name.text.trim(),
                    url: url.text.trim(),
                    category: category.text.trim().isEmpty
                        ? '我的电台'
                        : category.text.trim(),
                    coverUrl: cover.text.trim(),
                  );
                  final String? validation = station.validate();
                  if (validation != null) {
                    setDialogState(() => error = validation);
                    return;
                  }
                  Navigator.pop(dialogContext, station);
                },
                child: const Text('保存'),
              ),
            ],
          );
        },
      ),
    );
    name.dispose();
    url.dispose();
    category.dispose();
    cover.dispose();
    if (result != null) await store.save(result);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('我的电台'),
        actions: <Widget>[
          IconButton(
            tooltip: '添加电台',
            icon: const Icon(Icons.add_rounded),
            onPressed: () => _edit(context),
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: store,
        builder: (BuildContext context, Widget? child) {
          if (store.stations.isEmpty) {
            return EmptyView(
              icon: Icons.radio_rounded,
              title: '还没有自定义电台',
              message: '添加自己有权访问的网络直播地址，按分类整理并直接播放。',
              actionLabel: '添加电台',
              onAction: () => _edit(context),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(AppTheme.gutter),
            itemCount: store.stations.length,
            separatorBuilder: (BuildContext context, int index) =>
                const SizedBox(height: 8),
            itemBuilder: (BuildContext context, int index) {
              final RadioStation station = store.stations[index];
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.radio_rounded),
                  title: Text(station.name),
                  subtitle: Text('${station.category}\n${station.url}'),
                  isThreeLine: true,
                  onTap: onPlay == null
                      ? null
                      : () async {
                          try {
                            await onPlay!(station);
                          } catch (error) {
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('播放失败：$error')),
                            );
                          }
                        },
                  trailing: PopupMenuButton<String>(
                    onSelected: (String action) {
                      if (action == 'edit') _edit(context, station);
                      if (action == 'delete') store.delete(station.id);
                    },
                    itemBuilder: (BuildContext context) =>
                        const <PopupMenuEntry<String>>[
                          PopupMenuItem<String>(
                            value: 'edit',
                            child: Text('编辑'),
                          ),
                          PopupMenuItem<String>(
                            value: 'delete',
                            child: Text('删除'),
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
