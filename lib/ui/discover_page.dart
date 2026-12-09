import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/app_controller.dart';
import '../services/library_store.dart';
import '../services/text_utils.dart';
import '../sources/source.dart';
import 'app_scope.dart';
import 'book_detail_page.dart';
import 'import_dialog.dart';
import 'theme.dart';
import 'widgets.dart';

class DiscoverPage extends StatefulWidget {
  const DiscoverPage({super.key});

  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage> {
  String? _sourceId;
  String _category = '';
  List<Book> _books = <Book>[];
  List<String> _failedSources = <String>[];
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
      final AppController app = AppScope.of(context);
      final SourceQueryResult result = await app.catalog(
        sourceId: _sourceId,
        category: _category,
      );
      if (!mounted) return;
      setState(() {
        _books = result.books;
        _failedSources = result.failedSources;
        // 全部源都挂了才展示整页错误；部分失败时保留能拿到的内容。
        _error = result.books.isEmpty && result.hasFailures
            ? '${result.failedSources.join('、')} 暂时不可用，下拉刷新重试'
            : null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openBook(Book book) async {
    final AppController app = AppScope.of(context);
    final Book detailed = await app.openBook(book);
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (BuildContext context) => BookDetailPage(book: detailed),
      ),
    );
  }

  Future<void> _import() async {
    final AppController app = AppScope.of(context);
    final String? input = await showImportDialog(context);
    if (input == null || input.isEmpty) return;
    try {
      final Book? book = await app.importLink(input);
      if (!mounted) return;
      if (book == null) {
        _snack('没有数据源能识别这个链接');
        return;
      }
      await _openBook(book);
    } catch (error) {
      if (!mounted) return;
      _snack('导入失败：$error');
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    final List<ContentSource> sources = app.sources
        .where(
          (ContentSource source) =>
              app.settings.isEnabled(source.id) && source.supportsCatalog,
        )
        .toList();
    final ContentSource? selected = _sourceId == null
        ? null
        : app.sourceOf(_sourceId!);
    final List<String> categories =
        selected != null && selected.categories.isNotEmpty
        ? selected.categories
        : const <String>['有声小说', '评书', '相声', '播客'];

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _load,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: <Widget>[
              SliverToBoxAdapter(
                child: PageHeader(
                  title: '拾音听书',
                  subtitle: '插件化数据源 · 想听什么由你决定',
                  action: TonalIconButton(
                    icon: Icons.add_link_rounded,
                    tooltip: '导入链接',
                    size: 48,
                    iconSize: 22,
                    onPressed: _import,
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 44,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(
                      AppTheme.gutter,
                      6,
                      AppTheme.gutter,
                      0,
                    ),
                    itemCount: sources.length + 1,
                    separatorBuilder: (BuildContext context, int index) =>
                        const SizedBox(width: 8),
                    itemBuilder: (BuildContext context, int index) {
                      if (index == 0) {
                        return Center(
                          child: ChoicePill(
                            label: '全部',
                            selected: _sourceId == null,
                            onTap: () {
                              setState(() => _sourceId = null);
                              _load();
                            },
                          ),
                        );
                      }
                      final ContentSource source = sources[index - 1];
                      final bool isSelected = _sourceId == source.id;
                      return Center(
                        child: ChoicePill(
                          label: source.name,
                          selected: isSelected,
                          onTap: () {
                            setState(() {
                              _sourceId = source.id;
                              _category = '';
                            });
                            _load();
                          },
                        ),
                      );
                    },
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 10, bottom: 4),
                  child: PillTabs(
                    labels: <String>['推荐', ...categories],
                    index: _category.isEmpty
                        ? 0
                        : categories.indexOf(_category) + 1,
                    onChanged: (int index) {
                      setState(
                        () =>
                            _category = index == 0 ? '' : categories[index - 1],
                      );
                      _load();
                    },
                  ),
                ),
              ),
              if (app.library.history.isNotEmpty)
                SliverToBoxAdapter(
                  child: _continueCard(app.library.history.first),
                ),
              SliverToBoxAdapter(
                child: SectionHeader(
                  title: _category.isEmpty ? '为你推荐' : _category,
                  subtitle: _loading && _books.isEmpty
                      ? '正在聚合各数据源…'
                      : '${_books.length} 个节目 · ${sources.length} 个数据源',
                ),
              ),
              ..._contentSlivers(context, app),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _contentSlivers(BuildContext context, AppController app) {
    if (_loading && _books.isEmpty) {
      return <Widget>[
        const SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: EdgeInsets.only(bottom: 80),
            child: LoadingView(message: '正在从各数据源取内容…'),
          ),
        ),
      ];
    }
    if (_error != null) {
      return <Widget>[
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 60),
            child: EmptyView(
              icon: Icons.cloud_off_rounded,
              title: '加载失败',
              message: '$_error\n可以在「设置」里检查数据源配置。',
              actionLabel: '重试',
              onAction: _load,
            ),
          ),
        ),
      ];
    }
    if (_books.isEmpty) {
      return <Widget>[
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 60),
            child: EmptyView(
              icon: Icons.library_music_outlined,
              title: '这里还没有内容',
              message: '先启用一个数据源，或直接粘贴分享链接导入。',
              actionLabel: '导入链接',
              onAction: _import,
            ),
          ),
        ),
      ];
    }

    final double available =
        MediaQuery.of(context).size.width - AppTheme.gutter * 2;

    return <Widget>[
      if (_failedSources.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTheme.gutter,
              0,
              AppTheme.gutter,
              12,
            ),
            child: _partialFailureNotice(),
          ),
        ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(
          AppTheme.gutter,
          0,
          AppTheme.gutter,
          0,
        ),
        sliver: SliverGrid(
          gridDelegate: BookGridMetrics.delegate(available),
          delegate: SliverChildBuilderDelegate((
            BuildContext context,
            int index,
          ) {
            final Book book = _books[index];
            return BookCard(
              book: book,
              sourceLabel: app.sourceOf(book.sourceId)?.name ?? book.sourceId,
              onTap: () => _openBook(book),
            );
          }, childCount: _books.length),
        ),
      ),
    ];
  }

  Widget _partialFailureNotice() {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: scheme.errorContainer.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(AppTheme.rMd),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.cloud_off_rounded,
            size: 18,
            color: scheme.onErrorContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${_failedSources.join('、')} 暂时不可用，其余源的内容已显示',
              style: theme.textTheme.bodySmall!.copyWith(
                color: scheme.onErrorContainer,
              ),
            ),
          ),
          TextButton(onPressed: _load, child: const Text('刷新')),
        ],
      ),
    );
  }

  Widget _continueCard(LibraryEntry entry) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Book book = entry.book;
    final String chapterTitle = entry.chapterTitle;
    final double progress = entry.progress ?? 0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppTheme.gutter,
        12,
        AppTheme.gutter,
        0,
      ),
      child: Material(
        color: AppTheme.containerOf(scheme),
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openBook(book),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: <Widget>[
                CoverImage(
                  url: book.coverUrl,
                  title: book.title,
                  width: 52,
                  height: 68,
                  radius: AppTheme.rSm,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const InfoPill(
                        label: '继续收听',
                        icon: Icons.play_arrow_rounded,
                        tone: InfoPillTone.primary,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        book.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        <String>[
                          if (chapterTitle.isNotEmpty) chapterTitle,
                          '听到 ${TextUtils.formatDuration(entry.position)}',
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall!.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ProgressLine(value: progress),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                TonalIconButton(
                  icon: Icons.play_arrow_rounded,
                  tooltip: '继续播放',
                  size: 44,
                  iconSize: 22,
                  filled: true,
                  onPressed: () => _openBook(book),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
