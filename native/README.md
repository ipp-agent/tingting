# 拾音听书 · Kotlin 原生版（native/）

> 与仓库根目录的 Flutter 版并存的一套 **Kotlin + Jetpack Compose + Media3** 原生 Android 重写。
> 包名沿用 `com.tinghu.tingshu_app`、版本号 `1.16.0-native.1`（versionCode 28），可直接覆盖安装 Flutter 版，并自动迁移其书库、设置与收听记录。

## 为什么重写

Flutter 版把播放、源解析和界面都压在 Dart 层，包体大、启动慢，Android 后台播放与通知栏能力也依赖插件。原生版：

- **界面**：Jetpack Compose + Material 3，自定义 7 套主题色与浅/深色模式；
- **播放**：AndroidX Media3（ExoPlayer）前台服务，通知栏 / 锁屏 / 耳机按键控制，支持 HLS、DASH 音频、直播流、倍速、定时关闭（到点或本章播完）；
- **性能**：Kotlin 协程 + StateFlow，进度落盘节流，移除 Flutter 引擎与 JS 运行时依赖；
- **功能对齐**：11 个内置源（RSS 订阅、播客、悦听、评书随身听、念音、有听、央视、云听、听听FM、WebDAV、本地目录）+ 内置动态规则预设源；聚合搜索去重排序、自动连播、收藏 / 历史 / 书签 / 收听统计、自定义主题、进度与设置迁移。

## 目录结构

```
native/
├── build.gradle.kts / settings.gradle.kts / gradlew
└── app/
    ├── build.gradle.kts                 包名 com.tinghu.tingshu_app，minSdk 24 / targetSdk 35
    └── src/main/kotlin/com/tinghu/tingshu/
        ├── TingshuApp.kt / AppGraph.kt    Application 与全局依赖图
        ├── MainActivity.kt                Compose 入口，处理「分享」文本导入
        ├── AppController.kt               业务聚合层：源管理/搜索/目录/播放/书签/定时/收藏
        ├── core/                          Models / Source 契约 / Http / TextUtils
        ├── data/                          SettingsStore / LibraryStore（SharedPreferences + 迁移）
        ├── sources/                       RSS、播客、WebDAV、本地、悦听、评书、念音、有听、央视、云听、听听FM
        │   └── dynamic/                   规则引擎与内置动态源预设
        ├── player/                        PlayerController / PlayerLogic / PlaybackService / PlayerModels
        └── ui/                            Theme / Components / AppRoot / Screens / PlayerScreens / LibraryScreens / SettingsScreen
```

## 构建

环境要求：JDK 17 及以上（CI 使用 21），Android SDK Platform 35 与 Build-Tools 35.0.0。

```bash
cd native
./gradlew :app:testDebugUnitTest      # 单元测试
./gradlew :app:assembleDebug          # 调试包：app/build/outputs/apk/debug/app-debug.apk
./gradlew :app:assembleRelease        # 发布包：app/build/outputs/apk/release/app-release.apk
```

发布签名与 Flutter 版共用同一套组织 secrets（`KEYSTORE_BASE64` / `KEYSTORE_PASSWORD` / `KEY_ALIAS` / `KEY_PASSWORD`），本地未配置时回退 debug 签名。

## 持续集成与发布

`.github/workflows/native.yml` 在 `native/**` 变更或推送 `native-v*` 标签时运行：单测 → 构建 release APK → 校验签名 → 上传 artifact；标签触发时以 `Tingshu-native-<version>.apk` 发布 GitHub Release。

```bash
git tag native-v1.16.0 && git push origin native-v1.16.0
```

## 数据迁移

首次启动时读取 Flutter 版 `FlutterSharedPreferences`，把设置、收藏、历史、书签和书源配置迁移到 `tingshu_native_settings` / `tingshu_native_library`；Flutter 版数据保持不动，可随时回退。

## 已知限制

- 需要登录的高级源（Bilibili 等）与 JS/ZIP 插件未移植，原生版只保留免登录公开源、规则源与自有资源。
- 动态规则源以源仓库内置预设为准，不提供 JSON 规则编辑器。
- 缓存仅有 `autoCache` 开关和上限设置，实际离线缓存能力有限（以在线直连播放为主）。
