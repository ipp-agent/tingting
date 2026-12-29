import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/app_controller.dart';
import '../services/library_store.dart';
import '../sources/source.dart';
import 'app_scope.dart';
import 'book_detail_page.dart';
import 'player_page.dart';
import 'import_dialog.dart';
import 'search_page.dart';
import 'source_catalog_page.dart';
import 'theme.dart';
import 'widgets.dart';

/// 单个书源的内容页。
///
/// 顶部是书源名，下面那条导航就是**这个书源自己的模块**（各数据源自己声明的
/// 分类），换书源就换一套模块，不会出现「本地书库」这种写死的入口。
class SourceBrowsePage extends StatefulWidget {
  const SourceBrowsePage({super.key, required this.sourceId});

  final String sourceId;

  @override
  State<SourceBrowsePage> createState() => _SourceBrowsePageState();
}

class _SourceBrowsePageState extends State<SourceBrowsePage> {
  String _category = '';
  String _categoryTitle = '';
  int _categoryGroupIndex = 0;
  int _importTab = 0;
  List<SourceCategoryGroup> _categoryGroups = <SourceCategoryGroup>[];
  List<Book> _books = <Book>[];
  bool _categoryLoading = false;
  bool _loading = false;
  bool _gridMode = true;
  String? _categoryError;
  String? _error;

  ContentSource? get _source => AppScope.of(context).sourceOf(widget.sourceId);

  List<SourceCategoryTab> get _categoryTabs {
    if (_categoryGroupIndex < 0 ||
        _categoryGroupIndex >= _categoryGroups.length) {
      return const <SourceCategoryTab>[];
    }
    return _categoryGroups[_categoryGroupIndex].tabs;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadCategoryGroups());
  }

  /// 先加载源声明的目录，再用第一个有效分类加载内容。
  Future<void> _loadCategoryGroups() async {
    final ContentSource? source = _source;
    if (source == null || !source.supportsCatalog) return;
    setState(() {
      _categoryLoading = true;
      _categoryError = null;
      _error = null;
    });
    try {
      final List<SourceCategoryGroup> groups = await source.categoryGroups();
      if (!mounted) return;
      final int groupIndex = _categoryGroupIndex < groups.length
          ? _categoryGroupIndex
          : 0;
      final List<SourceCategoryTab> tabs = groups.isEmpty
          ? const <SourceCategoryTab>[]
          : groups[groupIndex].tabs;
      SourceCategoryTab? selected;
      for (final SourceCategoryTab tab in tabs) {
        if (tab.value == _category) selected = tab;
      }
      selected ??= tabs.isEmpty ? null : tabs.first;
      setState(() {
        _categoryGroups = groups;
        _categoryGroupIndex = groupIndex;
        _category = selected?.value ?? '';
        _categoryTitle = selected?.title ?? '';
        _categoryLoading = false;
      });
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _categoryLoading = false;
        _categoryError = error.toString();
        _loading = false;
        _books = <Book>[];
      });
    }
  }

  Future<void> _refresh() {
    if (_categoryError != null) return _loadCategoryGroups();
    return _load();
  }

  void _selectCategoryGroup(int index) {
    if (index < 0 || index >= _categoryGroups.length) return;
    final List<SourceCategoryTab> tabs = _categoryGroups[index].tabs;
    setState(() {
      _categoryGroupIndex = index;
      _category = tabs.isEmpty ? '' : tabs.first.value;
      _categoryTitle = tabs.isEmpty ? '' : tabs.first.title;
    });
    _load();
  }

  void _selectCategory(SourceCategoryTab tab) {
    setState(() {
      _category = tab.value;
      _categoryTitle = tab.title;
    });
    _load();
  }

  Future<void> _load() async {
    final ContentSource? source = _source;
    if (source == null ||
        !source.supportsCatalog ||
        _categoryLoading ||
        _categoryError != null) {
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final SourceQueryResult result = await AppScope.of(
        context,
      ).catalog(sourceId: source.id, category: _category);
      if (!mounted) return;
      setState(() {
        _books = result.books;
        _error = result.books.isEmpty && result.hasFailures
            ? '${source.name} 暂时不可用，稍后再试'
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
    if (book.extra['live'] == true) {
      await _playLive(book);
      return;
    }
    final Book detailed = await AppScope.of(context).openBook(book);
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (BuildContext context) => BookDetailPage(book: detailed),
      ),
    );
  }

  /// 电台没有目录，点一下就直接开播，靠底部迷你播放器继续操作。
  Future<void> _playLive(Book book) async {
    final AppController app = AppScope.of(context);
    try {
      final Book detailed = await app.openBook(book);
      if (detailed.chapters.isEmpty) {
        throw Exception('这个电台暂时没有直播地址');
      }
      await app.play(detailed, detailed.chapters.first);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('播放失败：$error')));
    }
  }

  Future<void> _import() async {
    final String? input = await showImportDialog(context);
    if (input == null || input.isEmpty || !mounted) return;
    try {
      final Book? book = await AppScope.of(context).importLink(input);
      if (!mounted) return;
      if (book == null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('没有数据源能识别这个链接')));
        return;
      }
      await _openBook(book);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('导入失败：$error')));
    }
  }

  void _searchHere() {
    final ContentSource? source = _source;
    if (source == null) return;
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (BuildContext context) => SearchPage(
          initialSourceId: source.id,
          title: '在「${source.name}」里搜索',
        ),
      ),
    );
  }

  Future<void> _changeLogin() async {
    final ContentSource? source = _source;
    if (source == null) return;
    final AppController app = AppScope.of(context);
    if (app.logins.isLoggedIn(source.id)) {
      await app.logout(source.id);
      return;
    }
    await app.openLogin(source.id);
    if (!mounted || !app.logins.isLoggedIn(source.id)) return;
    await _load();
  }

  /// 用户自己导入的 JSON 规则源只「停用」，不做删除。
  bool get _isCustom => widget.sourceId.startsWith('custom_');

  void _openSourceCatalog() {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const SourceCatalogPage(),
      ),
    );
  }

  /// AppBar 溢出菜单与失败空态共用的「取消订阅」入口：
  /// 确认 → 停用这个书源 → 回到书源列表并给出提示。
  Future<void> _unsubscribe() async {
    final ContentSource? source = _source;
    if (source == null) return;
    final AppController app = AppScope.of(context);
    // 弹窗会先关掉，页面也会被 pop，所以先把这两个状态取出来。
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final NavigatorState navigator = Navigator.of(context);
    final bool custom = _isCustom;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(custom ? '停用「${source.name}」？' : '取消订阅「${source.name}」？'),
        content: Text(
          custom
              ? '只会把这条书源从首页收起来，你导入的 JSON 规则仍然保留在源仓库里，'
                    '之后可以随时重新启用；规则不会被删除。'
              : '书源会从首页和搜索结果里移除，收藏与收听记录不受影响，'
                    '之后可以在「源仓库」里重新添加。',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('再想想'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(custom ? '停用' : '取消订阅'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await app.settings.setSourceEnabled(source.id, false);
    if (!mounted) return;
    navigator.pop();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          custom ? '已停用${source.name}，规则仍保留在源仓库' : '已取消订阅${source.name}',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ContentSource? source = _source;
    if (source == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('书源不可用')),
        body: const EmptyView(message: '这个书源已被移除，回到书源列表重新选择。'),
      );
    }
    final AppController app = AppScope.of(context);
    final bool importOnly = !source.supportsCatalog;
    final bool loggedIn = source.needsLogin && app.logins.isLoggedIn(source.id);

    return Scaffold(
      bottomNavigationBar: const SafeArea(top: false, child: MiniPlayer()),
      appBar: AppBar(
        titleSpacing: 16,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(source.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(
              source.description,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: <Widget>[
          if (source.supportsSearch)
            IconButton(
              icon: const Icon(Icons.search_rounded),
              tooltip: '在这个书源里搜索',
              onPressed: _searchHere,
            ),
          if (source.needsLogin)
            IconButton(
              icon: Icon(loggedIn ? Icons.logout_rounded : Icons.login_rounded),
              tooltip: loggedIn ? '退出${source.name}登录' : '登录${source.name}',
              onPressed: _changeLogin,
            ),
          if (source.supportsCatalog)
            IconButton(
              icon: Icon(
                _gridMode ? Icons.view_list_rounded : Icons.grid_view_rounded,
              ),
              tooltip: _gridMode ? '切换列表视图' : '切换网格视图',
              onPressed: () => setState(() => _gridMode = !_gridMode),
            ),
          if (source.supportsCatalog)
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              tooltip: '刷新',
              onPressed: _refresh,
            ),
          // 快捷退订：不用回源仓库翻列表，在这里就能把这个源收起来。
          PopupMenuButton<String>(
            tooltip: '更多操作',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (String value) {
              if (value == 'unsubscribe') {
                _unsubscribe();
              } else if (value == 'catalog') {
                _openSourceCatalog();
              }
            },
            itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
              PopupMenuItem<String>(
                value: 'unsubscribe',
                child: Row(
                  children: <Widget>[
                    const Icon(Icons.unsubscribe_outlined, size: 20),
                    const SizedBox(width: 10),
                    Text(_isCustom ? '停用这个书源' : '取消订阅'),
                  ],
                ),
              ),
              const PopupMenuItem<String>(
                value: 'catalog',
                child: Row(
                  children: <Widget>[
                    Icon(Icons.tune_rounded, size: 20),
                    SizedBox(width: 10),
                    Text('在源仓库中管理'),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (importOnly)
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 2),
              child: PillTabs(
                labels: const <String>['导入链接', '最近收听'],
                index: _importTab,
                onChanged: (int index) => setState(() => _importTab = index),
              ),
            ),
          if (!importOnly && _categoryGroups.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 2),
              child: PillTabs(
                labels: <String>[
                  for (final SourceCategoryGroup group in _categoryGroups)
                    group.title,
                ],
                index: _categoryGroupIndex,
                onChanged: _selectCategoryGroup,
              ),
            ),
          if (!importOnly && _categoryTabs.isNotEmpty)
            SizedBox(
              height: 54,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTheme.gutter,
                  vertical: 6,
                ),
                itemCount: _categoryTabs.length,
                separatorBuilder: (BuildContext context, int index) =>
                    const SizedBox(width: 8),
                itemBuilder: (BuildContext context, int index) {
                  final SourceCategoryTab tab = _categoryTabs[index];
                  return ChoicePill(
                    label: tab.title,
                    selected: tab.value == _category,
                    onTap: () => _selectCategory(tab),
                  );
                },
              ),
            ),
          Expanded(child: importOnly ? _importOnlyBody(source) : _body(source)),
        ],
      ),
    );
  }

  /// 只有分享链接的源也给它一套模块，界面结构和其他书源一致。
  Widget _importOnlyBody(ContentSource source) {
    if (_importTab == 1) return _recentList(source);
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(AppTheme.rMd),
              ),
              child: Icon(
                Icons.add_link_rounded,
                color: scheme.onPrimaryContainer,
                size: 30,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              '${source.name}只提供分享链接',
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              '它没有公开的浏览接口，把 App 里「分享 → 复制链接」得到的内容粘进来，'
              '就能解析出剧集并在官方页面播放。',
              style: theme.textTheme.bodySmall!.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.6,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            PrimaryButton(
              label: '粘贴链接导入',
              icon: Icons.content_paste_rounded,
              onPressed: _import,
            ),
          ],
        ),
      ),
    );
  }

  Widget _recentList(ContentSource source) {
    final AppController app = AppScope.of(context);
    final List<LibraryEntry> entries = app.library.history
        .where((LibraryEntry entry) => entry.book.sourceId == source.id)
        .toList();
    if (entries.isEmpty) {
      return EmptyView(
        icon: Icons.history_rounded,
        title: '还没有${source.name}的记录',
        message: '导入并播放一集后，这里会列出最近听过的内容。',
        actionLabel: '导入链接',
        onAction: _import,
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        AppTheme.gutter,
        16,
        AppTheme.gutter,
        28,
      ),
      itemCount: entries.length,
      separatorBuilder: (BuildContext context, int index) =>
          const SizedBox(height: 10),
      itemBuilder: (BuildContext context, int index) {
        final LibraryEntry entry = entries[index];
        return BookTileCard(
          book: entry.book,
          onTap: () => _openBook(entry.book),
          progress: entry.progress,
          progressLabel: entry.chapterTitle,
        );
      },
    );
  }

  Widget _body(ContentSource source) {
    if (!source.supportsCatalog) {
      return EmptyView(
        icon: Icons.link_rounded,
        title: '这个书源只能按链接打开',
        message: '${source.name} 没有可浏览的模块，把它的分享链接粘进来就能导入。',
        actionLabel: '导入链接',
        onAction: _import,
      );
    }
    if (_categoryLoading && _categoryGroups.isEmpty) {
      return LoadingView(message: '正在加载${source.name}频道…');
    }
    if (_categoryError != null) {
      return _LoadErrorView(
        message: _categoryError!,
        onRetry: _loadCategoryGroups,
        onUnsubscribe: _unsubscribe,
        unsubscribeLabel: _isCustom ? '停用这个书源' : '取消订阅',
      );
    }
    if (_loading && _books.isEmpty) {
      return LoadingView(message: '正在从 ${source.name} 取内容…');
    }
    if (_error != null) {
      // 用户在失败页最想做的往往不是反复重试，而是先把这个源退掉，
      // 所以失败空态除了「重试」再给一个「取消订阅」。
      return _LoadErrorView(
        message: '$_error',
        onRetry: _load,
        onUnsubscribe: _unsubscribe,
        unsubscribeLabel: _isCustom ? '停用这个书源' : '取消订阅',
      );
    }
    if (_books.isEmpty) {
      return EmptyView(
        icon: Icons.library_music_outlined,
        title: _categoryTitle.isEmpty ? '这个书源还没有内容' : '「$_categoryTitle」还没有内容',
        message: '换一个模块看看，或者下拉刷新。',
        actionLabel: '刷新',
        onAction: _load,
      );
    }

    final double available =
        MediaQuery.of(context).size.width - AppTheme.gutter * 2;
    return RefreshIndicator(
      onRefresh: _load,
      child: _gridMode
          ? GridView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                AppTheme.gutter,
                16,
                AppTheme.gutter,
                28,
              ),
              gridDelegate: BookGridMetrics.delegate(available),
              itemCount: _books.length,
              itemBuilder: (BuildContext context, int index) {
                final Book book = _books[index];
                return BookCard(
                  book: book,
                  live: book.extra['live'] == true,
                  onTap: () => _openBook(book),
                );
              },
            )
          : ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                AppTheme.gutter,
                16,
                AppTheme.gutter,
                28,
              ),
              itemCount: _books.length,
              separatorBuilder: (BuildContext context, int index) =>
                  const SizedBox(height: 10),
              itemBuilder: (BuildContext context, int index) {
                final Book book = _books[index];
                return BookTileCard(
                  book: book,
                  onTap: () => _openBook(book),
                  subtitle: book.extra['live'] == true
                      ? <String>[
                          if (book.author.isNotEmpty) book.author,
                          '直播中',
                        ].join(' · ')
                      : null,
                );
              },
            ),
    );
  }
}

/// 加载失败的空态：主操作是「重试」，次操作是「取消订阅」。
class _LoadErrorView extends StatelessWidget {
  const _LoadErrorView({
    required this.message,
    required this.onRetry,
    required this.onUnsubscribe,
    required this.unsubscribeLabel,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onUnsubscribe;
  final String unsubscribeLabel;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                color: AppTheme.containerOf(scheme),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.cloud_off_rounded,
                size: 36,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            Text('加载失败', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium!.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            TonalButton(onPressed: onRetry, label: '重试'),
            const SizedBox(height: 4),
            TextButton.icon(
              onPressed: onUnsubscribe,
              icon: const Icon(Icons.unsubscribe_outlined, size: 18),
              label: Text(unsubscribeLabel),
            ),
          ],
        ),
      ),
    );
  }
}
