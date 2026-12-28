# R8 收缩规则。
#
# 目标是把 classes.dex 与 res/ 里没用到的部分去掉（release 包原本没开收缩）。
# 插件大量依赖「按名字反射 / JNI 查找」，所以保留下面的白名单，
# 其余交给 AGP 从 AAR 里自带的 consumer rules 处理。

# Flutter 引擎与插件注册入口：运行时按类名反射实例化，不能改名。
-keep class io.flutter.app.** { *; }
-keep class io.flutter.embedding.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }

# JNI：quickjs 运行时、SMB、jni 桥都靠名字查找 native 方法。
# 少了这条，native 方法被改名后会在运行时抛 UnsatisfiedLinkError。
-keepclasseswithmembernames class * {
    native <methods>;
}

# 插件接口由引擎反射实例化。
-keep class * implements io.flutter.embedding.engine.plugins.FlutterPlugin { *; }
-keep class * implements io.flutter.embedding.engine.plugins.activity.ActivityAware { *; }
-keep class * implements io.flutter.embedding.engine.plugins.lifecycle.FlutterLifecycleAdapter { *; }

# 注意：这里不要加 `-keepattributes *Annotation*, Signature, InnerClasses, EnclosingMethod`。
# 那会强制全工程保留签名与内部类信息，实测让 classes.dex 反而从 2.58 MB 涨到 3.15 MB。
# 通用属性由 proguard-android-optimize.txt 处理即可。

# SMB 客户端内部对配置项做反射，改名会导致连接失败。
-keep class jcifs.** { *; }
-dontwarn jcifs.**

# 第三方库引用的可选实现，编译期不存在是正常的。
-dontwarn org.apache.**
-dontwarn org.bouncycastle.**
-dontwarn org.conscrypt.**
-dontwarn org.openjsse.**
-dontwarn java.beans.**
-dontwarn javax.annotation.**

# Flutter 的延迟分发组件（FlutterPlayStoreSplitApplication / PlayStoreDeferredComponentManager）
# 引用了 Play Core 的类。本应用不做 AAB 动态功能分发，也没依赖 play-core，
# 这些类在编译期本来就缺失；R8 默认会把缺失类当错误，这里显式忽略。
-dontwarn com.google.android.play.core.**
