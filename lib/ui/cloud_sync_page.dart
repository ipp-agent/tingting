import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services/cloud_sync_manager.dart';
import '../services/cloud_sync_service.dart';

class CloudSyncPage extends StatefulWidget {
  const CloudSyncPage({super.key, required this.manager});

  final CloudSyncManager manager;

  @override
  State<CloudSyncPage> createState() => _CloudSyncPageState();
}

class _CloudSyncPageState extends State<CloudSyncPage> {
  late final TextEditingController _url = TextEditingController(
    text: widget.manager.settings.webdavUrl,
  );
  late final TextEditingController _username = TextEditingController(
    text: widget.manager.settings.username,
  );
  late final TextEditingController _password = TextEditingController(
    text: widget.manager.settings.password,
  );
  late bool _enabled = widget.manager.settings.enabled;
  late bool _syncRules = widget.manager.settings.syncPlugins;
  late bool _syncDeletions = widget.manager.settings.syncDeletions;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  CloudSyncSettings _candidate() => CloudSyncSettings(
    webdavUrl: _url.text.trim(),
    username: _username.text.trim(),
    password: _password.text,
    enabled: _enabled,
    syncPlugins: _syncRules,
    syncDeletions: _syncDeletions,
  );

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _run(Future<String> Function() action) async {
    if (_busy || widget.manager.isSyncing) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      _toast(await action());
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() => _run(() async {
    final CloudSyncSettings value = _candidate();
    if (value.enabled) {
      final Uri? uri = Uri.tryParse(value.webdavUrl);
      if (uri == null ||
          uri.host.isEmpty ||
          (uri.scheme != 'http' && uri.scheme != 'https')) {
        throw const CloudSyncException('请输入完整的 HTTP(S) WebDAV 地址');
      }
    }
    await widget.manager.configure(value);
    return '云同步设置已保存';
  });

  Future<void> _test() => _run(() async {
    await widget.manager.testConnection(_candidate().copyWith(enabled: true));
    return '连接成功，可以读写 Tingshu/backup.json';
  });

  Future<void> _sync() => _run(() async {
    final result = await widget.manager.sync();
    return '同步完成，版本 ${result.revision}';
  });

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('WebDAV 云同步'),
        actions: <Widget>[
          IconButton(
            tooltip: '立即同步',
            onPressed: _busy ? null : _sync,
            icon: const Icon(Icons.sync_rounded),
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: widget.manager,
        builder: (BuildContext context, Widget? child) {
          final bool syncing = widget.manager.isSyncing;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: <Widget>[
              Text(
                '收藏、历史、逐集进度、书签、播放设置和自定义书源按记录合并；'
                '云端只保存到你的 WebDAV/Tingshu/backup.json。',
                style: theme.textTheme.bodySmall?.copyWith(height: 1.6),
              ),
              const SizedBox(height: 16),
              SwitchListTile(
                value: _enabled,
                onChanged: _busy
                    ? null
                    : (bool value) => setState(() => _enabled = value),
                title: const Text('启用云同步'),
                subtitle: const Text('保存后才会使用新配置'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _url,
                enabled: !_busy,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'WebDAV 地址',
                  hintText: 'https://nas.example.com/dav',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _username,
                enabled: !_busy,
                decoration: const InputDecoration(labelText: '用户名（可选）'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _password,
                enabled: !_busy,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                decoration: const InputDecoration(labelText: '密码（可选）'),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                value: _syncRules,
                onChanged: _busy
                    ? null
                    : (bool value) => setState(() => _syncRules = value),
                title: const Text('同步自定义书源规则'),
                subtitle: const Text('不包含 WebDAV 密码、登录 Cookie 或音频缓存'),
              ),
              SwitchListTile(
                value: _syncDeletions,
                onChanged: _busy
                    ? null
                    : (bool value) => setState(() => _syncDeletions = value),
                title: const Text('同步删除记录'),
                subtitle: const Text('通过带时间的墓碑避免已删除内容在其他设备复活'),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    _error!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  FilledButton.icon(
                    onPressed: _busy ? null : _save,
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('保存设置'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _test,
                    icon: const Icon(Icons.network_check_rounded),
                    label: const Text('测试当前配置'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _busy || !_enabled ? null : _sync,
                    icon: syncing
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync_rounded),
                    label: Text(syncing ? '正在同步…' : '立即同步'),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.cloud_done_outlined),
                  title: Text('本地同步版本 ${widget.manager.revision}'),
                  subtitle: Text(
                    widget.manager.lastSyncedAt == null
                        ? '本次启动还没有成功同步'
                        : '最近同步：${widget.manager.lastSyncedAt!.toLocal()}',
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '多设备同时写入不是实时协作服务。同步采用记录时间与版本号合并，'
                '建议在另一台设备修改前先同步一次。',
                style: theme.textTheme.bodySmall?.copyWith(height: 1.6),
              ),
            ],
          );
        },
      ),
    );
  }
}
