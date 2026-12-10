import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 通知权限（Android 13+ 的 POST_NOTIFICATIONS）。
///
/// 播放控制的通知属于前台服务通知，但系统仍然会按应用的通知总开关拦截；
/// 清单没声明或用户没授权时，通知不会出现，也没有任何报错。
class NotificationPermission {
  const NotificationPermission._();

  static const MethodChannel _channel = MethodChannel(
    'com.tinghu.tingshu_app/notifications',
  );

  static Future<bool> areEnabled() async {
    try {
      return await _channel.invokeMethod<bool>('areEnabled') ?? true;
    } catch (_) {
      // 桌面 / 测试环境没有原生实现，当作已开启。
      return true;
    }
  }

  /// 申请权限。已授权或系统版本低于 13 时直接返回当前状态。
  static Future<bool> request() async {
    try {
      return await _channel.invokeMethod<bool>('request') ?? true;
    } catch (error) {
      debugPrint('申请通知权限失败：$error');
      return false;
    }
  }

  /// 发一条测试通知，验证通道与权限是否真的通了。
  static Future<bool> showTest() async {
    try {
      return await _channel.invokeMethod<bool>('showTest') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openSettings() async {
    try {
      await _channel.invokeMethod<void>('openSettings');
    } catch (error) {
      debugPrint('打开通知设置失败：$error');
    }
  }

  /// 启动时调用：没开就申请一次，不打断启动流程。
  static Future<void> ensureGranted() async {
    if (await areEnabled()) return;
    await request();
  }
}
