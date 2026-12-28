import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'ebook_models.dart';
import 'ebook_parser.dart';
import 'ebook_text.dart';

class EbookStoreException implements Exception {
  const EbookStoreException(this.message);

  final String message;

  @override
  String toString() => '电子书存储失败：$message';
}

class EbookStore extends ChangeNotifier {
  EbookStore({
    Directory? directory,
    Future<Directory> Function()? directoryProvider,
    EbookParser? parser,
    List<EbookBook> initialBooks = const <EbookBook>[],
  }) : _directory = directory, // ignore: prefer_initializing_formals
       _parser = parser ?? EbookParser(),
       _books = List<EbookBook>.of(initialBooks) {
    _directoryProvider = directoryProvider;
  }

  Directory? _directory;
  late final Future<Directory> Function()? _directoryProvider;
  final EbookParser _parser;
  List<EbookBook> _books;
  Future<void>? _initializing;
  int _sequence = 0;

  List<EbookBook> get books => List<EbookBook>.unmodifiable(_books);

  EbookBook? bookById(String id) {
    for (final EbookBook book in _books) {
      if (book.id == id) return book;
    }
    return null;
  }

  Future<void> initialize() => _initializing ??= _initialize();

  Future<void> _initialize() async {
    try {
      if (_directory == null) {
        final Directory documents = _directoryProvider == null
            ? await getApplicationDocumentsDirectory()
            : await _directoryProvider();
        _directory = Directory('${documents.path}/ebooks');
      }
      await _directory!.create(recursive: true);
      await Directory('${_directory!.path}/files').create(recursive: true);
      final File metadata = File('${_directory!.path}/library.json');
      if (!await metadata.exists()) return;
      final dynamic decoded = jsonDecode(await metadata.readAsString());
      if (decoded is! Map<String, dynamic> ||
          decoded['books'] is! List<dynamic>) {
        throw const FormatException('元数据根结构无效');
      }
      final List<EbookBook> loaded = <EbookBook>[];
      for (final dynamic item in decoded['books'] as List<dynamic>) {
        if (item is! Map<String, dynamic>) continue;
        final EbookBook book = EbookBook.fromJson(item);
        if (book.id.isNotEmpty && book.path.isNotEmpty) loaded.add(book);
      }
      _books = loaded;
      _sort();
      notifyListeners();
    } catch (error) {
      throw EbookStoreException('无法读取书架元数据：$error');
    }
  }

  Future<EbookBook> importFile(
    String sourcePath, {
    String? title,
    String? chapterPattern,
    String? encoding,
    EbookCharsetDecoder? charsetDecoder,
  }) async {
    await initialize();
    final File source = File(sourcePath);
    if (!await source.exists()) {
      throw const EbookStoreException('要导入的文件不存在');
    }
    final int length = await source.length();
    if (length > _parser.maxInputBytes) {
      throw const EbookStoreException('文件超过导入大小限制');
    }
    final Uint8List bytes = await source.readAsBytes();
    final String fileName = sourcePath.replaceAll('\\', '/').split('/').last;
    return _import(
      bytes,
      fileName,
      source: source,
      title: title,
      chapterPattern: chapterPattern,
      encoding: encoding,
      charsetDecoder: charsetDecoder,
    );
  }

  Future<EbookBook> importBytes(
    Uint8List bytes,
    String fileName, {
    String? title,
    String? chapterPattern,
    String? encoding,
    EbookCharsetDecoder? charsetDecoder,
  }) async {
    await initialize();
    return _import(
      bytes,
      fileName,
      title: title,
      chapterPattern: chapterPattern,
      encoding: encoding,
      charsetDecoder: charsetDecoder,
    );
  }

  Future<EbookBook> _import(
    Uint8List bytes,
    String fileName, {
    File? source,
    String? title,
    String? chapterPattern,
    String? encoding,
    EbookCharsetDecoder? charsetDecoder,
  }) async {
    final EbookDocument document = _parser.parse(
      bytes,
      fileName,
      title: title,
      chapterPattern: chapterPattern,
      encoding: encoding,
      charsetDecoder: charsetDecoder,
    );
    final String id = _newId();
    final File destination = File(
      '${_directory!.path}/files/$id.${document.format.name}',
    );
    try {
      if (source == null) {
        await destination.writeAsBytes(bytes, flush: true);
      } else {
        await source.copy(destination.path);
      }
      final EbookBook book = EbookBook(
        id: id,
        title: document.title,
        author: document.author,
        fileName: fileName,
        path: destination.path,
        format: document.format,
        addedAt: DateTime.now(),
        chapterCount: document.chapters.length,
        settings: EbookSettings(
          chapterPattern: chapterPattern,
          encoding: encoding,
        ),
      );
      _books = <EbookBook>[..._books, book];
      _sort();
      await _persist();
      notifyListeners();
      return book;
    } catch (error) {
      if (await destination.exists()) await destination.delete();
      if (error is EbookStoreException) rethrow;
      throw EbookStoreException('导入文件失败：$error');
    }
  }

  Future<EbookDocument> openBook(
    EbookBook book, {
    EbookCharsetDecoder? charsetDecoder,
  }) async {
    await initialize();
    final EbookBook current = bookById(book.id) ?? book;
    final File file = File(current.path);
    if (!await file.exists()) {
      throw const EbookStoreException('书籍文件已被移动或删除');
    }
    return _parser.parse(
      await file.readAsBytes(),
      current.fileName,
      title: current.title,
      chapterPattern: current.settings.chapterPattern,
      encoding: current.settings.encoding,
      charsetDecoder: charsetDecoder,
    );
  }

  Future<void> savePosition(String bookId, EbookPosition position) async {
    await initialize();
    if (position.chapterIndex < 0 ||
        position.segmentIndex < 0 ||
        position.characterOffset < 0) {
      throw const EbookStoreException('阅读位置不能为负数');
    }
    final EbookBook? book = bookById(bookId);
    if (book == null) return;
    _replace(book.copyWith(position: position));
    await _persist();
    notifyListeners();
  }

  Future<void> updateSettings(String bookId, EbookSettings settings) async {
    await initialize();
    if (!settings.speechRate.isFinite ||
        settings.speechRate < 0.1 ||
        settings.speechRate > 2.0) {
      throw const EbookStoreException('语速必须在 0.1 到 2.0 之间');
    }
    EbookTextProcessor.validateCleanupRules(settings.cleanupPatterns);
    if (settings.chapterPattern != null &&
        settings.chapterPattern!.isNotEmpty) {
      RegExp(settings.chapterPattern!);
    }
    final EbookBook? book = bookById(bookId);
    if (book == null) return;
    _replace(book.copyWith(settings: settings));
    await _persist();
    notifyListeners();
  }

  Future<void> deleteBook(String bookId) async {
    await initialize();
    final EbookBook? book = bookById(bookId);
    if (book == null) return;
    final File file = File(book.path);
    if (await file.exists()) await file.delete();
    _books = _books.where((EbookBook item) => item.id != bookId).toList();
    await _persist();
    notifyListeners();
  }

  Future<void> _persist() async {
    final File metadata = File('${_directory!.path}/library.json');
    await metadata.writeAsString(
      jsonEncode(<String, dynamic>{
        'version': 1,
        'books': _books.map((EbookBook book) => book.toJson()).toList(),
      }),
      flush: true,
    );
  }

  void _replace(EbookBook book) {
    _books = _books
        .map((EbookBook item) => item.id == book.id ? book : item)
        .toList();
  }

  void _sort() {
    _books.sort((EbookBook a, EbookBook b) => b.addedAt.compareTo(a.addedAt));
  }

  String _newId() {
    _sequence += 1;
    return '${DateTime.now().microsecondsSinceEpoch}-$_sequence';
  }
}
