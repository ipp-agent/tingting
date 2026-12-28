import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/services/plugin_store.dart';
import 'package:tingshu_app/sources/plugins/js_engine_adapter.dart';
import 'package:tingshu_app/sources/plugins/js_plugin_host.dart';
import 'package:tingshu_app/sources/plugins/plugin_package.dart';

Uint8List _zip(Map<String, String> entries) {
  final Archive archive = Archive();
  for (final MapEntry<String, String> entry in entries.entries) {
    final List<int> bytes = utf8.encode(entry.value);
    archive.addFile(ArchiveFile(entry.key, bytes.length, bytes));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive)!);
}

Uint8List _plugin(String name, String version, {String? code}) =>
    _zip(<String, String>{
      'manifest.json': jsonEncode(<String, dynamic>{
        'name': name,
        'version': version,
        'author': '测试作者',
        'description': '测试插件',
        'scripts': <String>['main.js'],
      }),
      'main.js': code ?? 'registerSource({id: "demo", name: "演示"});',
    });

Uint8List _symbolicLinkZip() {
  final Archive archive = Archive();
  final List<int> manifest = utf8.encode(
    jsonEncode(<String, dynamic>{
      'name': 'link',
      'version': '1',
      'scripts': <String>['main.js'],
    }),
  );
  archive.addFile(ArchiveFile('manifest.json', manifest.length, manifest));
  final List<int> script = utf8.encode('// main');
  archive.addFile(ArchiveFile('main.js', script.length, script));
  final List<int> target = utf8.encode('main.js');
  final ArchiveFile link = ArchiveFile('linked.js', target.length, target)
    ..mode = 0xA1FF;
  archive.addFile(link);
  final Uint8List bytes = Uint8List.fromList(ZipEncoder().encode(archive)!);
  // archive 的 encoder 固定写 MS-DOS creator；改为 UNIX 后 decoder 才会
  // 按 central directory 的 mode 识别符号链接。
  for (int index = 0; index + 46 <= bytes.length; index++) {
    if (bytes[index] == 0x50 &&
        bytes[index + 1] == 0x4B &&
        bytes[index + 2] == 0x01 &&
        bytes[index + 3] == 0x02) {
      bytes[index + 5] = 3;
    }
  }
  return bytes;
}

class _FakeEngine implements JsEngineAdapter {
  List<PluginScript> scripts = <PluginScript>[];
  JsPluginHost? host;
  bool disposed = false;

  @override
  Future<void> initialize(
    List<PluginScript> scripts, {
    required JsPluginHost host,
  }) async {
    this.scripts = scripts;
    this.host = host;
  }

  @override
  Future<List<JsSourceMetadata>> listSources() async => <JsSourceMetadata>[
    const JsSourceMetadata(
      id: 'demo',
      name: '演示源',
      methods: <String>{'search'},
    ),
  ];

  @override
  Future<dynamic> callSource(
    String sourceId,
    String method,
    Map<String, dynamic> arguments,
  ) async => null;

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PluginPackage', () {
    test('支持一层目录 manifest，并且只读取声明的 JS', () {
      final PluginPackage package = PluginPackage.fromZip(
        _zip(<String, String>{
          'bundle/manifest.json': jsonEncode(<String, dynamic>{
            'name': '套装',
            'version': '2.1.0',
            'author': '作者',
            'description': '说明',
            'scripts': <String>['js/20-second.js', 'main.js'],
          }),
          'bundle/js/20-second.js': '// second',
          'bundle/main.js': '// main',
          'bundle/never.bin': 'registerSource({id: "must_not_run"})',
        }),
      );
      expect(package.manifest.name, '套装');
      expect(package.manifest.author, '作者');
      expect(package.hasManifest, isTrue);
      expect(
        package.scripts.map((PluginScript script) => script.code),
        <String>['// second', '// main'],
      );
      expect(package.id, startsWith('plugin_'));
    });

    test('无 manifest 时按文件名排序，并提供 UI 警告', () {
      final PluginPackage package = PluginPackage.fromZip(
        _zip(<String, String>{'dir/c.js': 'c', 'b.js': 'b', 'a.js': 'a'}),
        fileName: '我的插件.zip',
      );
      expect(package.hasManifest, isFalse);
      expect(package.manifest.name, '我的插件');
      expect(
        package.scripts.map((PluginScript script) => script.code),
        <String>['a', 'b', 'c'],
      );
      expect(package.warning, contains('文件名排序'));
    });

    test('拒绝路径穿越、绝对路径和 Windows 盘符路径', () {
      for (final String path in <String>[
        '../outside.js',
        'folder/../../outside.js',
        '/absolute.js',
        'C:/absolute.js',
      ]) {
        expect(
          () => PluginPackage.fromZip(_zip(<String, String>{path: 'bad'})),
          throwsA(isA<PluginPackageException>()),
          reason: path,
        );
      }
      expect(
        () => PluginPackage.fromZip(
          _zip(<String, String>{
            'manifest.json': jsonEncode(<String, dynamic>{
              'name': 'bad',
              'version': '1',
              'scripts': <String>['../main.js'],
            }),
          }),
        ),
        throwsA(isA<PluginPackageException>()),
      );
    });

    test('拒绝 UNIX 符号链接样式条目', () {
      expect(
        () => PluginPackage.fromZip(_symbolicLinkZip()),
        throwsA(
          isA<PluginPackageException>().having(
            (PluginPackageException error) => error.message,
            'message',
            contains('符号链接'),
          ),
        ),
      );
    });

    test('限制条目数、解压总大小和脚本数', () {
      final Uint8List files = _zip(<String, String>{
        'a.js': 'aa',
        'b.js': 'bb',
      });
      expect(
        () => PluginPackage.fromZip(
          files,
          limits: const PluginPackageLimits(maxFiles: 1),
        ),
        throwsA(isA<PluginPackageException>()),
      );
      expect(
        () => PluginPackage.fromZip(
          files,
          limits: const PluginPackageLimits(maxTotalUncompressedBytes: 3),
        ),
        throwsA(isA<PluginPackageException>()),
      );
      expect(
        () => PluginPackage.fromZip(
          files,
          limits: const PluginPackageLimits(maxScripts: 1),
        ),
        throwsA(isA<PluginPackageException>()),
      );
    });
  });

  group('PluginStore', () {
    test('CRUD、同名升级、排序及状态全部持久化', () async {
      final Directory temp = await Directory.systemTemp.createTemp(
        'plugin_test',
      );
      addTearDown(() async {
        if (await temp.exists()) await temp.delete(recursive: true);
      });
      final PluginStore store = PluginStore(directory: temp);
      addTearDown(store.dispose);
      final PluginInstallation a = await store.importBytes(
        _plugin('A', '1.0.0'),
        fileName: 'a.zip',
      );
      await store.setEnabled(a.id, false);
      await store.setPref(a.id, 'demo', 'token', 'abc');
      await store.addLog(a.id, sourceId: 'demo', message: 'hello');
      final _FakeEngine engine = _FakeEngine();
      final PluginTestRecord tested = await store.testPlugin(
        a.id,
        () => engine,
      );
      expect(tested.success, isTrue);
      expect(engine.disposed, isTrue);

      final PluginInstallation b = await store.importBytes(
        _plugin('B', '1.0.0'),
        fileName: 'b.zip',
      );
      await store.reorder(0, 1);
      expect(
        store.plugins.map((PluginInstallation item) => item.manifest.name),
        <String>['B', 'A'],
      );
      await store.importBytes(_plugin('A', '2.0.0'), fileName: 'a-new.zip');
      expect(store.plugins, hasLength(2));
      expect(store.get(a.id)!.manifest.version, '2.0.0');
      expect(store.get(a.id)!.enabled, isFalse);
      expect(store.prefsFor(a.id, 'demo'), <String, String>{'token': 'abc'});
      expect(store.logsFor(a.id), hasLength(1));
      expect(store.testRecordsFor(a.id), hasLength(1));
      expect(
        await File('${temp.path}/packages/${a.id}/package.zip').exists(),
        isTrue,
      );
      expect(
        await File('${temp.path}/packages/${a.id}/manifest.json').exists(),
        isTrue,
      );

      final PluginStore restored = PluginStore(directory: temp);
      addTearDown(restored.dispose);
      await restored.ready;
      expect(
        restored.plugins.map((PluginInstallation item) => item.manifest.name),
        <String>['B', 'A'],
      );
      expect(restored.get(a.id)!.manifest.version, '2.0.0');
      expect(restored.get(a.id)!.enabled, isFalse);
      expect(await restored.getPref(a.id, 'demo', 'token'), 'abc');
      expect(restored.logsFor(a.id).single.message, 'hello');
      expect(restored.testRecordsFor(a.id).single.success, isTrue);

      await restored.clearLogs(a.id);
      expect(restored.logsFor(a.id), isEmpty);
      await restored.delete(b.id);
      expect(restored.plugins.single.id, a.id);
      final PluginStore afterDelete = PluginStore(directory: temp);
      addTearDown(afterDelete.dispose);
      await afterDelete.ready;
      expect(afterDelete.plugins.single.id, a.id);
    });

    test('支持 URL 导入和纯内存预览', () async {
      final Uint8List bytes = _plugin('URL', '1');
      final MockClient client = MockClient((http.Request request) async {
        expect(request.url.scheme, 'https');
        return http.Response.bytes(bytes, 200);
      });
      final PluginStore urlStore = PluginStore.inMemory(httpClient: client);
      addTearDown(urlStore.dispose);
      expect(urlStore.isPersistent, isFalse);
      final PluginInstallation imported = await urlStore.importUrl(
        'https://example.com/files/url-plugin.zip',
      );
      expect(imported.manifest.name, 'URL');
      expect(urlStore.plugins, hasLength(1));
    });
  });
}
