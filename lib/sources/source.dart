import '../models.dart';

/// 所有数据源的契约。应用本身不内置任何音频内容。
abstract class ContentSource {
  String get id;
  String get name;
  String get description;

  /// 书源页的分组标签。默认归到「在线内容」，本地 / 订阅类各自覆盖。
  String get group => '在线内容';
  bool get supportsSearch;
  bool get supportsCatalog;
  bool get supportsImport;
  List<String> get categories => const <String>[];

  void configure(SourceContext context) {}

  Future<List<Book>> search(String keyword, {int page = 1}) async => <Book>[];

  Future<List<Book>> catalog({String category = '', int page = 1}) async =>
      <Book>[];

  Future<Book> detail(Book book) async => book;

  Future<Playable> resolve(Book book, Chapter chapter);

  /// 从用户粘贴的分享文本 / 链接中导入一本书。
  Future<Book?> importLink(String input) async => null;
}
