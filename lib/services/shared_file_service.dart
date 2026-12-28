import 'dart:async';

import 'package:flutter/services.dart';

class SharedFile {
  const SharedFile({required this.path, required this.name});

  final String path;
  final String name;
}

/// 接收 Android「打开方式 / 分享」传入的文件，并复制到应用缓存。
class SharedFileService {
  SharedFileService([MethodChannel? channel])
    : _channel =
          channel ?? const MethodChannel('com.tinghu.tingshu_app/shared_files');

  final MethodChannel _channel;

  Future<String?> takeInitialFile() =>
      _channel.invokeMethod<String>('takeInitialSharedFile');

  Future<SharedFile> cache(String uri) async {
    final Map<dynamic, dynamic>? result = await _channel
        .invokeMapMethod<dynamic, dynamic>('cacheSharedFile', <String, String>{
          'uri': uri,
        });
    final String path = result?['path'] as String? ?? '';
    if (path.isEmpty) throw PlatformException(code: 'empty_path');
    return SharedFile(
      path: path,
      name: result?['name'] as String? ?? 'shared-file',
    );
  }

  void listen(void Function(String uri) onFile) {
    _channel.setMethodCallHandler((MethodCall call) async {
      if (call.method != 'sharedFile') return null;
      final String uri = call.arguments as String? ?? '';
      if (uri.isNotEmpty) onFile(uri);
      return null;
    });
  }

  void dispose() => _channel.setMethodCallHandler(null);
}
