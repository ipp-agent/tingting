import 'package:material_ui/material_ui.dart';

import '../services/app_mcp_service.dart';

/// MCP 服务设置；服务生命周期由外部主控制器持有，本页只负责配置和启停。
class McpSettingsPage extends StatefulWidget {
  const McpSettingsPage({super.key, required this.service});

  final AppMcpService service;

  @override
  State<McpSettingsPage> createState() => _McpSettingsPageState();
}

class _McpSettingsPageState extends State<McpSettingsPage> {
  late final TextEditingController _port = TextEditingController(
    text: '${widget.service.settings.value.port}',
  );
  late final TextEditingController _token = TextEditingController(
    text: widget.service.settings.value.token,
  );
  bool _busy = false;

  @override
  void dispose() {
    _port.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<bool> _save({bool showConfirmation = true}) async {
    final int? port = int.tryParse(_port.text.trim());
    if (port == null) {
      _message('端口必须是 0–65535 之间的整数');
      return false;
    }
    try {
      await widget.service.settings.save(port: port, token: _token.text);
      if (!mounted) return false;
      setState(() {});
      if (showConfirmation) _message('MCP 配置已保存，服务未自动启动');
      return true;
    } catch (error) {
      if (mounted) _message(_errorText(error));
      return false;
    }
  }

  Future<void> _setRunning(bool start) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (start) {
        if (!await _save(showConfirmation: false)) return;
        await widget.service.start();
      } else {
        await widget.service.stop();
      }
    } catch (error) {
      if (mounted) _message('${start ? '启动' : '停止'}失败：${_errorText(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  static String _errorText(Object error) {
    final String value = error.toString();
    return value.startsWith('Exception: ') ? value.substring(11) : value;
  }

  static String _statusText(AppMcpServiceStatus status) {
    switch (status) {
      case AppMcpServiceStatus.stopped:
        return '已停止';
      case AppMcpServiceStatus.starting:
        return '正在启动';
      case AppMcpServiceStatus.running:
        return '运行中';
      case AppMcpServiceStatus.stopping:
        return '正在停止';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('MCP 应用控制')),
      body: ValueListenableBuilder<AppMcpState>(
        valueListenable: widget.service.state,
        builder: (BuildContext context, AppMcpState state, Widget? child) {
          final bool editable =
              state.status == AppMcpServiceStatus.stopped && !_busy;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: <Widget>[
              Card(
                margin: EdgeInsets.zero,
                child: Column(
                  children: <Widget>[
                    SwitchListTile(
                      title: const Text('启用 MCP 服务'),
                      subtitle: Text(_statusText(state.status)),
                      value: state.status != AppMcpServiceStatus.stopped,
                      onChanged: _busy || state.busy ? null : _setRunning,
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                      child: Column(
                        children: <Widget>[
                          TextField(
                            controller: _port,
                            enabled: editable,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: '监听端口',
                              hintText: '8765',
                              helperText: '0 表示由系统自动分配；常规使用 1–65535',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 16),
                          TextField(
                            controller: _token,
                            enabled: editable,
                            obscureText: true,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: const InputDecoration(
                              labelText: 'Bearer token（可选）',
                              helperText: '留空则不要求鉴权；不能包含空格或控制字符',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerRight,
                            child: OutlinedButton.icon(
                              onPressed: editable ? () => _save() : null,
                              icon: const Icon(Icons.save_outlined),
                              label: const Text('保存配置'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '实际监听状态',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 12),
                      _stateRow('状态', _statusText(state.status)),
                      _stateRow('绑定地址', state.address ?? '未绑定'),
                      _stateRow('MCP 端点', state.endpoint ?? '未监听'),
                      _stateRow(
                        '访问令牌',
                        widget.service.settings.value.token.isEmpty
                            ? '未配置'
                            : '已配置',
                      ),
                      if (state.error != null) ...<Widget>[
                        const SizedBox(height: 12),
                        Text(
                          '最近错误',
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        const SizedBox(height: 4),
                        SelectableText(
                          state.error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                '服务只监听 127.0.0.1，不会绑定 0.0.0.0，也不会随应用或保存配置自动启动。'
                '客户端向显示的 /mcp 端点发送 HTTP JSON-RPC；配置令牌后须使用 Authorization: Bearer <token>。',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _stateRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 76,
            child: Text(label, style: Theme.of(context).textTheme.bodySmall),
          ),
          Expanded(child: SelectableText(value)),
        ],
      ),
    );
  }
}
