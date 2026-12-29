import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:charset_converter/charset_converter.dart';
import 'package:http/http.dart' as http;

/// 按指定字符集解码字节的回调。
///
/// 生产环境走 [CharsetConverter]（平台自带解码器，支持 GBK/GB18030）；
/// 单元测试可以注入假实现，避免依赖 MethodChannel。
typedef CharsetDecoder = Future<String> Function(
  String charset,
  List<int> bytes,
);

Future<String> _platformCharsetDecoder(String charset, List<int> bytes) =>
    CharsetConverter.decode(charset, Uint8List.fromList(bytes));

/// 统一的 HTTP 访问层：加浏览器 UA、超时、失败重试、字符集解码。
class AppHttpClient {
  AppHttpClient({http.Client? client, CharsetDecoder? charsetDecoder})
    : _client = client ?? http.Client(),
      _charsetDecoder = charsetDecoder ?? _platformCharsetDecoder;

  final http.Client _client;
  final CharsetDecoder _charsetDecoder;

  static const String userAgent =
      'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';

  /// 用户在设置里填写的自定义 UA；为空时回落到 [userAgent]。
  static String customUserAgent = '';

  static String get effectiveUserAgent {
    final String value = customUserAgent.trim();
    return value.isEmpty ? userAgent : value;
  }

  static const int _maxAttempts = 3;

  Map<String, String> headers({
    Map<String, String> extraHeaders = const <String, String>{},
  }) {
    return <String, String>{
      'User-Agent': effectiveUserAgent,
      'Accept': 'application/json, text/plain, */*',
      ...extraHeaders,
    };
  }

  Future<http.Response> get(
    Uri uri, {
    Map<String, String> extraHeaders = const <String, String>{},
    Duration timeout = const Duration(seconds: 20),
  }) async {
    return _retry(
      () => _client
          .get(uri, headers: headers(extraHeaders: extraHeaders))
          .timeout(timeout),
      retryIf: (http.Response response) => response.statusCode >= 500,
    );
  }

  Future<http.Response> request(
    String method,
    Uri uri, {
    Map<String, String> extraHeaders = const <String, String>{},
    String? body,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    return _retry(() {
      final http.Request request = http.Request(method, uri)
        ..headers.addAll(headers(extraHeaders: extraHeaders));
      // GET / HEAD 带空 body 会让部分服务端直接 400，只在有内容时写。
      if (body != null && body.isNotEmpty) request.body = body;
      return _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);
    }, retryIf: (http.Response response) => response.statusCode >= 500);
  }

  Future<Map<String, dynamic>> getJson(
    Uri uri, {
    Map<String, String> extraHeaders = const <String, String>{},
  }) async {
    final response = await get(uri, extraHeaders: extraHeaders);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}: ${uri.host}');
    }
    // JSON 规范要求 UTF-8；部分接口（如猫耳FM）不带 charset，http 包会按
    // latin1 解码导致中文乱码，这里统一按 UTF-8 解码。
    final String body = await decodeBody(
      response.bodyBytes,
      contentType: response.headers['content-type'],
    );
    final dynamic decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw Exception('响应不是 JSON 对象: ${uri.host}');
    }
    return decoded;
  }

  /// 取 JSON 数组（电台目录这类接口直接返回 `[...]`）。
  Future<List<dynamic>> getJsonList(
    Uri uri, {
    Map<String, String> extraHeaders = const <String, String>{},
  }) async {
    final response = await get(uri, extraHeaders: extraHeaders);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}: ${uri.host}');
    }
    final String body = await decodeBody(
      response.bodyBytes,
      contentType: response.headers['content-type'],
    );
    final dynamic decoded = jsonDecode(body);
    if (decoded is! List) {
      throw Exception('响应不是 JSON 数组: ${uri.host}');
    }
    return decoded;
  }

  /// 流式 GET：给音频缓存用，复用同一个连接池与 UA / 超时策略。
  Future<http.StreamedResponse> stream(
    Uri uri, {
    Map<String, String> extraHeaders = const <String, String>{},
    Duration timeout = const Duration(seconds: 20),
  }) {
    return _retry(
      () => _client
          .send(
            http.Request('GET', uri)
              ..headers.addAll(headers(extraHeaders: extraHeaders)),
          )
          .timeout(timeout),
      retryIf: (http.StreamedResponse response) => response.statusCode >= 500,
    );
  }

  /// 释放底层连接池。
  void close() => _client.close();

  Future<String> getText(
    Uri uri, {
    Map<String, String> extraHeaders = const <String, String>{},
  }) async {
    final response = await get(uri, extraHeaders: extraHeaders);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}: ${uri.host}');
    }
    return decodeBody(
      response.bodyBytes,
      contentType: response.headers['content-type'],
    );
  }

  /// 把响应字节解码成文本。
  ///
  /// 中文 RSS / 自定义订阅 / 部分网页是 GBK/GB2312 且 header 不带 charset，
  /// 直接用 `response.body` 会得到乱码。这里按 BOM → header charset →
  /// 文档内声明（`<?xml encoding>` / `<meta charset>`）的顺序探测，UTF-8
  /// 先严格解码（解码失败自动落到下一种候选），最后兜底容错 UTF-8。
  Future<String> decodeBody(List<int> bytes, {String? contentType}) async {
    final List<String> candidates = _charsetCandidates(bytes, contentType);
    for (final String charset in candidates) {
      final String normalized = _normalizeCharset(charset);
      if (normalized == 'utf-8') {
        try {
          return utf8.decode(bytes);
        } on FormatException {
          continue;
        }
      }
      try {
        final String text = await _charsetDecoder(normalized, bytes);
        if (text.isNotEmpty) return text;
      } catch (_) {
        // 平台不支持该字符集时继续尝试下一个候选。
      }
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  static List<String> _charsetCandidates(List<int> bytes, String? contentType) {
    final Set<String> candidates = <String>{};
    final String? bom = _bomCharset(bytes);
    if (bom != null) candidates.add(bom);
    final String? header = charsetFromContentType(contentType);
    if (header != null) candidates.add(header);
    final String? declared = charsetFromMarkup(bytes);
    if (declared != null) candidates.add(declared);
    candidates.add('utf-8');
    return candidates.toList();
  }

  static final RegExp _charsetPattern = RegExp(
    r'charset\s*=\s*"?([\w-]+)',
    caseSensitive: false,
  );
  static final RegExp _xmlEncodingPattern = RegExp(
    '''<\\?xml[^>]*encoding\\s*=\\s*["']([\\w-]+)''',
    caseSensitive: false,
  );
  static final RegExp _metaCharsetPattern = RegExp(
    '''<meta[^>]*charset\\s*=\\s*["']?([\\w-]+)''',
    caseSensitive: false,
  );

  /// 从 `Content-Type` 里取 charset（`text/html; charset=GBK`）。
  static String? charsetFromContentType(String? contentType) {
    if (contentType == null) return null;
    final Match? match = _charsetPattern.firstMatch(contentType);
    return match?.group(1);
  }

  /// 从文档前 2KB 里找 `encoding="gbk"` / `<meta charset="gbk">` 声明。
  static String? charsetFromMarkup(List<int> bytes) {
    final int limit = bytes.length < 2048 ? bytes.length : 2048;
    final String head = String.fromCharCodes(bytes.sublist(0, limit));
    final Match? xml = _xmlEncodingPattern.firstMatch(head);
    if (xml != null) return xml.group(1);
    final Match? meta = _metaCharsetPattern.firstMatch(head);
    return meta?.group(1);
  }

  static String? _bomCharset(List<int> bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      return 'utf-8';
    }
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return 'utf-16le';
    }
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return 'utf-16be';
    }
    return null;
  }

  static String _normalizeCharset(String charset) {
    final String value = charset.trim().toLowerCase();
    switch (value) {
      case 'gb2312':
      case 'gbk':
      case 'gb18030':
      case 'x-gbk':
        return 'gbk';
      case 'utf8':
        return 'utf-8';
      case 'big5':
      case 'big5-hkscs':
        return 'big5';
      default:
        return value;
    }
  }

  /// 网络抖动重试：只对超时 / 连接类异常生效，HTTP 状态码错误不重试。
  Future<T> _retry<T>(
    Future<T> Function() run, {
    bool Function(T value)? retryIf,
  }) async {
    Object? lastError;
    for (int attempt = 1; attempt <= _maxAttempts; attempt++) {
      try {
        final T value = await run();
        // 5xx 视为可重试：服务端抖动时不必让用户手动重来。
        if (retryIf != null && retryIf(value)) {
          lastError = StateError('服务端返回错误，准备重试');
        } else {
          return value;
        }
      } on TimeoutException catch (error) {
        lastError = error;
      } on http.ClientException catch (error) {
        lastError = error;
      }
      if (attempt < _maxAttempts) {
        await Future<void>.delayed(Duration(milliseconds: 300 * attempt));
      }
    }
    throw Exception('网络请求失败，已重试 $_maxAttempts 次：$lastError');
  }
}
