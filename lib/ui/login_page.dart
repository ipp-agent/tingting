import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/login_store.dart';

/// 应用内登录页。
///
/// 用户在 WebView 里完成扫码 / 密码登录后，页面自动检测标志性 Cookie，
/// 命中就立即返回并把 Cookie（以及捕获到的动态签名头）交给控制器保存。
/// 这就是「跳网页登录后回来就能听」的回环。
class LoginPage extends StatefulWidget {
  const LoginPage({
    super.key,
    required this.request,
    required this.cookieKeys,
    this.signatureHeader = '',
  });

  final LoginRequest request;

  /// 命中任意一个即判定登录成功。
  final List<String> cookieKeys;

  /// 需要从页面请求里捕获的签名头（喜马拉雅传 xm-sign）。
  final String signatureHeader;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  late final WebViewController _controller;
  Timer? _poller;
  String? _capturedSignature;
  bool _finishing = false;
  bool _canGoBack = false;
  String _status = '正在打开登录页…';

  static const String _channelName = 'TingtingLogin';

  /// 部分站点（如喜马拉雅）会根据 UA + 窗口宽度把移动浏览器强制跳转到
  /// 系统浏览器/App；登录 WebView 伪装成桌面 Chrome，保持在应用内完成登录。
  static const String _desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..setUserAgent(_desktopUserAgent)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (String url) {
            _injectSignatureHook();
            _checkLogin();
          },
          onWebResourceError: (WebResourceError error) {
            _safeSetStatus('页面加载失败：${error.description}');
          },
        ),
      )
      ..addJavaScriptChannel(
        _channelName,
        onMessageReceived: (JavaScriptMessage message) {
          _onJsMessage(message.message);
        },
      )
      ..loadRequest(Uri.parse(widget.request.url));

    // 登录成功可能不伴随页面跳转（例如弹窗关闭），定时轮询兜底。
    _poller = Timer.periodic(const Duration(seconds: 2), (_) => _checkLogin());
  }

  @override
  void dispose() {
    _poller?.cancel();
    super.dispose();
  }

  void _safeSetStatus(String value) {
    if (mounted) setState(() => _status = value);
  }

  /// Hook XHR 的请求头，捕获站点前端生成的动态签名。
  Future<void> _injectSignatureHook() async {
    final String header = widget.signatureHeader;
    if (header.isEmpty) return;
    final String channel = _channelName;
    final String script =
        '''
(function () {
  if (window.__tingtingHooked) return;
  window.__tingtingHooked = true;
  var target = '$header'.toLowerCase();
  var origSet = XMLHttpRequest.prototype.setRequestHeader;
  XMLHttpRequest.prototype.setRequestHeader = function (k, v) {
    if (String(k).toLowerCase() === target) {
      $channel.postMessage(JSON.stringify({type: 'sign', value: String(v)}));
    }
    return origSet.apply(this, arguments);
  };
})();
''';
    try {
      await _controller.runJavaScript(script);
    } catch (_) {
      // 某些页面 CSP 严格，注入失败也不影响 Cookie 登录。
    }
  }

  void _onJsMessage(String raw) {
    try {
      final Map<String, dynamic> data = jsonDecode(raw) as Map<String, dynamic>;
      if (data['type'] == 'sign' && data['value'] is String) {
        _capturedSignature = data['value'] as String;
      }
    } catch (_) {
      // 忽略非本页注入的消息。
    }
  }

  Future<List<WebViewCookie>> _cookies() async {
    final Uri origin = Uri.parse(widget.request.url).replace(path: '/');
    return WebViewCookieManager().getCookies(domain: origin);
  }

  Future<void> _checkLogin() async {
    if (_finishing || !mounted) return;
    try {
      final List<WebViewCookie> cookies = await _cookies();
      final Set<String> names = cookies
          .map((WebViewCookie cookie) => cookie.name)
          .toSet();
      if (widget.cookieKeys.any(names.contains)) {
        await _finish();
        return;
      }
      _safeSetStatus(
        '在网页里登录账号，登录成功后会自动返回。'
        '${names.isEmpty ? "" : "（已获取 ${names.length} 个 Cookie）"}',
      );
      final bool back = await _controller.canGoBack();
      if (mounted && back != _canGoBack) {
        setState(() => _canGoBack = back);
      }
    } catch (_) {
      _safeSetStatus('等待登录…');
    }
  }

  Future<void> _finish() async {
    if (_finishing) return;
    _finishing = true;
    _poller?.cancel();
    final List<WebViewCookie> cookies = await _cookies();
    final Map<String, String> map = <String, String>{};
    for (final WebViewCookie cookie in cookies) {
      map[cookie.name] = cookie.value;
    }
    final String cookieHeader = map.entries
        .map((MapEntry<String, String> e) => '${e.key}=${e.value}')
        .join('; ');
    final Map<String, String> headers = <String, String>{};
    final String? sign = _capturedSignature;
    final String headerName = widget.signatureHeader;
    if (sign != null && sign.isNotEmpty && headerName.isNotEmpty) {
      headers[headerName] = sign;
    }
    if (!mounted) return;
    Navigator.of(
      context,
    ).pop(LoginResult(cookies: cookieHeader, headers: headers));
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text('登录 ${widget.request.sourceName}'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: <Widget>[
          if (_canGoBack)
            IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () => _controller.goBack(),
            ),
          TextButton.icon(
            onPressed: _finish,
            icon: const Icon(Icons.check),
            label: const Text('已登录'),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Container(
            width: double.infinity,
            color: scheme.primaryContainer,
            padding: const EdgeInsets.all(12),
            child: Text(
              _status,
              style: TextStyle(color: scheme.onPrimaryContainer),
            ),
          ),
          Expanded(child: WebViewWidget(controller: _controller)),
        ],
      ),
    );
  }
}

/// 登录页返回给调用方的结果。
class LoginResult {
  const LoginResult({
    required this.cookies,
    this.headers = const <String, String>{},
  });

  final String cookies;
  final Map<String, String> headers;
}
