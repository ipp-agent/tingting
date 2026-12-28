import 'dart:convert';

import 'package:crypto/crypto.dart';

typedef PluginPrefGetter = Future<String?> Function(
  String sourceId,
  String key,
);
typedef PluginPrefSetter = Future<void> Function(
  String sourceId,
  String key,
  String? value,
);
typedef PluginLogWriter = Future<void> Function(
  String sourceId,
  String level,
  String message,
);

/// JS 可调用的窄宿主接口，不提供文件、进程或平台通道访问。
class JsPluginHost {
  const JsPluginHost({this.readPref, this.writePref, this.writeLog});

  final PluginPrefGetter? readPref;
  final PluginPrefSetter? writePref;
  final PluginLogWriter? writeLog;

  Future<dynamic> dispatch(
    String method, {
    String sourceId = '',
    dynamic arguments,
  }) async {
    switch (method) {
      case 'getPref':
        final _KeyArgs args = _KeyArgs(arguments);
        final PluginPrefGetter? read = readPref;
        return read == null ? null : await read(sourceId, args.key);
      case 'setPref':
        final _ValueArgs args = _ValueArgs(arguments);
        await writePref?.call(sourceId, args.key, args.value);
        return null;
      case 'log':
        final Map<String, dynamic> args = _map(arguments);
        await writeLog?.call(
          sourceId,
          '${args['level'] ?? 'info'}',
          '${args['message'] ?? ''}',
        );
        return null;
      case 'base64':
      case 'base64Encode':
        return base64Encode(utf8.encode('${arguments ?? ''}'));
      case 'base64Decode':
        return utf8.decode(base64Decode('${arguments ?? ''}'));
      case 'md5':
        return md5.convert(utf8.encode('${arguments ?? ''}')).toString();
      case 'sha256':
        return sha256.convert(utf8.encode('${arguments ?? ''}')).toString();
      default:
        throw UnsupportedError('插件宿主不支持方法：$method');
    }
  }

  static Map<String, dynamic> _map(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map(
        (dynamic key, dynamic item) => MapEntry<String, dynamic>('$key', item),
      );
    }
    throw const FormatException('宿主参数必须是对象');
  }
}

class _KeyArgs {
  _KeyArgs(dynamic value) : key = '${JsPluginHost._map(value)['key'] ?? ''}' {
    if (key.isEmpty) throw const FormatException('缺少 pref key');
  }

  final String key;
}

class _ValueArgs {
  _ValueArgs(dynamic value)
    : key = '${JsPluginHost._map(value)['key'] ?? ''}',
      value = JsPluginHost._map(value)['value']?.toString() {
    if (key.isEmpty) throw const FormatException('缺少 pref key');
  }

  final String key;
  final String? value;
}
