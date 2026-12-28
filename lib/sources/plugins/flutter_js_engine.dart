import 'dart:async';
import 'dart:convert';

import 'package:flutter_js/extensions/fetch.dart';
import 'package:flutter_js/flutter_js.dart';

import 'js_engine_adapter.dart';
import 'js_plugin_host.dart';
import 'plugin_package.dart';

/// flutter_js 的真实 QuickJS / JSCore 适配器。
///
/// 该文件刻意独立于模型与 Source：纯单元测试使用 JsEngineAdapter 假实现，
/// 只有主应用接入后才需要 flutter_js 依赖及对应平台运行库。
class FlutterJsEngine implements JsEngineAdapter {
  factory FlutterJsEngine({
    JavascriptRuntime? runtime,
    Duration timeout = const Duration(seconds: 20),
  }) => FlutterJsEngine._(runtime, timeout);

  FlutterJsEngine._(JavascriptRuntime? runtime, this._timeout)
    : _runtime = runtime ?? getJavascriptRuntime(xhr: false);

  final JavascriptRuntime _runtime;
  final Duration _timeout;
  Future<void> _queue = Future<void>.value();
  bool _initialized = false;
  bool _disposed = false;
  bool _fetchReady = false;

  @override
  Future<void> initialize(
    List<PluginScript> scripts, {
    required JsPluginHost host,
  }) {
    return _serial(() async {
      if (_initialized) throw StateError('JS 引擎已经初始化');
      _runtime.onMessage('__tingshuPluginHost', (dynamic raw) async {
        if (raw is! Map) throw const FormatException('宿主消息必须是对象');
        return host.dispatch(
          '${raw['method'] ?? ''}',
          sourceId: '${raw['sourceId'] ?? ''}',
          arguments: raw['arguments'],
        );
      });
      if (!_fetchReady) {
        // getJavascriptRuntime 的 xhr:true 没有等待 rootBundle；这里显式等待，
        // 确保插件首个 getString/getJson 调用时 fetch 已安装。
        await _runtime.enableFetch().timeout(_timeout);
        _fetchReady = true;
      }
      await _evaluate(_bootstrap, sourceUrl: 'plugin_host.js');
      for (final PluginScript script in scripts) {
        await _evaluate(script.code, sourceUrl: script.path);
      }
      _initialized = true;
    });
  }

  @override
  Future<List<JsSourceMetadata>> listSources() {
    return _serial(() async {
      _ensureReady();
      final dynamic decoded = _decode(await _evaluate('__listSources()'));
      if (decoded is! List) {
        throw const FormatException('__listSources 没有返回数组');
      }
      return List<JsSourceMetadata>.unmodifiable(
        decoded.map(
          (dynamic item) =>
              JsSourceMetadata.fromJson(Map<String, dynamic>.from(item as Map)),
        ),
      );
    });
  }

  @override
  Future<dynamic> callSource(
    String sourceId,
    String method,
    Map<String, dynamic> arguments,
  ) {
    return _serial(() async {
      _ensureReady();
      final String expression =
          '__call(${jsonEncode(sourceId)}, ${jsonEncode(method)}, '
          '${jsonEncode(jsonEncode(arguments))})';
      return _decode(await _evaluate(expression, sourceUrl: 'plugin_call.js'));
    });
  }

  Future<String> _evaluate(String code, {String? sourceUrl}) async {
    final JsEvalResult evaluated = await _runtime
        .evaluateAsync(code, sourceUrl: sourceUrl)
        .timeout(_timeout);
    if (evaluated.isError) throw Exception(evaluated.stringResult);
    _runtime.executePendingJob();
    final JsEvalResult resolved = await _runtime.handlePromise(
      evaluated,
      timeout: _timeout,
    );
    if (resolved.isError) throw Exception(resolved.stringResult);
    return resolved.stringResult;
  }

  static dynamic _decode(String text) {
    if (text.isEmpty || text == 'undefined' || text == 'null') return null;
    dynamic value = jsonDecode(text);
    // QuickJS 的 handlePromise 会再 stringify 一次已经由 __call 编码的
    // JSON 字符串。最多解两层，HTML 字符串保持为字符串，不构造 CSS DOM。
    if (value is String) {
      try {
        value = jsonDecode(value);
      } on FormatException {
        // 普通文本就是合法返回值。
      }
    }
    return value;
  }

  void _ensureReady() {
    if (_disposed) throw StateError('JS 引擎已释放');
    if (!_initialized) throw StateError('JS 引擎尚未初始化');
  }

  Future<T> _serial<T>(Future<T> Function() action) {
    if (_disposed) return Future<T>.error(StateError('JS 引擎已释放'));
    final Future<T> result = _queue.then((_) => action()).timeout(_timeout);
    _queue = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    return result;
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _queue;
    _runtime.dispose();
  }
}

const String _bootstrap = r'''
globalThis.__pluginSources = Object.create(null);
globalThis.__activePluginSource = '';

function registerSource(source) {
  if (!source || typeof source !== 'object') {
    throw new Error('registerSource 需要源对象');
  }
  var id = String(source.id || '').trim();
  if (!id) throw new Error('registerSource 缺少 id');
  source.id = id;
  globalThis.__pluginSources[id] = source;
}

function __pluginHost(method, args) {
  return Promise.resolve(sendMessage('__tingshuPluginHost', JSON.stringify({
    sourceId: globalThis.__activePluginSource,
    method: method,
    arguments: args === undefined ? null : args
  })));
}

async function getPref(key, fallback) {
  var value = await __pluginHost('getPref', {key: String(key)});
  return value === null || value === undefined ? fallback : value;
}

async function setPref(key, value) {
  await __pluginHost('setPref', {
    key: String(key),
    value: value === null || value === undefined ? null : String(value)
  });
}

async function log() {
  var values = Array.prototype.slice.call(arguments).map(function(value) {
    if (typeof value === 'string') return value;
    try { return JSON.stringify(value); } catch (_) { return String(value); }
  });
  await __pluginHost('log', {level: 'info', message: values.join(' ')});
}

async function base64Encode(value) {
  return await __pluginHost('base64Encode', String(value));
}
async function base64Decode(value) {
  return await __pluginHost('base64Decode', String(value));
}
async function base64(value) { return await base64Encode(value); }
async function md5(value) { return await __pluginHost('md5', String(value)); }
async function sha256(value) { return await __pluginHost('sha256', String(value)); }

async function getString(url, options) {
  var response = await fetch(String(url), options || {});
  if (!response.ok) throw new Error('HTTP ' + response.status + ': ' + url);
  return await response.text();
}

async function getJson(url, options) {
  var text = await getString(url, options);
  return JSON.parse(text);
}

function __listSources() {
  return JSON.stringify(Object.keys(globalThis.__pluginSources).map(function(id) {
    var source = globalThis.__pluginSources[id];
    var methods = ['search', 'categoryMenus', 'categoryPage', 'bookDetail', 'audio']
      .filter(function(method) { return typeof source[method] === 'function'; });
    var categories = Array.isArray(source.categories) ? source.categories :
      (Array.isArray(source.categoryMenus) ? source.categoryMenus : []);
    return {
      id: id,
      name: String(source.name || id),
      description: String(source.description || ''),
      group: String(source.group || 'JS 插件'),
      methods: methods,
      categories: categories
    };
  }));
}

async function __call(sourceId, method, argumentsJson) {
  var source = globalThis.__pluginSources[sourceId];
  if (!source) throw new Error('未注册的源：' + sourceId);
  if (typeof source[method] !== 'function') {
    throw new Error('源 ' + sourceId + ' 没有方法 ' + method);
  }
  var args = JSON.parse(argumentsJson || '{}');
  var previous = globalThis.__activePluginSource;
  globalThis.__activePluginSource = sourceId;
  try {
    var result = await source[method].call(source, args);
    return JSON.stringify(result === undefined ? null : result);
  } finally {
    globalThis.__activePluginSource = previous;
  }
}
''';
