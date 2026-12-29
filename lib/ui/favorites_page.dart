import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/app_controller.dart';
import 'app_scope.dart';
import 'book_detail_page.dart';
import 'bookmarks_page.dart';
import 'theme.dart';
import 'widgets.dart';

/// 「收藏」页。收藏只是本地书架，和书源无关，所以单独一个 Tab。
class FavoritesPage extends StatefulWidget {
  const FavoritesPage({super.key});

  @override
  State<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends State<FavoritesPage> {
  String _category = '全部';
  bool _gridMode = true;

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

  String _categoryOf(Book book) =>
      book.category.trim().isEmpty ? '未分类' : book.category.trim();

  String _statusOf(Book book) => _isCompleted(book) ? '完本' : '连载';

  List<Book> _filter(List<Book> books, String category) {
    if (category == '全部') return books;
    return books.where((Book book) => _categoryOf(book) == category).toList();
  }

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    return AnimatedBuilder(
      animation: app.library,
      builder: (BuildContext context, Widget? child) {
        final List<Book> books = app.library.favorites;
        final List<String> sortedCategories =
            <String>{'全部', ...books.map(_categoryOf)}.toList()
              ..sort((String a, String b) {
                if (a == '全部') return -1;
                if (b == '全部') return 1;
                return a.compareTo(b);
              });
        final String selectedCategory = sortedCategories.contains(_category)
            ? _category
            : '全部';
        final List<Book> visibleBooks = _filter(books, selectedCategory);
        return SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              PageHeader(
                title: '收藏',
                subtitle: books.isEmpty
                    ? '还没有收藏的书'
                    : '${visibleBooks.length} / ${books.length} 本',
                leading: const NavDrawerButton(),
                action: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    TonalIconButton(
                      icon: Icons.bookmarks_outlined,
                      tooltip: '查看书签',
                      size: 42,
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (BuildContext context) =>
                              const BookmarksPage(),
                        ),
                      ),
                    ),
                    if (books.isNotEmpty) ...<Widget>[
                      const SizedBox(width: 6),
                      TonalIconButton(
                        icon: _gridMode
                            ? Icons.view_list_outlined
                            : Icons.grid_view_outlined,
                        tooltip: _gridMode ? '切换为列表' : '切换为网格',
                        size: 42,
                        onPressed: () => setState(() => _gridMode = !_gridMode),
                      ),
                    ],
                  ],
                ),
              ),
              if (books.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                PillTabs(
                  labels: sortedCategories,
                  index: sortedCategories.indexOf(selectedCategory),
                  onChanged: (int index) =>
                      setState(() => _category = sortedCategories[index]),
                ),
              ],
              Expanded(
                child: books.isEmpty
                    ? const EmptyView(
                        icon: Icons.favorite_border_rounded,
                        title: '收藏夹是空的',
                        message: '在书源里点开一本书，详情页右上角的心形就能把它留在这里。',
                      )
                    : visibleBooks.isEmpty
                    ? const EmptyView(
                        icon: Icons.filter_list_off_rounded,
                        title: '这个分类还没有书',
                        message: '切换到其他分类看看。',
                      )
                    : _gridMode
                    ? _grid(context, visibleBooks)
                    : _list(context, visibleBooks),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _grid(BuildContext context, List<Book> books) {
    final double available =
        MediaQuery.of(context).size.width - AppTheme.gutter * 2;
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(
        AppTheme.gutter,
        16,
        AppTheme.gutter,
        24,
      ),
      gridDelegate: BookGridMetrics.delegate(available),
      itemCount: books.length,
      itemBuilder: (BuildContext context, int index) {
        final Book book = books[index];
        return Stack(
          children: <Widget>[
            Positioned.fill(
              child: BookCard(book: book, onTap: () => _open(context, book)),
            ),
            Positioned(
              top: 8,
              left: 8,
              right: 8,
              child: IgnorePointer(
                child: Row(
                  children: <Widget>[
                    Expanded(child: _gridBadge(_categoryOf(book))),
                    const SizedBox(width: 4),
                    _gridBadge(_statusOf(book)),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _gridBadge(String label) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(AppTheme.rXs),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: Theme.of(
          context,
        ).textTheme.labelSmall!.copyWith(color: scheme.onSurfaceVariant),
      ),
    );
  }

  Widget _list(BuildContext context, List<Book> books) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        AppTheme.gutter,
        16,
        AppTheme.gutter,
        24,
      ),
      itemCount: books.length,
      separatorBuilder: (BuildContext context, int index) =>
          const SizedBox(height: 8),
      itemBuilder: (BuildContext context, int index) {
        final Book book = books[index];
        final String narrator = _narratorOf(book);
        return BookTileCard(
          book: book,
          onTap: () => _open(context, book),
          subtitle: <String>[
            if (book.author.isNotEmpty) book.author,
            if (narrator.isNotEmpty) '演播 $narrator',
            '分类 ${_categoryOf(book)}',
            _statusOf(book),
          ].join(' · '),
        );
      },
    );
  }
}

String _narratorOf(Book book) => '${book.extra['narrator'] ?? ''}'.trim();

bool _isCompleted(Book book) {
  final dynamic completed = book.extra['completed'];
  if (completed is bool) return completed;
  final String status = '${book.extra['status'] ?? ''}';
  return status == 'completed' || status == '完本' || status == '已完结';
}
