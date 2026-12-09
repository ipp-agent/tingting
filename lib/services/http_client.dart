import 'dart:convert';

import 'package:http/http.dart' as http;

/// 统一的 HTTP 访问层：加浏览器 UA、超时、错误包装。
class AppHttpClient {
  AppHttpClient({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const String userAgent =
      'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';

  Map<String, String> headers({
    Map<String, String> extraHeaders = const <String, String>{},
  }) {
    return <String, String>{
      'User-Agent': userAgent,
      'Accept': 'application/json, text/plain, */*',
      ...extraHeaders,
    };
  }

  Future<http.Response> get(
    Uri uri, {
    Map<String, String> extraHeaders = const <String, String>{},
    Duration timeout = const Duration(seconds: 20),
  }) {
    return _client
        .get(uri, headers: headers(extraHeaders: extraHeaders))
        .timeout(timeout);
  }

  Future<http.Response> request(
    String method,
    Uri uri, {
    Map<String, String> extraHeaders = const <String, String>{},
    Duration timeout = const Duration(seconds: 20),
  }) {
    return _client
        .send(http.Request(method, uri)
          ..headers.addAll(headers(extraHeaders: extraHeaders)))
        .then(http.Response.fromStream)
        .timeout(timeout);
  }

  Future<Map<String, dynamic>> getJson(
    Uri uri, {
    Map<String, String> extraHeaders = const <String, String>{},
  }) async {
    final response = await get(uri, extraHeaders: extraHeaders);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}: ${uri.host}');
    }
    // 部分接口（如猫耳FM）返回 application/json 但不带 charset，
    // http 包会按 latin1 解码导致中文乱码，这里统一按 UTF-8 解码。
    final decoded =
        jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
    if (decoded is! Map<String, dynamic>) {
      throw Exception('响应不是 JSON 对象: ${uri.host}');
    }
    return decoded;
  }

  Future<String> getText(
    Uri uri, {
    Map<String, String> extraHeaders = const <String, String>{},
  }) async {
    final response = await get(uri, extraHeaders: extraHeaders);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}: ${uri.host}');
    }
    return response.body;
  }
}
