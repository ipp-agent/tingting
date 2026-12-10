import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/app_controller.dart';
import 'app_scope.dart';
import 'book_detail_page.dart';
import 'theme.dart';
import 'widgets.dart';

/// 「收藏」页。收藏只是本地书架，和书源无关，所以单独一个 Tab。
class FavoritesPage extends StatelessWidget {
  const FavoritesPage({super.key});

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

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    return AnimatedBuilder(
      animation: app.library,
      builder: (BuildContext context, Widget? child) {
        final List<Book> books = app.library.favorites;
        return SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              PageHeader(
                title: '收藏',
                subtitle: books.isEmpty ? '还没有收藏的书' : '${books.length} 本',
                leading: const NavDrawerButton(),
              ),
              Expanded(
                child: books.isEmpty
                    ? const EmptyView(
                        icon: Icons.favorite_border_rounded,
                        title: '收藏夹是空的',
                        message: '在书源里点开一本书，详情页右上角的心形就能把它留在这里。',
                      )
                    : _grid(context, books),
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
        return BookCard(book: book, onTap: () => _open(context, book));
      },
    );
  }
}
