import 'package:flutter/material.dart';

import '../models.dart';
import '../services/app_controller.dart';
import '../sources/source.dart';
import 'app_scope.dart';
import 'book_detail_page.dart';
import 'import_dialog.dart';
import 'widgets.dart';

class DiscoverPage extends StatefulWidget {
  const DiscoverPage({Key? key}) : super(key: key);

  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage> {
  String? _sourceId;
  String _category = '';
  List<Book> _books = <Book>[];
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final app = AppScope.of(context);
      final books = await app.catalog(
        sourceId: _sourceId,
        category: _category,
      );
      if (!mounted) return;
      setState(() => _books = books);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openBook(Book book) async {
    final app = AppScope.of(context);
    final detailed = await app.openBook(book);
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (BuildContext context) => BookDetailPage(book: detailed),
      ),
    );
  }

  Future<void> _import() async {
    final app = AppScope.of(context);
    final input = await showImportDialog(context);
    if (input == null || input.isEmpty) return;
    try {
      final book = await app.importLink(input);
      if (!mounted) return;
      if (book == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('没有数据源能识别这个链接')),
        );
        return;
      }
      await _openBook(book);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导入失败：$error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final sources = app.sources
        .where((ContentSource source) =>
            app.settings.isEnabled(source.id) && source.supportsCatalog)
        .toList();
    final selected = _sourceId == null
        ? null
        : app.sourceOf(_sourceId!);
    final categories = selected != null && selected.categories.isNotEmpty
        ? selected.categories
        : const <String>['有声小说', '评书', '相声', '播客'];

    return Scaffold(
      appBar: AppBar(
        title: const Text('拾音听书'),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.add_link),
            tooltip: '导入链接',
            onPressed: _import,
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          SizedBox(
            height: 46,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: sources.length + 1,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (BuildContext context, int index) {
                if (index == 0) {
                  return ChoiceChip(
                    label: const Text('全部'),
                    selected: _sourceId == null,
                    onSelected: (_) {
                      setState(() => _sourceId = null);
                      _load();
                    },
                  );
                }
                final source = sources[index - 1];
                return ChoiceChip(
                  label: Text(source.name),
                  selected: _sourceId == source.id,
                  onSelected: (_) {
                    setState(() {
                      _sourceId = source.id;
                      _category = '';
                    });
                    _load();
                  },
                );
              },
            ),
          ),
          SizedBox(
            height: 42,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: categories.length + 1,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (BuildContext context, int index) {
                if (index == 0) {
                  return FilterChip(
                    label: const Text('推荐'),
                    selected: _category.isEmpty,
                    onSelected: (_) {
                      setState(() => _category = '');
                      _load();
                    },
                  );
                }
                final category = categories[index - 1];
                return FilterChip(
                  label: Text(category),
                  selected: _category == category,
                  onSelected: (_) {
                    setState(() => _category = category);
                    _load();
                  },
                );
              },
            ),
          ),
          Expanded(
            child: _buildBody(app),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(AppController app) {
    if (_loading && _books.isEmpty) return const LoadingView();
    if (_error != null) {
      return EmptyView(
        message: '加载失败：$_error\n可以在设置里检查数据源配置。',
        icon: Icons.cloud_off,
      );
    }
    if (_books.isEmpty) {
      return const EmptyView(
        message: '还没有内容。先选择一个启用的数据源，或导入链接。',
        icon: Icons.library_music_outlined,
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.only(bottom: 12),
        itemCount: _books.length,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (BuildContext context, int index) {
          final book = _books[index];
          return BookTile(
            book: book,
            onTap: () => _openBook(book),
            trailing: Text(
              app.sourceOf(book.sourceId)?.name ?? book.sourceId,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          );
        },
      ),
    );
  }
}
