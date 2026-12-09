import 'package:flutter/material.dart';

import '../models.dart';
import '../services/library_store.dart';
import '../services/text_utils.dart';
import 'app_scope.dart';
import 'book_detail_page.dart';
import 'widgets.dart';

class LibraryPage extends StatelessWidget {
  const LibraryPage({Key? key}) : super(key: key);

  Future<void> _open(BuildContext context, Book book) async {
    final app = AppScope.of(context);
    final detailed = await app.openBook(book);
    // ignore: use_build_context_synchronously
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (BuildContext context) => BookDetailPage(book: detailed),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return AnimatedBuilder(
      animation: app.library,
      builder: (BuildContext context, Widget? child) {
        return DefaultTabController(
          length: 2,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('书架'),
              bottom: const TabBar(
                tabs: <Widget>[
                  Tab(text: '收藏'),
                  Tab(text: '最近播放'),
                ],
              ),
            ),
            body: TabBarView(
              children: <Widget>[
                _favorites(context, app.library.favorites),
                _history(context, app.library.history),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _favorites(BuildContext context, List<Book> books) {
    if (books.isEmpty) {
      return const EmptyView(message: '还没有收藏，去发现页找几本吧。', icon: Icons.favorite_border);
    }
    return ListView.separated(
      itemCount: books.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (BuildContext context, int index) {
        final book = books[index];
        return BookTile(book: book, onTap: () => _open(context, book));
      },
    );
  }

  Widget _history(BuildContext context, List<LibraryEntry> entries) {
    if (entries.isEmpty) {
      return const EmptyView(message: '还没有收听记录。', icon: Icons.history);
    }
    return ListView.separated(
      itemCount: entries.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (BuildContext context, int index) {
        final entry = entries[index];
        return Dismissible(
          key: ValueKey<String>('history-${entry.book.id}'),
          direction: DismissDirection.endToStart,
          background: Container(
            color: Colors.red.shade300,
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 20),
            child: const Icon(Icons.delete, color: Colors.white),
          ),
          onDismissed: (_) => AppScope.of(context).library.removeHistory(entry.book.id),
          child: ListTile(
            leading: CoverImage(url: entry.book.coverUrl),
            title: Text(entry.book.title),
            subtitle: Text(
              '${entry.chapterId} · 听到 ${TextUtils.formatDuration(entry.position)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () => _open(context, entry.book),
          ),
        );
      },
    );
  }
}
