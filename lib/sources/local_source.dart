/// 本地音频数据源按平台分流：
/// - Android / Linux / Windows 使用基于 dart:io 的实现；
/// - Web 没有本机文件系统，使用空实现占位，避免编译期引入 dart:io。
export 'local_source_stub.dart'
    if (dart.library.io) 'local_source_io.dart';
