import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../ebook/ebook_models.dart';
import '../ebook/ebook_store.dart';
import '../ebook/tts_service.dart';
import 'ebook_reader_page.dart';

class EbookLibraryPage extends StatefulWidget {
  const EbookLibraryPage({required this.store, required this.tts, super.key});

  final EbookStore store;
  final TtsService tts;

  @override
  State<EbookLibraryPage> createState() => _EbookLibraryPageState();
}

class _EbookLibraryPageState extends State<EbookLibraryPage> {
  bool _importing = false;

  Future<void> _import() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final FilePickerResult? result = await FilePicker.platform.pickFiles(
        dialogTitle: '导入一本电子书',
        type: FileType.custom,
        allowedExtensions: const <String>[
          'txt',
          'epub',
          'pdf',
          'mobi',
          'azw',
          'azw3',
        ],
        allowMultiple: false,
        allowCompression: false,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final PlatformFile file = result.files.single;
      late final EbookBook book;
      if (file.path != null) {
        book = await widget.store.importFile(file.path!);
      } else if (file.bytes != null) {
        book = await widget.store.importBytes(file.bytes!, file.name);
      } else {
        throw const EbookStoreException('无法读取所选文件');
      }
      if (!mounted) return;
      _toast('已导入《${book.title}》');
    } catch (error) {
      if (mounted) _toast('导入失败：$error');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _open(EbookBook book) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) =>
            EbookReaderPage(store: widget.store, tts: widget.tts, book: book),
      ),
    );
  }

  Future<void> _delete(EbookBook book) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('删除电子书'),
        content: Text('确定删除《${book.title}》及阅读进度吗？'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.store.deleteBook(book.id);
    } catch (error) {
      if (mounted) _toast('删除失败：$error');
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('电子书书架'),
        actions: <Widget>[
          IconButton(
            tooltip: '导入 TXT / EPUB / PDF / MOBI / AZW / AZW3',
            onPressed: _importing ? null : _import,
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: widget.store,
        builder: (BuildContext context, Widget? child) {
          final List<EbookBook> books = widget.store.books;
          if (books.isEmpty) {
            return LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) =>
                  SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                      ),
                      child: const Padding(
                        padding: EdgeInsets.all(32),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            Icon(Icons.menu_book_outlined, size: 64),
                            SizedBox(height: 16),
                            Text(
                              '还没有电子书',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            SizedBox(height: 8),
                            Text(
                              '点击右上角导入 TXT、EPUB、PDF、MOBI、AZW 或 AZW3 文件。',
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: books.length,
            separatorBuilder: (BuildContext context, int index) =>
                const SizedBox(height: 8),
            itemBuilder: (BuildContext context, int index) {
              final EbookBook book = books[index];
              final int chapter = book.chapterCount == 0
                  ? 0
                  : (book.position.chapterIndex + 1).clamp(
                      1,
                      book.chapterCount,
                    );
              return Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  leading: CircleAvatar(child: Text(book.format.label)),
                  title: Text(
                    book.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${book.author.isEmpty ? book.fileName : book.author}\n'
                    '${book.chapterCount} 章 · 读到第 $chapter 章',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  isThreeLine: true,
                  trailing: IconButton(
                    tooltip: '删除',
                    onPressed: () => _delete(book),
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
                  onTap: () => _open(book),
                ),
              );
            },
          );
        },
      ),
      bottomNavigationBar: _importing
          ? const SafeArea(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 12),
                    Flexible(child: Text('正在解析并导入，请稍候…')),
                  ],
                ),
              ),
            )
          : null,
    );
  }
}
