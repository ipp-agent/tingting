import 'package:material_ui/material_ui.dart';

import 'services/app_controller.dart';
import 'ui/app_scope.dart';
import 'ui/home_page.dart';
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
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: _themeMode,
            home: const HomePage(),
          );
        },
      ),
    );
  }
}
