# 原生 Kotlin 版默认不开启 R8；保留规则仅供未来开启压缩时使用。
-keep class com.tinghu.tingshu.** { *; }
-keepattributes *Annotation*
-keep class kotlinx.serialization.** { *; }
