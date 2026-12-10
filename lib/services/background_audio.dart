/// 后台播放（audio_service / just_audio_background）的初始化结果。
///
/// 初始化失败时前台播放仍然可用，但通知栏、锁屏、耳机按键都不会出现，
/// 所以把失败原因留给设置页展示，避免"没通知也不知道为什么"。
class BackgroundAudioStatus {
  const BackgroundAudioStatus._();

  static bool ready = false;
  static bool attempted = false;
  static String? error;

  static void markReady() {
    attempted = true;
    ready = true;
    error = null;
  }

  static void markFailed(Object reason) {
    attempted = true;
    ready = false;
    error = '$reason';
  }

  static String get summary {
    if (!attempted) return '未初始化';
    if (ready) return '已初始化';
    return error == null ? '初始化失败' : '初始化失败：$error';
  }
}
