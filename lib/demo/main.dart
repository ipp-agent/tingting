import 'package:material_ui/material_ui.dart';

import '../app.dart';
import 'demo_data.dart';

/// 设计预览入口：`flutter run -t lib/demo/main.dart`
///
/// 用离线示例数据跑起完整界面，不访问任何真实接口，方便走查 Material 3 设计稿。
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = await createDemoController();
  loadDemoPlayback(controller);
  runApp(TingshuApp(controller: controller));
}
