import 'dart:io';

import '../models.dart';
import '../services/text_utils.dart';
import 'source.dart';

/// 把本机目录当作书架：一级子目录是一本书，里面每个音频是一章。
/// 注意：手机端能否访问某个路径取决于系统权限。
class LocalSource extends ContentSource {
  @override
  String get group => '本地与网盘';

  @override
  bool get isPersonalResource => true;

  SourceContext _context = const SourceContext();

  @override
  String get id => 'local';

  @override
  String get name => '本地音频';

  @override
  String get description => '指定一个本机目录，按文件夹把音频组织成书。';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  void configure(SourceContext context) {
    _context = context;
  }

  static const Set<String> audioExtensions = <String>{
    'mp3',
    'm4a',
    'aac',
    'wma',
    'ogg',
    'oga',
    'flac',
    'opus',
    'wav',
    'mp4',
  };

  Future<List<Book>> _load() async {
    final path = _context.localPath.trim();
    if (path.isEmpty) return <Book>[];
    final root = Directory(path);
    if (!await root.exists()) return <Book>[];

    final grouped = <String, List<Chapter>>{};
    try {
      await for (final entity in root.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.isEmpty
            ? entity.path
            : entity.uri.pathSegments.last;
        final dot = name.lastIndexOf('.');
        if (dot < 0) continue;
        final extension = name.substring(dot + 1).toLowerCase();
        if (!audioExtensions.contains(extension)) continue;

        var relative = entity.path.replaceFirst(root.path, '');
        relative = relative.replaceAll('\\', '/');
        while (relative.startsWith('/')) {
          relative = relative.substring(1);
        }
        final parts = relative
            .split('/')
            .where((String s) => s.isNotEmpty)
            .toList();
        final folder = parts.length > 1 ? parts.first : '本地音频';
        final chapter = Chapter(
          id: entity.path,
          title: name,
          url: Uri.file(entity.path).toString(),
          extra: <String, dynamic>{'path': entity.path},
        );
        grouped.putIfAbsent(folder, () => <Chapter>[]).add(chapter);
      }
    } on FileSystemException {
      // 目录不存在 / 无权限时返回空书架，而不是把异常抛给上层。
      return <Book>[];
    }

    return grouped.entries.map((MapEntry<String, List<Chapter>> entry) {
      final chapters = entry.value
        ..sort(
          (Chapter a, Chapter b) => TextUtils.naturalCompare(a.title, b.title),
        );
      return Book.create(
        sourceId: id,
        rawId: entry.key,
        title: entry.key,
        author: '本地文件',
        sourceUrl: Uri.directory(root.path).toString(),
        category: '本地音频',
        chapters: chapters,
      );
    }).toList();
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) => _load();

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final query = keyword.trim().toLowerCase();
    final books = await _load();
    if (query.isEmpty) return books;
    return books
        .where(
          (Book book) =>
              book.title.toLowerCase().contains(query) ||
              book.chapters.any(
                (Chapter c) => c.title.toLowerCase().contains(query),
              ),
        )
        .toList();
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final path = '${chapter.extra['path'] ?? ''}';
    final url = chapter.url ?? (path.isEmpty ? '' : Uri.file(path).toString());
    if (url.isEmpty) throw Exception('本地章节没有地址');
    return Playable(kind: PlayableKind.audio, url: url);
  }
}
