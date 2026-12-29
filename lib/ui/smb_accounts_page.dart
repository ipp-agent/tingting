import 'package:material_ui/material_ui.dart';

import '../services/smb_account_store.dart';
import '../sources/smb_source.dart';

typedef SmbConnectionTester = Future<void> Function(SmbAccount account);
typedef SmbShareLister = Future<List<String>> Function(SmbAccount account);

/// 多账号 SMB 管理页；依赖显式注入，不读取全局状态。
class SmbAccountsPage extends StatefulWidget {
  const SmbAccountsPage({
    super.key,
    required this.store,
    required this.connectionTester,
    required this.shareLister,
  });

  factory SmbAccountsPage.fromSource({
    Key? key,
    required SmbAccountStore store,
    required SmbSource source,
  }) {
    return SmbAccountsPage(
      key: key,
      store: store,
      connectionTester: source.testConnection,
      shareLister: source.listShares,
    );
  }

  final SmbAccountStore store;
  final SmbConnectionTester connectionTester;
  final SmbShareLister shareLister;

  @override
  State<SmbAccountsPage> createState() => _SmbAccountsPageState();
}

class _SmbAccountsPageState extends State<SmbAccountsPage> {
  Future<void> _edit([SmbAccount? account]) async {
    final SmbAccount? result = await showDialog<SmbAccount>(
      context: context,
      builder: (BuildContext context) => _SmbAccountEditor(
        account: account,
        connectionTester: widget.connectionTester,
        shareLister: widget.shareLister,
      ),
    );
    if (result == null || !mounted) return;
    final String? error = await widget.store.save(result);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(error ?? 'SMB 账号已保存')));
  }

  Future<void> _delete(SmbAccount account) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text('删除「${account.name}」？'),
        content: const Text('只会删除此账号配置，不会删除 SMB 共享中的文件。'),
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

  Future<void> _test(SmbAccount account) async {
    try {
      await widget.connectionTester(account);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('「${account.name}」连接成功')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('连接失败：${_errorText(error, account)}')),
      );
    }
  }

  static String _errorText(Object error, SmbAccount account) {
    final String value = account.redact(error.toString());
    return value.startsWith('Exception: ') ? value.substring(11) : value;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('SMB 账号'),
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
          final List<SmbAccount> accounts = widget.store.accounts;
          if (accounts.isEmpty) {
            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Icon(Icons.dns_outlined, size: 52),
                    const SizedBox(height: 16),
                    const Text('还没有 SMB 账号'),
                    const SizedBox(height: 8),
                    const Text(
                      '添加主机并选择共享；当前目录测试成功后才能保存。',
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
              final SmbAccount account = accounts[index];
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
                        '${account.host} / ${account.share}',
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

class _SmbAccountEditor extends StatefulWidget {
  const _SmbAccountEditor({
    required this.account,
    required this.connectionTester,
    required this.shareLister,
  });

  final SmbAccount? account;
  final SmbConnectionTester connectionTester;
  final SmbShareLister shareLister;

  @override
  State<_SmbAccountEditor> createState() => _SmbAccountEditorState();
}

class _SmbAccountEditorState extends State<_SmbAccountEditor> {
  late final TextEditingController _name = TextEditingController(
    text: widget.account?.name ?? '',
  );
  late final TextEditingController _host = TextEditingController(
    text: widget.account?.host ?? '',
  );
  late final TextEditingController _domain = TextEditingController(
    text: widget.account?.domain ?? '',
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
  late String _share = widget.account?.share ?? '';
  late List<String> _shares = <String>[if (_share.isNotEmpty) _share];
  bool _busy = false;
  bool _connected = false;
  String? _message;
  int _shareRevision = 0;

  @override
  void initState() {
    super.initState();
    for (final TextEditingController controller in _credentialsAndPaths) {
      controller.addListener(_invalidateConnectionTest);
    }
  }

  List<TextEditingController> get _credentialsAndPaths =>
      <TextEditingController>[
        _name,
        _host,
        _domain,
        _username,
        _password,
        _rootPath,
      ];

  void _invalidateConnectionTest() {
    if (!mounted || !_connected) return;
    setState(() {
      _connected = false;
      _message = '配置已修改，请重新测试连接';
    });
  }

  @override
  void dispose() {
    for (final TextEditingController controller in _credentialsAndPaths) {
      controller.dispose();
    }
    super.dispose();
  }

  SmbAccount _candidate() => SmbAccount(
    id: widget.account?.id ?? 'smb-${DateTime.now().microsecondsSinceEpoch}',
    name: _name.text.trim(),
    host: _host.text.trim(),
    domain: _domain.text.trim(),
    username: _username.text.trim(),
    password: _password.text,
    share: _share.trim(),
    rootPath: _rootPath.text.trim(),
    enabled: widget.account?.enabled ?? true,
  );

  Future<void> _loadShares() async {
    final SmbAccount account = _candidate();
    final String? validation = account.validate(requireShare: false);
    if (validation != null) {
      setState(() {
        _connected = false;
        _message = validation;
      });
      return;
    }
    setState(() {
      _busy = true;
      _connected = false;
      _message = null;
    });
    try {
      final List<String> shares = await widget.shareLister(account);
      if (!mounted) return;
      setState(() {
        _shares = shares;
        if (!_shares.contains(_share)) {
          _share = _shares.length == 1 ? _shares.single : '';
        }
        _shareRevision++;
        _message = _shares.isEmpty ? '没有发现可用共享' : '请选择共享，然后测试连接';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = '读取共享失败：${_SmbAccountsPageState._errorText(error, account)}';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _test() async {
    final SmbAccount account = _candidate();
    final String? validation = account.validate();
    if (validation != null) {
      setState(() {
        _connected = false;
        _message = validation;
      });
      return;
    }
    setState(() {
      _busy = true;
      _connected = false;
      _message = null;
    });
    try {
      await widget.connectionTester(account);
      if (!mounted) return;
      setState(() {
        _connected = true;
        _message = '当前共享和目录连接成功，可以保存';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _connected = false;
        _message = '连接失败：${_SmbAccountsPageState._errorText(error, account)}';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _save() {
    if (!_connected || _busy) return;
    final SmbAccount account = _candidate();
    final String? validation = account.validate();
    if (validation != null) {
      setState(() => _message = validation);
      return;
    }
    Navigator.pop(context, account);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      title: Text(widget.account == null ? '新增 SMB 账号' : '编辑 SMB 账号'),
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
                controller: _host,
                enabled: !_busy,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: '主机名或 IP',
                  hintText: '192.168.1.10 或 nas.local',
                ),
              ),
              TextField(
                controller: _domain,
                enabled: !_busy,
                decoration: const InputDecoration(labelText: '域（可选）'),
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
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                key: ValueKey<int>(_shareRevision),
                initialValue: _share.isEmpty ? null : _share,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'SMB 共享'),
                hint: const Text('先读取共享列表'),
                items: _shares
                    .map(
                      (String share) => DropdownMenuItem<String>(
                        value: share,
                        child: Text(share, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: _busy
                    ? null
                    : (String? value) {
                        setState(() {
                          _share = value ?? '';
                          _connected = false;
                          _message = '共享已修改，请重新测试连接';
                        });
                      },
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _busy ? null : _loadShares,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('读取共享列表'),
              ),
              TextField(
                controller: _rootPath,
                enabled: !_busy,
                decoration: const InputDecoration(
                  labelText: '共享内根目录（可选）',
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
      actionsOverflowDirection: VerticalDirection.up,
      actions: <Widget>[
        TextButton(onPressed: _busy ? null : _test, child: const Text('测试连接')),
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _busy || !_connected ? null : _save,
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
