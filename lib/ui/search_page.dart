import 'package:flutter/material.dart';

import '../models.dart';
import '../sources/source.dart';
import 'app_scope.dart';
import 'book_detail_page.dart';
import 'import_dialog.dart';
import 'widgets.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({Key? key}) : super(key: key);

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final TextEditingController _controller = TextEditingController();
  String? _sourceId;
  List<Book> _results = <Book>[];
  bool _loading = false;
  String? _searched;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final keyword = _controller.text.trim();
    if (keyword.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
      _searched = keyword;
    });
    try {
      final app = AppScope.of(context);
      final books = await app.search(keyword, sourceId: _sourceId);
      if (!mounted) return;
      setState(() => _results = books);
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
    final sources = app.sources.where(
      (ContentSource source) =>
          app.settings.isEnabled(source.id) && source.supportsSearch,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('搜索'),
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
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: TextField(
              controller: _controller,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              decoration: InputDecoration(
                hintText: '搜索有声小说、评书、播客…',
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.send),
                  onPressed: _search,
                ),
              ),
            ),
          ),
          SizedBox(
            height: 42,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: sources.length + 1,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (BuildContext context, int index) {
                if (index == 0) {
                  return FilterChip(
                    label: const Text('全部源'),
                    selected: _sourceId == null,
                    onSelected: (_) => setState(() => _sourceId = null),
                  );
                }
                final source = sources.elementAt(index - 1);
                return FilterChip(
                  label: Text(source.name),
                  selected: _sourceId == source.id,
                  onSelected: (_) => setState(() => _sourceId = source.id),
                );
              },
            ),
          ),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) return const LoadingView(message: '正在问遍所有数据源…');
    if (_error != null) {
      return EmptyView(message: '搜索失败：$_error', icon: Icons.cloud_off);
    }
    if (_searched == null) {
      return const EmptyView(
        message: '输入关键词，多源一起搜。',
        icon: Icons.search,
      );
    }
    if (_results.isEmpty) {
      return EmptyView(message: '没有找到「$_searched」', icon: Icons.search_off);
    }
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 12),
      itemCount: _results.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (BuildContext context, int index) {
        final book = _results[index];
        return BookTile(
          book: book,
          onTap: () => _openBook(book),
          trailing: Text(
            AppScope.of(context).sourceOf(book.sourceId)?.name ?? book.sourceId,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        );
      },
    );
  }
}
