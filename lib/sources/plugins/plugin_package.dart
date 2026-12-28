import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

class PluginPackageException implements Exception {
  const PluginPackageException(this.message);

  final String message;

  @override
  String toString() => 'PluginPackageException: $message';
}

class PluginPackageLimits {
  const PluginPackageLimits({
    this.maxArchiveBytes = 16 * 1024 * 1024,
    this.maxTotalUncompressedBytes = 32 * 1024 * 1024,
    this.maxFiles = 256,
    this.maxScripts = 32,
  });

  final int maxArchiveBytes;
  final int maxTotalUncompressedBytes;
  final int maxFiles;
  final int maxScripts;
}

class PluginManifest {
  const PluginManifest({
    required this.name,
    required this.version,
    required this.scripts,
    this.author = '',
    this.description = '',
  });

  final String name;
  final String version;
  final List<String> scripts;
  final String author;
  final String description;

  /// 名称是 ZIP 格式里的唯一标识；哈希后的 id 可安全用于目录和源 id 前缀。
  String get id {
    final String digest = sha256.convert(utf8.encode(name)).toString();
    return 'plugin_${digest.substring(0, 20)}';
  }

  factory PluginManifest.fromJson(Map<String, dynamic> json) {
    final dynamic rawScripts = json['scripts'];
    if (rawScripts is! List) {
      throw const PluginPackageException('manifest.json 的 scripts 必须是数组');
    }
    final List<String> scripts = <String>[];
    for (final dynamic item in rawScripts) {
      if (item is! String || item.trim().isEmpty) {
        throw const PluginPackageException('manifest.json 的 scripts 含有无效路径');
      }
      scripts.add(item.trim());
    }
    final String name = '${json['name'] ?? ''}'.trim();
    final String version = '${json['version'] ?? ''}'.trim();
    if (name.isEmpty) {
      throw const PluginPackageException('manifest.json 缺少 name');
    }
    if (version.isEmpty) {
      throw const PluginPackageException('manifest.json 缺少 version');
    }
    if (scripts.isEmpty) {
      throw const PluginPackageException('manifest.json 至少要声明一个 JS 脚本');
    }
    return PluginManifest(
      name: name,
      version: version,
      scripts: List<String>.unmodifiable(scripts),
      author: '${json['author'] ?? ''}'.trim(),
      description: '${json['description'] ?? ''}'.trim(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'version': version,
    'scripts': scripts,
    'author': author,
    'description': description,
  };
}

class PluginScript {
  const PluginScript({required this.path, required this.code});

  /// ZIP 内经过校验的完整相对路径，仅用于错误定位和 sourceUrl。
  final String path;
  final String code;
}

class PluginPackage {
  const PluginPackage({
    required this.manifest,
    required this.scripts,
    required this.archiveBytes,
    required this.hasManifest,
    this.warning,
  });

  final PluginManifest manifest;
  final List<PluginScript> scripts;
  final Uint8List archiveBytes;
  final bool hasManifest;

  /// 非空时必须在管理界面展示，例如无 manifest 时的脚本顺序提示。
  final String? warning;

  String get id => manifest.id;

  static PluginPackage fromZip(
    List<int> bytes, {
    String? fileName,
    PluginPackageLimits limits = const PluginPackageLimits(),
  }) {
    if (bytes.isEmpty) {
      throw const PluginPackageException('ZIP 文件为空');
    }
    if (bytes.length > limits.maxArchiveBytes) {
      throw const PluginPackageException('ZIP 文件超过大小限制');
    }

    final Archive archive;
    try {
      // 不在此处 verify：verify 会先解压全部文件，绕过解压大小预检。
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (error) {
      throw PluginPackageException('ZIP 解析失败：$error');
    }
    if (archive.files.length > limits.maxFiles) {
      throw PluginPackageException('ZIP 条目超过 ${limits.maxFiles} 个上限');
    }

    final Map<String, ArchiveFile> files = <String, ArchiveFile>{};
    int declaredTotal = 0;
    for (final ArchiveFile file in archive.files) {
      if (file.isSymbolicLink || file.mode & 0xF000 == 0xA000) {
        throw PluginPackageException('ZIP 不允许符号链接：${file.name}');
      }
      final String path = _safePath(file.name);
      final int fileType = file.mode & 0xF000;
      final bool directory =
          !file.isFile && (file.name.endsWith('/') || fileType == 0x4000);
      if (!file.isFile && !directory) {
        throw PluginPackageException('ZIP 含有不支持的条目类型：${file.name}');
      }
      if (directory) continue;
      if (file.size < 0) {
        throw PluginPackageException('ZIP 条目大小无效：$path');
      }
      declaredTotal += file.size;
      if (declaredTotal > limits.maxTotalUncompressedBytes) {
        throw PluginPackageException(
          'ZIP 解压后超过 ${limits.maxTotalUncompressedBytes} 字节上限',
        );
      }
      if (files.containsKey(path)) {
        throw PluginPackageException('ZIP 含有重复路径：$path');
      }
      files[path] = file;
    }

    final String? rootManifest = files.containsKey('manifest.json')
        ? 'manifest.json'
        : null;
    final List<String> nestedManifests = files.keys
        .where(
          (String path) =>
              path.split('/').length == 2 && path.endsWith('/manifest.json'),
        )
        .toList();
    final List<String> deepManifests = files.keys
        .where(
          (String path) =>
              path.split('/').length > 2 && path.endsWith('/manifest.json'),
        )
        .toList();
    if (rootManifest == null && deepManifests.isNotEmpty) {
      throw const PluginPackageException('manifest.json 只能位于根目录或一层目录中');
    }
    if (rootManifest == null && nestedManifests.length > 1) {
      throw const PluginPackageException('ZIP 中存在多个一层目录 manifest，无法确定插件');
    }

    int actualReadTotal = 0;
    List<int> readBytes(String path) {
      final dynamic content = files[path]!.content;
      if (content is! List<int>) {
        throw PluginPackageException('无法读取 ZIP 条目：$path');
      }
      actualReadTotal += content.length;
      if (actualReadTotal > limits.maxTotalUncompressedBytes) {
        throw const PluginPackageException('ZIP 实际解压大小超过限制');
      }
      return content;
    }

    String readText(String path) {
      try {
        return utf8.decode(readBytes(path));
      } on FormatException {
        throw PluginPackageException('文本条目不是有效 UTF-8：$path');
      }
    }

    final String? manifestPath =
        rootManifest ??
        (nestedManifests.isEmpty ? null : nestedManifests.single);
    final bool hasManifest = manifestPath != null;
    final String rootPrefix = manifestPath != null && manifestPath.contains('/')
        ? '${manifestPath.substring(0, manifestPath.lastIndexOf('/'))}/'
        : '';

    late final PluginManifest manifest;
    late final List<String> scriptPaths;
    String? warning;
    if (hasManifest) {
      final dynamic decoded;
      try {
        decoded = jsonDecode(readText(manifestPath));
      } on FormatException catch (error) {
        throw PluginPackageException('manifest.json 格式错误：$error');
      }
      if (decoded is! Map<String, dynamic>) {
        throw const PluginPackageException('manifest.json 必须是 JSON 对象');
      }
      manifest = PluginManifest.fromJson(decoded);
      if (manifest.scripts.length > limits.maxScripts) {
        throw PluginPackageException('JS 脚本超过 ${limits.maxScripts} 个上限');
      }
      final Set<String> seen = <String>{};
      scriptPaths = <String>[];
      for (final String declaredPath in manifest.scripts) {
        final String relative = _safePath(declaredPath);
        if (!relative.toLowerCase().endsWith('.js')) {
          throw PluginPackageException('scripts 只能引用 JS 文件：$declaredPath');
        }
        final String fullPath = '$rootPrefix$relative';
        if (!files.containsKey(fullPath)) {
          throw PluginPackageException('scripts 引用的文件不存在：$declaredPath');
        }
        if (!seen.add(fullPath)) {
          throw PluginPackageException('scripts 重复引用：$declaredPath');
        }
        scriptPaths.add(fullPath);
      }
    } else {
      scriptPaths = files.keys
          .where((String path) => path.toLowerCase().endsWith('.js'))
          .toList();
      scriptPaths.sort((String a, String b) {
        final String aName = a.substring(a.lastIndexOf('/') + 1).toLowerCase();
        final String bName = b.substring(b.lastIndexOf('/') + 1).toLowerCase();
        final int byName = aName.compareTo(bName);
        return byName != 0 ? byName : a.compareTo(b);
      });
      if (scriptPaths.length > limits.maxScripts) {
        throw PluginPackageException('JS 脚本超过 ${limits.maxScripts} 个上限');
      }
      final String fallbackName = _fallbackName(fileName);
      manifest = PluginManifest(
        name: fallbackName,
        version: '0.0.0',
        scripts: List<String>.unmodifiable(scriptPaths),
      );
      warning = '未提供 manifest.json，已按 JS 文件名排序加载；请确认脚本依赖顺序。';
    }

    if (scriptPaths.isEmpty) {
      throw const PluginPackageException('插件包没有可加载的 JS 脚本');
    }
    final List<PluginScript> scripts = <PluginScript>[
      for (final String path in scriptPaths)
        PluginScript(path: path, code: readText(path)),
    ];
    return PluginPackage(
      manifest: manifest,
      scripts: List<PluginScript>.unmodifiable(scripts),
      archiveBytes: Uint8List.fromList(bytes),
      hasManifest: hasManifest,
      warning: warning,
    );
  }

  static String _fallbackName(String? fileName) {
    String value = (fileName ?? '').replaceAll('\\', '/').trim();
    value = value.substring(value.lastIndexOf('/') + 1);
    if (value.toLowerCase().endsWith('.zip')) {
      value = value.substring(0, value.length - 4);
    }
    value = value.trim();
    return value.isEmpty ? '未命名 ZIP 插件' : value;
  }

  static String _safePath(String raw) {
    if (raw.isEmpty || raw.contains('\u0000')) {
      throw const PluginPackageException('ZIP 含有空路径或 NUL 字符');
    }
    final String path = raw.replaceAll('\\', '/');
    if (path.startsWith('/') ||
        path.startsWith('//') ||
        RegExp(r'^[A-Za-z]:($|/)').hasMatch(path)) {
      throw PluginPackageException('ZIP 不允许绝对路径：$raw');
    }
    final List<String> parts = <String>[];
    final List<String> rawParts = path.split('/');
    for (int index = 0; index < rawParts.length; index++) {
      final String part = rawParts[index];
      if (part.isEmpty) {
        // 仅目录末尾的一个空段合法，双斜杠不自动修正。
        if (index == rawParts.length - 1 && path.endsWith('/')) continue;
        throw PluginPackageException('ZIP 路径格式无效：$raw');
      }
      if (part == '..') {
        throw PluginPackageException('ZIP 不允许路径穿越：$raw');
      }
      if (part != '.') parts.add(part);
    }
    if (parts.isEmpty) {
      throw PluginPackageException('ZIP 路径格式无效：$raw');
    }
    return parts.join('/');
  }
}
