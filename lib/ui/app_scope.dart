import 'package:flutter/widgets.dart';

import '../services/app_controller.dart';

class AppScope extends InheritedNotifier<AppController> {
  const AppScope({
    Key? key,
    required AppController controller,
    required Widget child,
  }) : super(key: key, notifier: controller, child: child);

  static AppController of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope 未找到');
    return scope!.notifier!;
  }
}
