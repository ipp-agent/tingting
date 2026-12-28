import java.io.File

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 发布签名：CI 通过组织 secrets 注入 KEYSTORE_FILE / KEYSTORE_PASSWORD / KEY_ALIAS / KEY_PASSWORD。
// 本地未配置时回退 debug 签名，保证 `flutter run --release` 仍可运行。
// 注意：变量名不要与 SigningConfig 的属性同名（keyAlias / keyPassword 等），
// 否则 lambda 里会解析成属性自身，赋值等于没生效（AGP 会报 missing required property）。
val releaseKeystore: String? = System.getenv("KEYSTORE_FILE")
val releaseStorePassword: String? = System.getenv("KEYSTORE_PASSWORD")
val releaseKeyAlias: String? = System.getenv("KEY_ALIAS")
val releaseKeyPassword: String? = System.getenv("KEY_PASSWORD")
val hasReleaseSigning: Boolean =
    releaseKeystore != null &&
        releaseKeystore.trim().isNotEmpty() &&
        File(releaseKeystore).exists() &&
        !releaseStorePassword.isNullOrBlank() &&
        !releaseKeyAlias.isNullOrBlank() &&
        !releaseKeyPassword.isNullOrBlank()

android {
    namespace = "com.tinghu.tingshu_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.tinghu.tingshu_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://docs.flutter.dev/deployment/android#reviewing-the-build-configuration.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            // 仅在四要素齐全且 keystore 文件存在时赋值，避免空值写入签名配置。
            if (hasReleaseSigning) {
                storeFile = File(releaseKeystore!!)
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig =
                if (hasReleaseSigning) {
                    signingConfigs.getByName("release")
                } else {
                    signingConfigs.getByName("debug")
                }
            // 这里不开启 R8（isMinifyEnabled）。实测在保留 Flutter 引擎反射入口的前提下，
            // R8 无法收缩引擎代码，反而因类合并与内联让 classes.dex 从 2.58 MB 涨到 3.15 MB、
            // res 从 1.10 MB 涨到 1.20 MB，净增约 0.67 MB。体积收益来自 --obfuscate，与 R8 无关。
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
