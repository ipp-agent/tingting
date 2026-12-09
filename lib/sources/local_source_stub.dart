import '../models.dart';
import 'source.dart';

/// Web 端没有本机文件系统，提供空实现占位。
class LocalSource extends ContentSource {
  @override
  String get id => 'local';

  @override
  String get name => '本地音频';

  @override
  String get description => 'Web 端不支持读取本机目录。';

  @override
  bool get supportsSearch => false;

  @override
  bool get supportsCatalog => false;

  @override
  bool get supportsImport => false;

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    throw UnsupportedError('Web 端不支持本地音频');
  }
}
