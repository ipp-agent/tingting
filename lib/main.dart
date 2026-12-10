import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'app.dart';
import 'services/app_controller.dart';
import 'services/background_audio.dart';
import 'services/notification_permission.dart';

/// 后台播放与通知栏媒体控制。
///
/// 必须在创建 [AudioPlayer] 之前初始化；just_audio_background 只支持单播放器
/// 实例（本项目只有一个 [PlayerService]）。桌面 / Web 平台没有对应实现，
/// 直接跳过即可，播放在前台仍然正常。
Future<void> _initBackgroundAudio() async {
  if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return;
  try {
    await JustAudioBackground.init(
      androidNotificationChannelId: 'com.tinghu.tingshu_app.audio',
      androidNotificationChannelName: '播放控制',
      androidNotificationChannelDescription: '在通知栏和锁屏上控制播放',
      androidNotificationIcon: 'mipmap/ic_launcher',
      // 暂停时保留通知（默认会退出前台并移除，用户会以为"没有通知"）。
      androidStopForegroundOnPause: false,
      androidNotificationOngoing: false,
    );
    BackgroundAudioStatus.markReady();
  } catch (error) {
    // 初始化失败不应该阻止应用启动，前台播放不受影响。
    BackgroundAudioStatus.markFailed(error);
    debugPrint('后台播放初始化失败：$error');
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _initBackgroundAudio();
  final controller = await AppController.create();
  runApp(TingshuApp(controller: controller));
  // 首帧之后再申请通知权限，避免系统弹窗挡住启动动画。
  WidgetsBinding.instance.addPostFrameCallback((_) {
    NotificationPermission.ensureGranted();
  });
}
