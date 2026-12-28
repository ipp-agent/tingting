import 'package:material_ui/material_ui.dart';

import 'services/app_controller.dart';
import 'services/login_store.dart';
import 'ui/app_scope.dart';
import 'ui/home_page.dart';
import 'ui/login_page.dart';
import 'ui/theme.dart';

class TingshuApp extends StatelessWidget {
  const TingshuApp({super.key, required this.controller});

  final AppController controller;

  ThemeMode get _themeMode {
    switch (controller.settings.themeMode) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      controller: controller,
      child: AnimatedBuilder(
        animation: controller.settings,
        builder: (BuildContext context, Widget? child) {
          return MaterialApp(
            title: '拾音听书',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(
              seedIndex: controller.settings.themeSeedIndex,
            ),
            darkTheme: AppTheme.dark(
              seedIndex: controller.settings.themeSeedIndex,
            ),
            themeMode: _themeMode,
            home: const HomePage(),
            builder: (BuildContext context, Widget? child) => LoginGate(
              controller: controller,
              child: child ?? const SizedBox.shrink(),
            ),
          );
        },
      ),
    );
  }
}

/// 监听控制器的登录请求，弹出应用内 WebView 登录页并把结果送回去。
class LoginGate extends StatefulWidget {
  const LoginGate({super.key, required this.controller, required this.child});

  final AppController controller;
  final Widget child;

  @override
  State<LoginGate> createState() => _LoginGateState();
}

class _LoginGateState extends State<LoginGate> {
  LoginRequest? _shown;

  @override
  void initState() {
    super.initState();
    widget.controller.loginRequest.addListener(_onLoginRequest);
  }

  @override
  void dispose() {
    widget.controller.loginRequest.removeListener(_onLoginRequest);
    super.dispose();
  }

  void _onLoginRequest() {
    final LoginRequest? request = widget.controller.loginRequest.value;
    if (request == null || identical(request, _shown)) return;
    _shown = request;
    final String? header = widget.controller
        .sourceOf(request.sourceId)
        ?.signatureHeader;
    Navigator.of(context)
        .push<LoginResult>(
          MaterialPageRoute<LoginResult>(
            builder: (BuildContext context) => LoginPage(
              request: request,
              cookieKeys:
                  widget.controller
                      .sourceOf(request.sourceId)
                      ?.loginCookieKeys ??
                  const <String>[],
              signatureHeader: header ?? '',
            ),
          ),
        )
        .then((LoginResult? result) {
          _shown = null;
          if (result != null && result.cookies.isNotEmpty) {
            widget.controller.completeLogin(
              request.sourceId,
              result.cookies,
              headers: result.headers,
            );
          } else {
            widget.controller.cancelLogin();
          }
        });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
