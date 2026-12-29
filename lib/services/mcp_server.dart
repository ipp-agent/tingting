import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

typedef McpToolHandler = Future<dynamic> Function(
  Map<String, dynamic> arguments,
);

class McpTool {
  const McpTool({
    required this.name,
    required this.description,
    required this.inputSchema,
    required this.handler,
  });

  final String name;
  final String description;
  final Map<String, dynamic> inputSchema;
  final McpToolHandler handler;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'description': description,
    'inputSchema': inputSchema,
  };
}

class McpToolException implements Exception {
  const McpToolException(this.message);

  final String message;

  @override
  String toString() => message;
}

class McpServer {
  McpServer({
    List<McpTool> tools = const <McpTool>[],
    this.token = '',
    this.maxBodyBytes = 1024 * 1024,
  }) : _tools = <String, McpTool>{
         for (final McpTool tool in tools) tool.name: tool,
       };

  final String token;
  final int maxBodyBytes;
  final Map<String, McpTool> _tools;
  HttpServer? _server;

  bool get running => _server != null;
  int get port => _server?.port ?? 0;

  void registerTool(McpTool tool) {
    if (tool.name.trim().isEmpty) throw ArgumentError('工具名称不能为空');
    _tools[tool.name] = tool;
  }

  Future<void> start({int port = 8765}) async {
    if (running) return;
    final HttpServer server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      port,
    );
    _server = server;
    unawaited(_serve(server));
  }

  Future<void> stop() async {
    final HttpServer? server = _server;
    _server = null;
    if (server != null) await server.close(force: true);
  }

  Future<void> dispose() => stop();

  Future<void> _serve(HttpServer server) async {
    try {
      await for (final HttpRequest request in server) {
        unawaited(_handle(request));
      }
    } catch (_) {
      if (identical(_server, server)) {
        _server = null;
      }
    }
  }

  Future<void> _handle(HttpRequest request) async {
    try {
      if (request.method != 'POST' || request.uri.path != '/mcp') {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      if (token.isNotEmpty &&
          request.headers.value('authorization') != 'Bearer $token') {
        await _writeJson(request.response, <String, dynamic>{
          'jsonrpc': '2.0',
          'id': null,
          'error': <String, dynamic>{'code': -32001, 'message': '访问令牌无效'},
        }, statusCode: HttpStatus.unauthorized);
        return;
      }
      if ((request.contentLength > maxBodyBytes)) {
        await _writeJson(request.response, <String, dynamic>{
          'jsonrpc': '2.0',
          'id': null,
          'error': <String, dynamic>{'code': -32600, 'message': '请求体过大'},
        }, statusCode: HttpStatus.requestEntityTooLarge);
        return;
      }

      final BytesBuilder body = BytesBuilder(copy: false);
      await for (final List<int> chunk in request) {
        body.add(chunk);
        if (body.length > maxBodyBytes) {
          await _writeJson(request.response, <String, dynamic>{
            'jsonrpc': '2.0',
            'id': null,
            'error': <String, dynamic>{'code': -32600, 'message': '请求体过大'},
          }, statusCode: HttpStatus.requestEntityTooLarge);
          return;
        }
      }

      dynamic decoded;
      try {
        decoded = jsonDecode(utf8.decode(body.takeBytes()));
      } catch (_) {
        await _writeRpcError(request.response, null, -32700, 'JSON 解析失败');
        return;
      }
      if (decoded is List) {
        await _writeRpcError(request.response, null, -32600, '不支持批量请求');
        return;
      }
      if (decoded is! Map) {
        await _writeRpcError(request.response, null, -32600, '请求必须是 JSON 对象');
        return;
      }
      final Map<String, dynamic> message = Map<String, dynamic>.from(decoded);
      final dynamic id = message['id'];
      if (message['jsonrpc'] != '2.0' || message['method'] is! String) {
        if (id != null) {
          await _writeRpcError(request.response, id, -32600, 'JSON-RPC 请求无效');
        } else {
          request.response.statusCode = HttpStatus.noContent;
          await request.response.close();
        }
        return;
      }

      final Map<String, dynamic>? response = await _dispatch(message);
      if (response == null) {
        request.response.statusCode = HttpStatus.noContent;
        await request.response.close();
        return;
      }
      await _writeJson(request.response, response);
    } catch (_) {
      try {
        await _writeRpcError(request.response, null, -32603, '服务内部错误');
      } catch (_) {
        await request.response.close();
      }
    }
  }

  Future<Map<String, dynamic>?> _dispatch(Map<String, dynamic> message) async {
    final dynamic id = message['id'];
    final String method = message['method'] as String;
    final bool notification = !message.containsKey('id');
    Map<String, dynamic>? error;
    Map<String, dynamic>? result;

    switch (method) {
      case 'initialize':
        result = <String, dynamic>{
          'protocolVersion': '2025-03-26',
          'capabilities': <String, dynamic>{
            'tools': <String, dynamic>{'listChanged': false},
          },
          'serverInfo': <String, dynamic>{
            'name': 'tingshu-app',
            'version': '1.0',
          },
        };
      case 'notifications/initialized':
        return null;
      case 'ping':
        result = <String, dynamic>{};
      case 'tools/list':
        result = <String, dynamic>{
          'tools': _tools.values.map((McpTool tool) => tool.toJson()).toList(),
        };
      case 'tools/call':
        final dynamic params = message['params'];
        if (params is! Map || params['name'] is! String) {
          error = <String, dynamic>{'code': -32602, 'message': '工具参数无效'};
          break;
        }
        final McpTool? tool = _tools[params['name']];
        if (tool == null) {
          error = <String, dynamic>{'code': -32602, 'message': '工具不存在'};
          break;
        }
        final dynamic rawArguments = params['arguments'] ?? <String, dynamic>{};
        if (rawArguments is! Map) {
          error = <String, dynamic>{
            'code': -32602,
            'message': 'arguments 必须是对象',
          };
          break;
        }
        try {
          final dynamic value = await tool.handler(
            Map<String, dynamic>.from(rawArguments),
          );
          result = _toolResult(value);
        } on McpToolException catch (exception) {
          result = <String, dynamic>{
            'content': <Map<String, dynamic>>[
              <String, dynamic>{'type': 'text', 'text': exception.message},
            ],
            'isError': true,
          };
        } catch (exception) {
          result = <String, dynamic>{
            'content': <Map<String, dynamic>>[
              <String, dynamic>{'type': 'text', 'text': '工具执行失败：$exception'},
            ],
            'isError': true,
          };
        }
      default:
        error = <String, dynamic>{'code': -32601, 'message': '方法不存在'};
    }

    if (notification) return null;
    return <String, dynamic>{
      'jsonrpc': '2.0',
      'id': id,
      'result': ?result,
      'error': ?error,
    };
  }

  Map<String, dynamic> _toolResult(dynamic value) {
    final String text = value is String ? value : jsonEncode(value);
    return <String, dynamic>{
      'content': <Map<String, dynamic>>[
        <String, dynamic>{'type': 'text', 'text': text},
      ],
      if (value is Map<String, dynamic>) 'structuredContent': value,
      'isError': false,
    };
  }

  Future<void> _writeRpcError(
    HttpResponse response,
    dynamic id,
    int code,
    String message,
  ) => _writeJson(response, <String, dynamic>{
    'jsonrpc': '2.0',
    'id': id,
    'error': <String, dynamic>{'code': code, 'message': message},
  });

  Future<void> _writeJson(
    HttpResponse response,
    Map<String, dynamic> value, {
    int statusCode = HttpStatus.ok,
  }) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(value));
    await response.close();
  }
}
