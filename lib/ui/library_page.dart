import 'package:flutter/material.dart';

import '../models.dart';
import '../services/app_controller.dart';
import '../services/library_store.dart';
import '../services/text_utils.dart';
import 'app_scope.dart';
import 'book_detail_page.dart';
import 'theme.dart';
import 'widgets.dart';

class LibraryPage extends StatelessWidget {
  const LibraryPage({Key? key}) : super(key: key);

  Future<void> _open(BuildContext context, Book book) async {
    final detailed = await AppScope.of(context).openBook(book);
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
    final AppController app = AppScope.of(context);
    return AnimatedBuilder(
      animation: app.library,
      builder: (BuildContext context, Widget? child) {
        final int favorites = app.library.favorites.length;
        final int history = app.library.history.length;
        return DefaultTabController(
          length: 2,
          child: Scaffold(
            body: SafeArea(
              bottom: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  PageHeader(
                    title: '书架',
                    subtitle: '$favorites 本收藏 · $history 条收听记录',
                  ),
                  const SizedBox(height: 8),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: AppTheme.gutter),
                    child: TabBar(
                      isScrollable: true,
                      tabs: <Widget>[
                        Tab(text: '收藏'),
                        Tab(text: '最近播放'),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: TabBarView(
                      children: <Widget>[
                        _favorites(context, app.library.favorites),
                        _history(context, app.library.history),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _favorites(BuildContext context, List<Book> books) {
    if (books.isEmpty) {
      return const EmptyView(
        icon: Icons.favorite_border_rounded,
        title: '书架还是空的',
        message: '在发现页或搜索结果里点开一本书，右上角就能加入书架。',
      );
    }
    final double available =
        MediaQuery.of(context).size.width - AppTheme.gutter * 2;
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(
        AppTheme.gutter,
        20,
        AppTheme.gutter,
        24,
      ),
      gridDelegate: BookGridMetrics.delegate(available),
      itemCount: books.length,
      itemBuilder: (BuildContext context, int index) {
        final Book book = books[index];
        return BookCard(book: book, onTap: () => _open(context, book));
      },
    );
  }

  Widget _history(BuildContext context, List<LibraryEntry> entries) {
    if (entries.isEmpty) {
      return const EmptyView(
        icon: Icons.history_rounded,
        title: '还没有收听记录',
        message: '播放任意一集后，进度会自动记在这里，下次接着听。',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        AppTheme.gutter,
        16,
        AppTheme.gutter,
        24,
      ),
      itemCount: entries.length,
      separatorBuilder: (BuildContext context, int index) =>
          const SizedBox(height: 10),
      itemBuilder: (BuildContext context, int index) {
        final LibraryEntry entry = entries[index];
        final double? progress = _progressOf(entry);
        final Widget card = BookTileCard(
          book: entry.book,
          onTap: () => _open(context, entry.book),
          progress: progress,
          progressLabel: <String>[
            '听到 ${TextUtils.formatDuration(entry.position)}',
            _chapterTitle(entry),
          ].where((String value) => value.isNotEmpty).join(' · '),
        );
        return Dismissible(
          key: ValueKey<String>('history-${entry.book.id}'),
          direction: DismissDirection.endToStart,
          background: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 24),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.errorContainer,
              borderRadius: BorderRadius.circular(AppTheme.rLg),
            ),
            child: Icon(
              Icons.delete_outline_rounded,
              color: Theme.of(context).colorScheme.onErrorContainer,
            ),
          ),
          onDismissed: (_) =>
              AppScope.of(context).library.removeHistory(entry.book.id),
          child: card,
        );
      },
    );
  }

  double? _progressOf(LibraryEntry entry) {
    for (final Chapter chapter in entry.book.chapters) {
      if (chapter.id == entry.chapterId) {
        final Duration? total = chapter.duration;
        if (total == null || total.inSeconds == 0) return null;
        return entry.position.inSeconds / total.inSeconds;
      }
    }
    final Duration? first =
        entry.book.chapters.isEmpty ? null : entry.book.chapters.first.duration;
    if (first == null || first.inSeconds == 0) return null;
    return entry.position.inSeconds / first.inSeconds;
  }

  String _chapterTitle(LibraryEntry entry) {
    for (final Chapter chapter in entry.book.chapters) {
      if (chapter.id == entry.chapterId) return chapter.title;
    }
    return '';
  }
}
