import 'package:material_ui/material_ui.dart';

import '../services/app_controller.dart';
import '../services/audio_cache.dart';
import 'app_scope.dart';
import 'theme.dart';
import 'widgets.dart';

/// 缓存管理：看占了多少空间、按书删或一键清空。
class CachePage extends StatelessWidget {
  const CachePage({super.key});

  Future<void> _clearAll(BuildContext context) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('清空全部缓存？'),
        content: const Text('已下载的音频会被删除，下次播放需要重新联网。收藏与收听记录不受影响。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await AppScope.of(context).cache.clear();
    }
  }

  Future<void> _removeBook(BuildContext context, CachedBook book) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text('删除《${book.title}》的缓存？'),
        content: Text(
          '共 ${book.chapters.length} 集，${formatBytes(book.bytes)}。',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await AppScope.of(context).cache.removeBook(book.bookId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('缓存管理')),
      body: AnimatedBuilder(
        animation: app.cache,
        builder: (BuildContext context, Widget? child) {
          final List<CachedBook> books = app.cache.books;
          if (books.isEmpty) {
            return const EmptyView(
              icon: Icons.download_done_rounded,
              title: '还没有缓存',
              message: '在播放页点「缓存」，可以把当前集或整本书提前下载到本地，离线也能听。',
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '${books.length} 本 · 共 ${formatBytes(app.cache.totalBytes)}',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => _clearAll(context),
                      icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                      label: const Text('清空'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                  itemCount: books.length,
                  separatorBuilder: (BuildContext context, int index) =>
                      const SizedBox(height: 10),
                  itemBuilder: (BuildContext context, int index) {
                    final CachedBook book = books[index];
                    return Material(
                      color: AppTheme.containerOf(
                        Theme.of(context).colorScheme,
                      ),
                      borderRadius: BorderRadius.circular(AppTheme.rLg),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        contentPadding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                        leading: CoverImage(
                          url: book.coverUrl,
                          title: book.title,
                          width: 44,
                          height: 56,
                          radius: AppTheme.rSm,
                        ),
                        title: Text(
                          book.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${book.chapters.length} 集 · ${formatBytes(book.bytes)}',
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline_rounded),
                          tooltip: '删除这本书的缓存',
                          onPressed: () => _removeBook(context, book),
                        ),
                        onTap: () => _showChapters(context, book),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showChapters(BuildContext context, CachedBook book) async {
    final AppController app = AppScope.of(context);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) => SizedBox(
        height: MediaQuery.of(context).size.height * 0.55,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    book.title,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${book.chapters.length} 集 · ${formatBytes(book.bytes)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                itemCount: book.chapters.length,
                itemBuilder: (BuildContext context, int index) {
                  final CachedChapter chapter = book.chapters[index];
                  return ListTile(
                    dense: true,
                    title: Text(
                      chapter.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(formatBytes(chapter.bytes)),
                    trailing: IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18),
                      tooltip: '删除这一集',
                      onPressed: () async {
                        await app.cache.removeChapter(
                          book.bookId,
                          chapter.chapterId,
                        );
                        if (sheetContext.mounted) Navigator.pop(sheetContext);
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 体积格式化：1536 → 1.5 KB。
String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const List<String> units = <String>['B', 'KB', 'MB', 'GB'];
  double value = bytes.toDouble();
  int unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(value >= 100 || unit == 0 ? 0 : 1)} ${units[unit]}';
}
