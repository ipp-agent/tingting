import 'dart:io';

import '../models.dart';
import '../services/local_folder_store.dart';
import 'local_source.dart';
import 'source.dart';

class MultiLocalSource extends ContentSource {
  MultiLocalSource(this.store);

  final LocalFolderStore store;

  @override
  String get id => 'local_folders';

  @override
  String get name => '本地文件夹';

  @override
  String get description => '把多个本机目录分别作为音频书架。';

  @override
  String get group => '本地与网盘';

  @override
  bool get isPersonalResource => true;

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => <String>[
    '全部目录',
    ...store.folders
        .where((LocalFolder folder) => folder.enabled)
        .map((LocalFolder folder) => folder.name),
  ];

  Future<List<Book>> _load({String category = ''}) async {
    final List<Book> result = <Book>[];
    for (final LocalFolder folder in store.folders) {
      if (!folder.enabled ||
          (category.isNotEmpty &&
              category != '全部目录' &&
              folder.name != category)) {
        continue;
      }
      final LocalSource source = LocalSource()
        ..configure(SourceContext(localPath: folder.path));
      final List<Book> books = await source.catalog();
      for (final Book book in books) {
        result.add(
          Book.create(
            sourceId: id,
            rawId: '${folder.id}:${book.rawId}',
            title: book.title,
            author: folder.name,
            coverUrl: book.coverUrl.isNotEmpty
                ? book.coverUrl
                : _coverFor(folder.path, book.title),
            description: book.description,
            sourceUrl: book.sourceUrl,
            category: folder.name,
            chapters: book.chapters,
            extra: <String, dynamic>{...book.extra, 'accountId': folder.id},
          ),
        );
      }
    }
    return result;
  }

  static String _coverFor(String root, String title) {
    final Directory directory = Directory('$root/$title');
    for (final String name in const <String>[
      'cover.jpg',
      'cover.jpeg',
      'cover.png',
      'folder.jpg',
      'folder.png',
    ]) {
      final File file = File('${directory.path}/$name');
      if (file.existsSync()) return file.uri.toString();
    }
    return '';
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) =>
      _load(category: category);

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String query = keyword.trim().toLowerCase();
    final List<Book> books = await _load();
    if (query.isEmpty) return books;
    return books
        .where(
          (Book book) =>
              book.title.toLowerCase().contains(query) ||
              book.author.toLowerCase().contains(query) ||
              book.chapters.any(
                (Chapter chapter) =>
                    chapter.title.toLowerCase().contains(query),
              ),
        )
        .toList();
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final String path = '${chapter.extra['path'] ?? ''}';
    if (path.isEmpty || !File(path).existsSync()) {
      throw Exception('本地音频不存在或当前不可读');
    }
    return Playable(kind: PlayableKind.audio, url: File(path).uri.toString());
  }
}
