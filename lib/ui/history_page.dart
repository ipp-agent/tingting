import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/app_controller.dart';
import '../services/library_store.dart';
import '../services/text_utils.dart';
import 'app_scope.dart';
import 'book_detail_page.dart';
import 'theme.dart';
import 'widgets.dart';

/// 「历史」页：最近听过什么、听到哪一集，滑动即可删除。
class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key});

  Future<void> _open(BuildContext context, Book book) async {
    final Book detailed = await AppScope.of(context).openBook(book);
    if (!context.mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (BuildContext context) => BookDetailPage(book: detailed),
      ),
    );
  }

  Future<void> _clear(BuildContext context) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('清空收听记录？'),
        content: const Text('收藏不受影响，下次播放会重新记录进度。'),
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
      AppScope.of(context).library.clearHistory();
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    return AnimatedBuilder(
      animation: app.library,
      builder: (BuildContext context, Widget? child) {
        final List<LibraryEntry> entries = app.library.history;
        return SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              PageHeader(
                title: '历史',
                subtitle: entries.isEmpty ? '还没有收听记录' : '${entries.length} 条记录',
                leading: const NavDrawerButton(),
                action: entries.isEmpty
                    ? null
                    : TextButton.icon(
                        onPressed: () => _clear(context),
                        icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                        label: const Text('清空'),
                      ),
              ),
              Expanded(
                child: entries.isEmpty
                    ? const EmptyView(
                        icon: Icons.history_rounded,
                        title: '还没有收听记录',
                        message: '播放任意一集后，进度会自动记在这里，下次接着听。',
                      )
                    : _list(context, entries),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _list(BuildContext context, List<LibraryEntry> entries) {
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
        final Widget card = BookTileCard(
          book: entry.book,
          onTap: () => _open(context, entry.book),
          progress: entry.progress,
          progressLabel: <String>[
            '听到 ${TextUtils.formatDuration(entry.position)}',
            entry.chapterTitle,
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
}
