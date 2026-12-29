import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../services/plugin_store.dart';
import '../sources/plugins/js_engine_adapter.dart';
import '../sources/plugins/plugin_package.dart';
import '../sources/plugins/shun_sources_v57_adapter.dart';
import 'widgets.dart';

class PluginsPage extends StatefulWidget {
  const PluginsPage({
    super.key,
    required this.store,
    required this.engineFactory,
  });

  final PluginStore store;
  final JsEngineFactory engineFactory;

  @override
  State<PluginsPage> createState() => _PluginsPageState();
}

class _PluginsPageState extends State<PluginsPage> {
  bool _loading = true;
  bool _busy = false;
  String? _testingId;

  PluginStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    unawaited(
      _store.ready.then((_) {
        if (mounted) setState(() => _loading = false);
      }),
    );
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _importFile() async {
    if (_busy) return;
    final FilePickerResult? result = await FilePicker.platform.pickFiles(
      dialogTitle: '导入 JavaScript 插件 ZIP',
      type: FileType.custom,
      allowedExtensions: <String>['zip'],
      allowMultiple: false,
      withData: true,
    );
    if (result == null || result.files.isEmpty || !mounted) return;
    final PlatformFile file = result.files.single;
    setState(() => _busy = true);
    try {
      final List<int>? bytes =
          file.bytes ??
          (file.path == null ? null : await File(file.path!).readAsBytes());
      if (bytes == null) throw const PluginStoreException('无法读取所选 ZIP 文件');
      final PluginInstallation imported = await _store.importBytes(
        bytes,
        fileName: file.name,
      );
      _toast(
        <String>[
          '已导入 ${imported.manifest.name} ${imported.manifest.version}',
          if (ShunSourcesV57Adapter.supports(imported.package))
            ShunSourcesV57Adapter.testMessage,
          if (imported.package.warning != null) imported.package.warning!,
        ].join('；'),
      );
    } catch (error) {
      _toast('导入失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importUrl() async {
    if (_busy) return;
    final TextEditingController controller = TextEditingController();
    final String? url = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('从 URL 导入插件'),
        content: SizedBox(
          width: 440,
          child: TextField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'ZIP 地址',
              hintText: 'https://example.com/source.zip',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (String value) =>
                Navigator.pop(dialogContext, value.trim()),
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
            child: const Text('下载并导入'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (url == null || url.isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      final PluginInstallation imported = await _store.importUrl(url);
      _toast(
        <String>[
          '已导入 ${imported.manifest.name} ${imported.manifest.version}',
          if (ShunSourcesV57Adapter.supports(imported.package))
            ShunSourcesV57Adapter.testMessage,
        ].join('；'),
      );
    } catch (error) {
      _toast('URL 导入失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _test(PluginInstallation installation) async {
    if (_testingId != null) return;
    setState(() => _testingId = installation.id);
    try {
      final PluginTestRecord result = await _store.testPlugin(
        installation.id,
        widget.engineFactory,
      );
      _toast(result.message);
    } catch (error) {
      _toast('测试失败：$error');
    } finally {
      if (mounted) setState(() => _testingId = null);
    }
  }

  Future<void> _delete(PluginInstallation installation) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text('删除「${installation.manifest.name}」？'),
        content: const Text('将删除插件包、源配置、日志和测试记录，此操作不能撤销。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _store.delete(installation.id);
  }

  Future<void> _showLogs(PluginInstallation installation) async {
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setDialogState) {
          final List<PluginLogEntry> logs = _store.logsFor(installation.id);
          return AlertDialog(
            title: Text('${installation.manifest.name} · 日志'),
            content: SizedBox(
              width: 560,
              height: math.min(420, MediaQuery.of(context).size.height * .55),
              child: logs.isEmpty
                  ? const Center(child: Text('还没有日志'))
                  : ListView.separated(
                      itemCount: logs.length,
                      separatorBuilder: (BuildContext context, int index) =>
                          const Divider(height: 1),
                      itemBuilder: (BuildContext context, int index) {
                        final PluginLogEntry entry = logs[index];
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                '${entry.createdAt.toLocal()} · ${entry.sourceId} · ${entry.level}',
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                              const SizedBox(height: 4),
                              SelectableText(entry.message),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: logs.isEmpty
                    ? null
                    : () async {
                        await _store.clearLogs(installation.id);
                        setDialogState(() {});
                      },
                child: const Text('清空'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('关闭'),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('JavaScript 插件'),
        actions: <Widget>[
          IconButton(
            tooltip: '从 URL 导入',
            onPressed: _busy ? null : _importUrl,
            icon: const Icon(Icons.link_rounded),
          ),
          IconButton(
            tooltip: '导入 ZIP 文件',
            onPressed: _busy ? null : _importFile,
            icon: const Icon(Icons.upload_file_rounded),
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: _store,
        builder: (BuildContext context, Widget? child) {
          if (_loading) return const Center(child: CircularProgressIndicator());
          if (_store.plugins.isEmpty) {
            return EmptyView(
              icon: Icons.extension_outlined,
              title: '还没有 JavaScript 插件',
              message: '导入包含 manifest.json 和 JS 脚本的 ZIP。插件只能使用显式提供的网络、配置与日志接口。',
              actionLabel: '导入 ZIP 文件',
              onAction: _importFile,
            );
          }
          return Column(
            children: <Widget>[
              if (_busy) const LinearProgressIndicator(minHeight: 2),
              Expanded(
                child: ReorderableListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
                  buildDefaultDragHandles: false,
                  itemCount: _store.plugins.length,
                  onReorderItem: (int oldIndex, int newIndex) {
                    if (!_busy) unawaited(_store.reorder(oldIndex, newIndex));
                  },
                  itemBuilder: (BuildContext context, int index) {
                    final PluginInstallation installation =
                        _store.plugins[index];
                    return _PluginCard(
                      key: ValueKey<String>(installation.id),
                      installation: installation,
                      index: index,
                      testing: _testingId == installation.id,
                      onEnabled: (bool value) =>
                          _store.setEnabled(installation.id, value),
                      onTest: () => _test(installation),
                      onLogs: () => _showLogs(installation),
                      onDelete: () => _delete(installation),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PluginCard extends StatelessWidget {
  const _PluginCard({
    super.key,
    required this.installation,
    required this.index,
    required this.testing,
    required this.onEnabled,
    required this.onTest,
    required this.onLogs,
    required this.onDelete,
  });

  final PluginInstallation installation;
  final int index;
  final bool testing;
  final ValueChanged<bool> onEnabled;
  final VoidCallback onTest;
  final VoidCallback onLogs;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final PluginManifest manifest = installation.manifest;
    final PluginTestRecord? lastTest = installation.tests.isEmpty
        ? null
        : installation.tests.first;
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '${manifest.name} · ${manifest.version}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Switch(value: installation.enabled, onChanged: onEnabled),
              ],
            ),
            Text(
              <String>[
                if (manifest.author.isNotEmpty) manifest.author,
                '${installation.package.scripts.length} 个脚本',
                installation.enabled ? '已启用' : '已停用',
              ].join(' · '),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (manifest.description.isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              Text(manifest.description),
            ],
            if (installation.package.warning != null) ...<Widget>[
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 18,
                    color: colors.error,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      installation.package.warning!,
                      style: TextStyle(color: colors.error, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ],
            if (lastTest != null) ...<Widget>[
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    lastTest.success
                        ? Icons.check_circle_outline
                        : Icons.error_outline,
                    size: 18,
                    color: lastTest.success ? colors.primary : colors.error,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      lastTest.message,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ],
            Wrap(
              spacing: 4,
              runSpacing: 0,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                TextButton.icon(
                  onPressed: testing ? null : onTest,
                  icon: testing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.play_arrow_rounded),
                  label: Text(testing ? '测试中' : '测试'),
                ),
                TextButton.icon(
                  onPressed: onLogs,
                  icon: const Icon(Icons.notes_rounded),
                  label: Text('日志 (${installation.logs.length})'),
                ),
                TextButton.icon(
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: const Text('删除'),
                ),
                Tooltip(
                  message: '拖动排序',
                  child: ReorderableDragStartListener(
                    index: index,
                    child: const Padding(
                      padding: EdgeInsets.all(10),
                      child: Icon(Icons.drag_handle_rounded),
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
}
