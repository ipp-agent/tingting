import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/app_controller.dart';
import '../sources/source.dart';
import 'app_scope.dart';
import 'book_detail_page.dart';
import 'import_dialog.dart';
import 'theme.dart';
import 'widgets.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key, this.initialSourceId, this.title});

  /// 从某个书源进来时，默认只搜这个源。
  final String? initialSourceId;

  /// 页面标题，例如「在「喜马拉雅」里搜索」。
  final String? title;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final TextEditingController _controller = TextEditingController();
  late String? _sourceId = widget.initialSourceId;
  List<Book> _results = <Book>[];
  List<String> _failedSources = <String>[];
  bool _loading = false;
  String? _searched;
  String? _error;

  static const List<String> _hotKeywords = <String>[
    '三体',
    '郭德纲',
    '红楼梦',
    '明朝那些事儿',
    '睡前故事',
    '悬疑推理',
  ];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final String keyword = _controller.text.trim();
    if (keyword.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
      _searched = keyword;
    });
    try {
      final SourceQueryResult result = await AppScope.of(
        context,
      ).search(keyword, sourceId: _sourceId);
      if (!mounted) return;
      setState(() {
        _results = result.books;
        _failedSources = result.failedSources;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openBook(Book book) async {
    final detailed = await AppScope.of(context).openBook(book);
    if (!mounted) return;
    // ignore: use_build_context_synchronously
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (BuildContext context) => BookDetailPage(book: detailed),
      ),
    );
  }

  Future<void> _import() async {
    final String? input = await showImportDialog(context);
    if (input == null || input.isEmpty) return;
    try {
      // ignore: use_build_context_synchronously
      final Book? book = await AppScope.of(context).importLink(input);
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
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _useKeyword(String keyword) {
    _controller.text = keyword;
    _search();
  }

  @override
  Widget build(BuildContext context) {
    final List<ContentSource> sources = AppScope.of(context).sources
        .where(
          (ContentSource source) =>
              AppScope.of(context).settings.isEnabled(source.id) &&
              source.supportsSearch,
        )
        .toList();

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            PageHeader(
              title: widget.title ?? '搜索',
              subtitle: _sourceId == null
                  ? '一次问到 ${sources.length} 个已启用的数据源'
                  : '只在当前书源里搜索',
              leading: Navigator.canPop(context)
                  ? TonalIconButton(
                      icon: Icons.arrow_back_rounded,
                      tooltip: '返回',
                      size: 44,
                      iconSize: 22,
                      onPressed: () => Navigator.maybePop(context),
                    )
                  : null,
              action: TonalIconButton(
                icon: Icons.add_link_rounded,
                tooltip: '导入链接',
                size: 48,
                iconSize: 22,
                onPressed: _import,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTheme.gutter,
                12,
                AppTheme.gutter,
                4,
              ),
              child: _searchField(),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: PillTabs(
                labels: <String>[
                  '全部源',
                  ...sources.map((ContentSource source) => source.name),
                ],
                index: _sourceId == null
                    ? 0
                    : sources.indexWhere(
                            (ContentSource source) => source.id == _sourceId,
                          ) +
                          1,
                onChanged: (int index) {
                  setState(
                    () => _sourceId = index == 0 ? null : sources[index - 1].id,
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            Expanded(child: _buildBody(sources)),
          ],
        ),
      ),
    );
  }

  Widget _searchField() {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Container(
      height: 58,
      decoration: BoxDecoration(
        color: AppTheme.containerOf(scheme),
        borderRadius: BorderRadius.circular(29),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      padding: const EdgeInsets.only(left: 18, right: 8),
      child: Row(
        children: <Widget>[
          Icon(Icons.search_rounded, size: 22, color: scheme.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: _controller,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              style: theme.textTheme.bodyLarge,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: '搜索有声小说、评书、播客…',
                hintStyle: theme.textTheme.bodyLarge!.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                filled: false,
                isDense: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          if (_controller.text.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.close_rounded, size: 18),
              tooltip: '清空',
              visualDensity: VisualDensity.compact,
              onPressed: () => setState(_controller.clear),
            ),
          const SizedBox(width: 4),
          TonalIconButton(
            icon: Icons.arrow_forward_rounded,
            tooltip: '搜索',
            size: 40,
            iconSize: 19,
            filled: true,
            onPressed: _search,
          ),
        ],
      ),
    );
  }

  Widget _failedNotice() {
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
              '${_failedSources.join('、')} 暂时不可用，其余源的结果已显示',
              style: theme.textTheme.bodySmall!.copyWith(
                color: scheme.onErrorContainer,
              ),
            ),
          ),
          TextButton(onPressed: _search, child: const Text('重试')),
        ],
      ),
    );
  }

  Widget _buildBody(List<ContentSource> sources) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    if (_loading) return const LoadingView(message: '正在问遍所有数据源…');
    if (_error != null) {
      return EmptyView(
        icon: Icons.cloud_off_rounded,
        title: '搜索失败',
        message: _error!,
        actionLabel: '重试',
        onAction: _search,
      );
    }
    if (_searched == null) {
      return ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: <Widget>[
          const SectionHeader(title: '试试这些', subtitle: '点一下就能多源同搜'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppTheme.gutter),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _hotKeywords
                  .map(
                    (String keyword) => ActionChip(
                      label: Text(keyword),
                      onPressed: () => _useKeyword(keyword),
                    ),
                  )
                  .toList(),
            ),
          ),
          const SectionHeader(title: '已接入的搜索源'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppTheme.gutter),
            child: Card(
              child: Column(
                children: <Widget>[
                  for (int i = 0; i < sources.length; i++) ...<Widget>[
                    if (i > 0)
                      const Divider(height: 1, indent: 16, endIndent: 16),
                    ListTile(
                      leading: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: AppTheme.containerOf(scheme),
                          borderRadius: BorderRadius.circular(AppTheme.rSm),
                        ),
                        child: Icon(
                          Icons.podcasts_rounded,
                          size: 18,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      title: Text(
                        sources[i].name,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      subtitle: Text(
                        sources[i].description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall!.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      );
    }
    final List<Book> visibleResults = _sourceId == null
        ? _results
        : _results.where((Book book) => book.sourceId == _sourceId).toList();
    if (visibleResults.isEmpty) {
      return EmptyView(
        icon: Icons.search_off_rounded,
        title: '没有找到「$_searched」',
        message: _results.isNotEmpty
            ? '当前来源没有结果，切换到「全部源」查看其他来源。'
            : _failedSources.isEmpty
            ? '换个关键词，或者在「设置」里多启用几个数据源。'
            : '${_failedSources.length} 个数据源暂时不可用'
                  '（${_failedSources.join('、')}），换个关键词或稍后重试。',
        actionLabel: '重试',
        onAction: _search,
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        AppTheme.gutter,
        4,
        AppTheme.gutter,
        24,
      ),
      itemCount: visibleResults.length + 1,
      separatorBuilder: (BuildContext context, int index) =>
          const SizedBox(height: 10),
      itemBuilder: (BuildContext context, int index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  _sourceId == null
                      ? '「$_searched」共 ${_results.length} 个结果'
                      : '当前来源 ${visibleResults.length} 个 · 全部 ${_results.length} 个结果',
                  style: Theme.of(context).textTheme.bodySmall!.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                if (_failedSources.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  _failedNotice(),
                ],
              ],
            ),
          );
        }
        final Book book = visibleResults[index - 1];
        final String sourceName =
            AppScope.of(context).sourceOf(book.sourceId)?.name ?? '';
        return BookTileCard(
          book: book,
          subtitle: <String>[
            if (book.author.isNotEmpty) book.author,
            if (book.chapters.isNotEmpty) '${book.chapters.length} 集',
            if (sourceName.isNotEmpty) sourceName,
          ].join(' · '),
          onTap: () => _openBook(book),
        );
      },
    );
  }
}
