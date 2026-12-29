import 'package:material_ui/material_ui.dart';

import '../services/storage_account_store.dart';

typedef StorageConnectionTester = Future<void> Function(StorageAccount account);

/// 多账号 WebDAV 管理页；依赖显式注入，不读取全局 AppController。
class StorageAccountsPage extends StatefulWidget {
  const StorageAccountsPage({
    super.key,
    required this.store,
    required this.connectionTester,
  });

  final StorageAccountStore store;
  final StorageConnectionTester connectionTester;

  @override
  State<StorageAccountsPage> createState() => _StorageAccountsPageState();
}

class _StorageAccountsPageState extends State<StorageAccountsPage> {
  Future<void> _edit([StorageAccount? account]) async {
    final StorageAccount? result = await showDialog<StorageAccount>(
      context: context,
      builder: (BuildContext context) => _StorageAccountEditor(
        account: account,
        connectionTester: widget.connectionTester,
      ),
    );
    if (result == null || !mounted) return;
    final String? error = await widget.store.save(result);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(error ?? '账号已保存')));
  }

  Future<void> _delete(StorageAccount account) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text('删除「${account.name}」？'),
        content: const Text('只会删除此账号配置，不会删除网盘文件。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed == true) await widget.store.delete(account.id);
  }

  Future<void> _test(StorageAccount account) async {
    try {
      await widget.connectionTester(account);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('「${account.name}」连接成功')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('连接失败：${_errorText(error)}')));
    }
  }

  static String _errorText(Object error) {
    final String value = error.toString();
    return value.startsWith('Exception: ') ? value.substring(11) : value;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('WebDAV 账号'),
        actions: <Widget>[
          IconButton(
            tooltip: '新增账号',
            icon: const Icon(Icons.add_rounded),
            onPressed: _edit,
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: widget.store,
        builder: (BuildContext context, Widget? child) {
          final List<StorageAccount> accounts = widget.store.accounts;
          if (accounts.isEmpty) {
            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Icon(Icons.cloud_outlined, size: 52),
                    const SizedBox(height: 16),
                    const Text('还没有 WebDAV 账号'),
                    const SizedBox(height: 8),
                    const Text(
                      '添加账号并测试连接后，就可以按账号和目录浏览音频。',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: _edit,
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('新增账号'),
                    ),
                  ],
                ),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            itemCount: accounts.length + 1,
            separatorBuilder: (BuildContext context, int index) =>
                const SizedBox(height: 10),
            itemBuilder: (BuildContext context, int index) {
              if (index == accounts.length) {
                return OutlinedButton.icon(
                  onPressed: _edit,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('新增账号'),
                );
              }
              final StorageAccount account = accounts[index];
              return Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              account.name,
                              style: Theme.of(context).textTheme.titleMedium,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Switch(
                            value: account.enabled,
                            onChanged: (bool value) =>
                                widget.store.setEnabled(account.id, value),
                          ),
                        ],
                      ),
                      Text(
                        account.url,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (account.rootPath.trim().isNotEmpty)
                        Text(
                          '根目录：${account.rootPath}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 4,
                        runSpacing: 0,
                        children: <Widget>[
                          TextButton.icon(
                            onPressed: () => _test(account),
                            icon: const Icon(Icons.network_check_rounded),
                            label: const Text('测试连接'),
                          ),
                          TextButton.icon(
                            onPressed: () => _edit(account),
                            icon: const Icon(Icons.edit_outlined),
                            label: const Text('编辑'),
                          ),
                          TextButton.icon(
                            onPressed: () => _delete(account),
                            icon: const Icon(Icons.delete_outline_rounded),
                            label: const Text('删除'),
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

class _StorageAccountEditor extends StatefulWidget {
  const _StorageAccountEditor({
    required this.account,
    required this.connectionTester,
  });

  final StorageAccount? account;
  final StorageConnectionTester connectionTester;

  @override
  State<_StorageAccountEditor> createState() => _StorageAccountEditorState();
}

class _StorageAccountEditorState extends State<_StorageAccountEditor> {
  late final TextEditingController _name = TextEditingController(
    text: widget.account?.name ?? '',
  );
  late final TextEditingController _url = TextEditingController(
    text: widget.account?.url ?? '',
  );
  late final TextEditingController _username = TextEditingController(
    text: widget.account?.username ?? '',
  );
  late final TextEditingController _password = TextEditingController(
    text: widget.account?.password ?? '',
  );
  late final TextEditingController _rootPath = TextEditingController(
    text: widget.account?.rootPath ?? '',
  );
  bool _busy = false;
  String? _message;
  bool _connected = false;

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    _username.dispose();
    _password.dispose();
    _rootPath.dispose();
    super.dispose();
  }

  StorageAccount _candidate() => StorageAccount(
    id: widget.account?.id ?? 'webdav-${DateTime.now().microsecondsSinceEpoch}',
    name: _name.text.trim(),
    url: _url.text.trim(),
    username: _username.text,
    password: _password.text,
    rootPath: _rootPath.text.trim(),
    enabled: widget.account?.enabled ?? true,
    updatedAt: DateTime.now(),
  );

  Future<void> _run({required bool save}) async {
    final StorageAccount account = _candidate();
    final String? validation = account.validate();
    if (validation != null) {
      setState(() {
        _message = validation;
        _connected = false;
      });
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
      _connected = false;
    });
    try {
      // 即使刚刚手动测试成功，保存时仍对当前表单重新执行 PROPFIND。
      await widget.connectionTester(account);
      if (!mounted) return;
      if (save) {
        Navigator.pop(context, account);
        return;
      }
      setState(() {
        _connected = true;
        _message = '连接成功，可以保存';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _connected = false;
        _message = '连接失败：${_StorageAccountsPageState._errorText(error)}';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.account == null ? '新增 WebDAV 账号' : '编辑 WebDAV 账号'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              TextField(
                controller: _name,
                enabled: !_busy,
                decoration: const InputDecoration(labelText: '账号名称'),
              ),
              TextField(
                controller: _url,
                enabled: !_busy,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'WebDAV 地址',
                  hintText: 'https://nas.example.com/dav',
                ),
              ),
              TextField(
                controller: _username,
                enabled: !_busy,
                decoration: const InputDecoration(labelText: '用户名（可选）'),
              ),
              TextField(
                controller: _password,
                enabled: !_busy,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                decoration: const InputDecoration(labelText: '密码（可选）'),
              ),
              TextField(
                controller: _rootPath,
                enabled: !_busy,
                decoration: const InputDecoration(
                  labelText: '根目录（可选）',
                  hintText: '/有声书',
                ),
              ),
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    _message!,
                    style: TextStyle(
                      color: _connected
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : () => _run(save: false),
          child: const Text('测试连接'),
        ),
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _busy ? null : () => _run(save: true),
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('保存'),
        ),
      ],
    );
  }
}
