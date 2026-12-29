import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/app_controller.dart';
import 'app_scope.dart';
import 'book_detail_page.dart';
import 'bookmarks_page.dart';
import 'launch_utils.dart';
import 'player_page.dart';
import 'theme.dart';
import 'widgets.dart';

/// 收藏排序方式；值持久化在 [SettingsStore.favoriteSort]。
const Map<String, String> _sortOptions = <String, String>{
  'recent': '默认顺序',
  'title': '书名',
  'author': '作者',
  'progress': '播放进度',
};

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
    final AppController app = AppScope.of(context);
    final Book detailed = await app.openBook(book);
    if (!context.mounted) return;
    if (app.settings.favoriteDirectPlay && detailed.chapters.isNotEmpty) {
      final entry = app.library.entryFor(detailed.id);
      final Chapter chapter = detailed.chapters.firstWhere(
        (Chapter c) => c.id == entry?.chapterId,
        orElse: () => detailed.chapters.first,
      );
      try {
        final String? external = await app.play(detailed, chapter);
        if (!context.mounted) return;
        if (external != null) {
          await launchExternal(context, external);
          return;
        }
      } catch (error) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('播放失败：$error')));
        return;
      }
      if (!context.mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (BuildContext context) => const PlayerPage(),
        ),
      );
      return;
    }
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

  List<Book> _sorted(List<Book> books, AppController app) {
    final List<Book> list = List<Book>.of(books);
    switch (app.settings.favoriteSort) {
      case 'title':
        list.sort((Book a, Book b) => a.title.compareTo(b.title));
        break;
      case 'author':
        list.sort((Book a, Book b) {
          final int byAuthor = a.author.compareTo(b.author);
          return byAuthor != 0 ? byAuthor : a.title.compareTo(b.title);
        });
        break;
      case 'progress':
        list.sort((Book a, Book b) {
          final double pa = app.library.entryFor(a.id)?.progress ?? 0;
          final double pb = app.library.entryFor(b.id)?.progress ?? 0;
          final int byProgress = pb.compareTo(pa);
          return byProgress != 0 ? byProgress : a.title.compareTo(b.title);
        });
        break;
      default:
        break;
    }
    return list;
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _onMenu(
    BuildContext context,
    String value,
    List<Book> allBooks,
    String selectedCategory,
  ) async {
    final AppController app = AppScope.of(context);
    if (value == 'rename') {
      await _renameCategory(context, app, selectedCategory);
      return;
    }
    if (value.startsWith('sort:')) {
      await app.settings.setFavoriteSort(value.substring('sort:'.length));
      return;
    }
    if (value == 'export') {
      if (allBooks.isEmpty) {
        _toast('还没有可导出的收藏');
        return;
      }
      await Clipboard.setData(ClipboardData(text: Book.encodeList(allBooks)));
      if (!mounted) return;
      _toast('已导出 ${allBooks.length} 本收藏到剪贴板');
      return;
    }
    if (value == 'import') {
      final ClipboardData? data = await Clipboard.getData(Clipboard.kTextPlain);
      final List<Book> books = _parseImported(data?.text ?? '');
      if (!mounted) return;
      if (books.isEmpty) {
        _toast('剪贴板里没有可导入的收藏 JSON');
        return;
      }
      final int added = app.library.importFavorites(books);
      _toast(added == 0 ? '剪贴板里的收藏都已在书架里' : '已导入 $added 本收藏');
    }
  }

  static List<Book> _parseImported(String text) {
    final String trimmed = text.trim();
    if (trimmed.isEmpty) return <Book>[];
    if (trimmed.startsWith('[')) return Book.decodeList(trimmed);
    if (trimmed.startsWith('{')) {
      try {
        final dynamic decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) {
          return <Book>[Book.fromJson(decoded)];
        }
      } catch (_) {
        // 非法 JSON 按空结果处理。
      }
    }
    return <Book>[];
  }

  Future<void> _renameCategory(
    BuildContext context,
    AppController app,
    String from,
  ) async {
    if (from == '全部') {
      _toast('先切换到要重命名的分类');
      return;
    }
    final TextEditingController controller = TextEditingController(
      text: from == '未分类' ? '' : from,
    );
    final String? target = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('重命名当前分类'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('把「$from」下的收藏改到新的分类名称：'),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              maxLength: 30,
              decoration: const InputDecoration(labelText: '新分类名称'),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('重命名'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (target == null) return;
    if (target.isEmpty) {
      if (mounted) _toast('分类名称不能为空');
      return;
    }
    final int changed = app.library.renameFavoriteCategory(from, target);
    if (!mounted) return;
    if (changed == 0) {
      _toast('没有找到属于「$from」的收藏');
      return;
    }
    setState(() => _category = target);
    _toast('已把 $changed 本收藏改到「$target」');
  }

  Widget _menu(
    BuildContext context,
    AppController app,
    List<Book> books,
    String selectedCategory,
  ) {
    final String currentSort = app.settings.favoriteSort;
    return PopupMenuButton<String>(
      tooltip: '更多选项',
      icon: const Icon(Icons.more_vert_rounded),
      onSelected: (String value) =>
          _onMenu(context, value, books, selectedCategory),
      itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          value: 'rename',
          enabled: selectedCategory != '全部',
          child: const Row(
            children: <Widget>[
              Icon(Icons.drive_file_rename_outline_rounded, size: 20),
              SizedBox(width: 12),
              Text('重命名当前分类'),
            ],
          ),
        ),
        const PopupMenuDivider(),
        for (final MapEntry<String, String> item in _sortOptions.entries)
          PopupMenuItem<String>(
            value: 'sort:${item.key}',
            child: Row(
              children: <Widget>[
                Icon(
                  currentSort == item.key
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 20,
                ),
                const SizedBox(width: 12),
                Text(item.value),
              ],
            ),
          ),
        const PopupMenuDivider(),
        const PopupMenuItem<String>(
          value: 'export',
          child: Row(
            children: <Widget>[
              Icon(Icons.copy_rounded, size: 20),
              SizedBox(width: 12),
              Text('导出到剪贴板'),
            ],
          ),
        ),
        const PopupMenuItem<String>(
          value: 'import',
          child: Row(
            children: <Widget>[
              Icon(Icons.content_paste_rounded, size: 20),
              SizedBox(width: 12),
              Text('从剪贴板导入'),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[app.library, app.settings]),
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
        final List<Book> visibleBooks = _sorted(
          _filter(books, selectedCategory),
          app,
        );
        return SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              PageHeader(
                title: '收藏',
                subtitle: books.isEmpty
                    ? '还没有收藏的书'
                    : '${visibleBooks.length} / ${books.length} 本 · ${_sortOptions[app.settings.favoriteSort] ?? ''}',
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
                      const SizedBox(width: 2),
                      TonalIconButton(
                        icon: _gridMode
                            ? Icons.view_list_outlined
                            : Icons.grid_view_outlined,
                        tooltip: _gridMode ? '切换为列表' : '切换为网格',
                        size: 42,
                        onPressed: () => setState(() => _gridMode = !_gridMode),
                      ),
                      _menu(context, app, books, selectedCategory),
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
        style: Theme.of(context).textTheme.labelSmall!
            .copyWith(color: scheme.onSurfaceVariant),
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
