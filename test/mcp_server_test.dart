import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:tingshu_app/services/mcp_server.dart';

void main() {
  late McpServer server;
  late Uri endpoint;

  Future<http.Response> post(dynamic body, {String token = 'secret'}) =>
      http.post(
        endpoint,
        headers: <String, String>{
          'content-type': 'application/json',
          'authorization': 'Bearer $token',
        },
        body: jsonEncode(body),
      );

  setUp(() async {
    server = McpServer(
      token: 'secret',
      maxBodyBytes: 2048,
      tools: <McpTool>[
        McpTool(
          name: 'echo',
          description: '返回输入',
          inputSchema: const <String, dynamic>{'type': 'object'},
          handler: (Map<String, dynamic> arguments) async => arguments,
        ),
      ],
    );
    await server.start(port: 0);
    endpoint = Uri.parse('http://127.0.0.1:${server.port}/mcp');
  });

  tearDown(() => server.stop());

  test('初始化、工具列表与真实工具回调', () async {
    final http.Response initialized = await post(<String, dynamic>{
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'initialize',
      'params': <String, dynamic>{},
    });
    expect(initialized.statusCode, 200);
    expect(
      jsonDecode(initialized.body)['result']['serverInfo']['name'],
      'tingshu-app',
    );

    final http.Response listed = await post(<String, dynamic>{
      'jsonrpc': '2.0',
      'id': 2,
      'method': 'tools/list',
    });
    expect(jsonDecode(listed.body)['result']['tools'], hasLength(1));

    final http.Response called = await post(<String, dynamic>{
      'jsonrpc': '2.0',
      'id': 3,
      'method': 'tools/call',
      'params': <String, dynamic>{
        'name': 'echo',
        'arguments': <String, dynamic>{'keyword': '三体'},
      },
    });
    final Map<String, dynamic> result =
        (jsonDecode(called.body) as Map<String, dynamic>)['result']
            as Map<String, dynamic>;
    expect(result['structuredContent']['keyword'], '三体');
    expect(result['isError'], isFalse);
  });

  test('通知无响应体，未知方法和工具返回协议错误', () async {
    final http.Response notification = await post(<String, dynamic>{
      'jsonrpc': '2.0',
      'method': 'notifications/initialized',
    });
    expect(notification.statusCode, 204);
    expect(notification.body, isEmpty);

    final http.Response unknown = await post(<String, dynamic>{
      'jsonrpc': '2.0',
      'id': 4,
      'method': 'unknown',
    });
    expect(jsonDecode(unknown.body)['error']['code'], -32601);

    final http.Response tool = await post(<String, dynamic>{
      'jsonrpc': '2.0',
      'id': 5,
      'method': 'tools/call',
      'params': <String, dynamic>{'name': 'missing'},
    });
    expect(jsonDecode(tool.body)['error']['code'], -32602);
  });

  test('令牌、解析错误和请求体上限', () async {
    final http.Response unauthorized = await post(<String, dynamic>{
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'ping',
    }, token: 'wrong');
    expect(unauthorized.statusCode, 401);

    final http.Response malformed = await http.post(
      endpoint,
      headers: <String, String>{'authorization': 'Bearer secret'},
      body: '{',
    );
    expect(jsonDecode(malformed.body)['error']['code'], -32700);

    final http.Response oversized = await post(<String, dynamic>{
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'tools/call',
      'params': <String, dynamic>{
        'name': 'echo',
        'arguments': <String, dynamic>{'text': 'x' * 3000},
      },
    });
    expect(oversized.statusCode, 413);
  });
}
