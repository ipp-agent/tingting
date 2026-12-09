import 'package:flutter/material.dart';

import '../services/settings_store.dart';
import '../sources/source.dart';
import 'app_scope.dart';
import 'book_detail_page.dart';
import 'import_dialog.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({Key? key}) : super(key: key);

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late SettingsStore _settings;
  bool _initialized = false;

  final TextEditingController _bili = TextEditingController();
  final TextEditingController _webdavUrl = TextEditingController();
  final TextEditingController _webdavUser = TextEditingController();
  final TextEditingController _webdavPass = TextEditingController();
  final TextEditingController _localPath = TextEditingController();
  final TextEditingController _newFeed = TextEditingController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _settings = AppScope.of(context).settings;
    _bili.text = _settings.biliSessData;
    _webdavUrl.text = _settings.webdavUrl;
    _webdavUser.text = _settings.webdavUser;
    _webdavPass.text = _settings.webdavPassword;
    _localPath.text = _settings.localPath;
    _initialized = true;
  }

  @override
  void dispose() {
    _bili.dispose();
    _webdavUrl.dispose();
    _webdavUser.dispose();
    _webdavPass.dispose();
    _localPath.dispose();
    _newFeed.dispose();
    super.dispose();
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _import() async {
    final app = AppScope.of(context);
    final input = await showImportDialog(context);
    if (input == null || input.isEmpty) return;
    try {
      final book = await app.importLink(input);
      if (book == null) {
        _toast('没有数据源能识别这个链接');
        return;
      }
      // ignore: use_build_context_synchronously
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (BuildContext context) => BookDetailPage(book: book),
        ),
      );
    } catch (error) {
      _toast('导入失败：$error');
    }
  }

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
        child: Text(
          title,
          style: Theme.of(context).textTheme.titleMedium,
        ),
      );

  Widget _field(
    String label,
    TextEditingController controller, {
    bool obscure = false,
    String? helper,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: TextField(
        controller: controller,
        obscureText: obscure,
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('设置与数据源'),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.add_link),
            tooltip: '导入链接',
            onPressed: _import,
          ),
        ],
      ),
      body: ListView(
        children: <Widget>[
          _section('已注册数据源'),
          ...app.sources.map((ContentSource source) {
            final enabled = app.settings.isEnabled(source.id);
            return SwitchListTile(
              value: enabled,
              title: Text(source.name),
              subtitle: Text(source.description),
              secondary: Icon(
                source.supportsImport
                    ? Icons.link
                    : (source.supportsSearch ? Icons.search : Icons.folder),
              ),
              onChanged: (bool value) =>
                  app.settings.setSourceEnabled(source.id, value),
            );
          }),
          _section('哔哩哔哩'),
          _field(
            'SESSDATA（可选）',
            _bili,
            obscure: true,
            helper: '只用于读取你自己账号已有的清晰度；不绕过大会员限制。',
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () async {
                  await _settings.setBiliSessData(_bili.text);
                  _toast('B 站设置已保存');
                },
                child: const Text('保存'),
              ),
            ),
          ),
          _section('WebDAV / NAS'),
          _field('WebDAV 地址', _webdavUrl, helper: '例如 https://nas.example.com/dav/'),
          _field('用户名', _webdavUser),
          _field('密码', _webdavPass, obscure: true),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () async {
                  await _settings.setWebdav(
                    _webdavUrl.text,
                    _webdavUser.text,
                    _webdavPass.text,
                  );
                  _toast('WebDAV 设置已保存');
                },
                child: const Text('保存'),
              ),
            ),
          ),
          _section('本地音频目录'),
          _field(
            '目录路径',
            _localPath,
            helper: '桌面端填写绝对路径；手机端受系统权限限制。',
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () async {
                  await _settings.setLocalPath(_localPath.text);
                  _toast('本地目录已保存');
                },
                child: const Text('保存'),
              ),
            ),
          ),
          _section('自定义 RSS 订阅'),
          ..._settings.customFeeds.map((String feed) {
            return ListTile(
              title: Text(
                feed,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _settings.removeCustomFeed(feed),
              ),
            );
          }),
          _field('RSS 地址', _newFeed, helper: '公开音频 RSS，例如 .xml / .rss'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () async {
                  await _settings.addCustomFeed(_newFeed.text);
                  _newFeed.clear();
                  _toast('RSS 已添加');
                },
                child: const Text('添加'),
              ),
            ),
          ),
          _section('说明'),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              '本应用不内置任何音频内容，只负责播放与数据源管理。'
              '请只接入你有权访问的内容，并遵守各站点的服务条款。'
              '红果数据源不解密、不绕过 VIP / DRM。',
              style: TextStyle(color: Colors.grey),
            ),
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}
