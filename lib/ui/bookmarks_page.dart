import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/library_store.dart';
import '../services/text_utils.dart';
import 'app_scope.dart';
import 'player_page.dart';
import 'theme.dart';
import 'widgets.dart';

/// 本地位置书签列表。点击条目只展示关联信息，不依赖播放器或控制器新接口。
class BookmarksPage extends StatelessWidget {
  const BookmarksPage({super.key});

  Book? _bookFor(LibraryStore library, String bookId) {
    for (final Book book in library.favorites) {
      if (book.id == bookId) return book;
    }
    for (final LibraryEntry entry in library.history) {
      if (entry.book.id == bookId) return entry.book;
    }
    return null;
  }

  String _formatDate(DateTime value) {
    final DateTime local = value.toLocal();
    String two(int number) => number.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  void _showDetails(BuildContext context, Bookmark bookmark, Book? book) {
    showDialog<void>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(book?.title ?? '书签信息'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _detailLine('章节', bookmark.chapterTitle),
            _detailLine('位置', TextUtils.formatDuration(bookmark.position)),
            _detailLine('添加时间', _formatDate(bookmark.createdAt)),
            if (bookmark.note.isNotEmpty) _detailLine('备注', bookmark.note),
            if (book == null) _detailLine('书籍 ID', bookmark.bookId),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
          if (book != null)
            FilledButton(
              onPressed: () {
                Navigator.pop(context);
                _playBookmark(context, bookmark, book);
              },
              child: const Text('播放此位置'),
            ),
        ],
      ),
    );
  }

  Future<void> _playBookmark(
    BuildContext context,
    Bookmark bookmark,
    Book book,
  ) async {
    final app = AppScope.of(context);
    try {
      final Book detailed = await app.openBook(book);
      Chapter? target;
      for (final Chapter chapter in detailed.chapters) {
        if (chapter.id == bookmark.chapterId) {
          target = chapter;
          break;
        }
      }
      if (target == null || !context.mounted) {
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('找不到书签对应章节')));
        }
        return;
      }
      final String? external = await app.play(detailed, target);
      if (external == null) await app.player.seek(bookmark.position);
      if (!context.mounted) return;
      if (external != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('这个章节需要到来源页面播放')));
        return;
      }
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (BuildContext context) => const PlayerPage(),
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('书签播放失败：$error')));
    }
  }

  Widget _detailLine(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 3),
          Text(value.isEmpty ? '未命名章节' : value),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final LibraryStore library = AppScope.of(context).library;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: AnimatedBuilder(
          animation: library,
          builder: (BuildContext context, Widget? child) {
            final List<Bookmark> bookmarks = library.bookmarks;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                PageHeader(
                  title: '书签',
                  subtitle: bookmarks.isEmpty
                      ? '还没有位置书签'
                      : '${bookmarks.length} 条记录',
                  leading: Navigator.canPop(context)
                      ? TonalIconButton(
                          icon: Icons.arrow_back_rounded,
                          tooltip: '返回',
                          size: 44,
                          iconSize: 22,
                          onPressed: () => Navigator.maybePop(context),
                        )
                      : const NavDrawerButton(),
                ),
                Expanded(
                  child: bookmarks.isEmpty
                      ? const EmptyView(
                          icon: Icons.bookmark_border_rounded,
                          title: '还没有书签',
                          message: '在书籍详情页点“添加当前位置书签”，就能为当前一集的位置留下备注。',
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(
                            AppTheme.gutter,
                            16,
                            AppTheme.gutter,
                            24,
                          ),
                          itemCount: bookmarks.length,
                          separatorBuilder: (BuildContext context, int index) =>
                              const SizedBox(height: 8),
                          itemBuilder: (BuildContext context, int index) {
                            final Bookmark bookmark = bookmarks[index];
                            final Book? book = _bookFor(
                              library,
                              bookmark.bookId,
                            );
                            return Card(
                              child: ListTile(
                                onTap: () =>
                                    _showDetails(context, bookmark, book),
                                leading: book == null
                                    ? const CircleAvatar(
                                        child: Icon(
                                          Icons.bookmark_outline_rounded,
                                        ),
                                      )
                                    : CoverImage(
                                        url: book.coverUrl,
                                        title: book.title,
                                        width: 42,
                                        height: 56,
                                        radius: AppTheme.rSm,
                                      ),
                                title: Text(
                                  book?.title ?? bookmark.chapterTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  <String>[
                                    if (book != null) bookmark.chapterTitle,
                                    TextUtils.formatDuration(bookmark.position),
                                    if (bookmark.note.isNotEmpty) bookmark.note,
                                  ].join(' · '),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: IconButton(
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                  ),
                                  tooltip: '删除书签',
                                  onPressed: () =>
                                      library.removeBookmark(bookmark.id),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
