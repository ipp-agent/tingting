import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/library_store.dart';
import '../services/text_utils.dart';
import 'app_scope.dart';
import 'player_page.dart';
import 'launch_utils.dart';
import 'theme.dart';
import 'widgets.dart';

class BookDetailPage extends StatefulWidget {
  const BookDetailPage({super.key, required this.book});

  final Book book;

  @override
  State<BookDetailPage> createState() => _BookDetailPageState();
}

class _BookDetailPageState extends State<BookDetailPage> {
  late Book _book;
  bool _loadingDetail = false;
  bool _expandDescription = false;
  bool _metadataApplied = false;
  bool _descending = false;
  String? _playingChapterId;
  final TextEditingController _chapterSearch = TextEditingController();
  final GlobalKey _resumeRowKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _book = widget.book;
    if (_book.chapters.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadDetail());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_metadataApplied) return;
    _book = AppScope.of(context).library.applyMetadata(_book);
    _metadataApplied = true;
  }

  @override
  void dispose() {
    _chapterSearch.dispose();
    super.dispose();
  }

  Future<void> _loadDetail() async {
    setState(() => _loadingDetail = true);
    final app = AppScope.of(context);
    try {
      final Book detailed = await app.openBook(_book);
      if (!mounted) return;
      setState(() => _book = app.library.applyMetadata(detailed));
    } finally {
      if (mounted) setState(() => _loadingDetail = false);
    }
  }

  Future<void> _play(Chapter chapter) async {
    final app = AppScope.of(context);
    final ChapterProgress? saved = app.library.chapterProgress(
      _book.id,
      chapter.id,
    );
    // 控制器原有续播接口读取最近记录。切回听过的旧集时先同步最近记录，
    // 让这一集从自己的位置继续，同时不丢失其他集的位置。
    if (saved != null &&
        saved.position > Duration.zero &&
        app.library.entryFor(_book.id)?.chapterId != chapter.id) {
      app.library.saveProgress(_book, chapter, saved.position, notify: false);
    }
    setState(() => _playingChapterId = chapter.id);
    try {
      final String? externalUrl = await app.play(_book, chapter);
      if (externalUrl != null && mounted) {
        await launchExternal(context, externalUrl);
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('播放失败：$error')));
    } finally {
      if (mounted) setState(() => _playingChapterId = null);
    }
  }

  /// 有收听记录时优先续播到上次那一集。
  Chapter? get _resumeChapter {
    final LibraryEntry? entry = AppScope.of(context).library.entryFor(_book.id);
    if (entry == null) return null;
    for (final Chapter chapter in _book.chapters) {
      if (chapter.id == entry.chapterId) return chapter;
    }
    return null;
  }

  List<MapEntry<int, Chapter>> get _visibleChapters {
    final String needle = _chapterSearch.text.trim().toLowerCase();
    final List<MapEntry<int, Chapter>> items = _book.chapters
        .asMap()
        .entries
        .where(
          (MapEntry<int, Chapter> item) =>
              needle.isEmpty || item.value.title.toLowerCase().contains(needle),
        )
        .toList();
    if (_descending) {
      return items.reversed.toList();
    }
    return items;
  }

  Future<void> _editMetadata() async {
    final app = AppScope.of(context);
    final Book? edited = await showDialog<Book>(
      context: context,
      builder: (BuildContext context) => _MetadataEditorDialog(book: _book),
    );
    if (!mounted || edited == null) return;
    final Book updated = app.library.updateBookMetadata(edited);
    setState(() => _book = updated);
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('书籍信息已保存')));
  }

  Future<void> _addBookmark() async {
    final app = AppScope.of(context);
    final Chapter? chapter = _resumeChapter;
    final LibraryEntry? entry = app.library.entryFor(_book.id);
    if (chapter == null || entry == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('开始收听后就能添加位置书签')));
      return;
    }
    final TextEditingController noteController = TextEditingController();
    final String? note = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('添加位置书签'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '${chapter.title} · ${TextUtils.formatDuration(entry.position)}',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: noteController,
              autofocus: true,
              maxLines: 3,
              maxLength: 200,
              decoration: const InputDecoration(
                labelText: '备注',
                hintText: '记录这一段的内容或想法',
                alignLabelWithHint: true,
              ),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, noteController.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    noteController.dispose();
    if (!mounted || note == null) return;
    app.library.addBookmark(_book, chapter, entry.position, note: note);
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('书签已保存')));
  }

  Future<void> _pickChapterColumns(int current) async {
    final int? picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        final ThemeData theme = Theme.of(sheetContext);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('章节列数', style: theme.textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(
                  '目录每行显示几集，选择会自动保存',
                  style: theme.textTheme.bodySmall!.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (int columns = 1; columns <= 3; columns++)
                      ChoicePill(
                        label: '$columns 列',
                        selected: columns == current,
                        onTap: () => Navigator.pop(sheetContext, columns),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    if (picked != null && mounted) {
      await AppScope.of(context).settings.setChapterColumns(picked);
    }
  }

  Future<void> _removeBookCache() async {
    final app = AppScope.of(context);
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('删除本书所有缓存？'),
        content: Text('会删除《${_book.title}》已下载的全部音频，下次播放需要重新联网。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await app.cache.removeBook(_book.id);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已删除本书的缓存')));
  }

  void _locateResume() {
    final Chapter? resume = _resumeChapter;
    if (resume == null) return;
    if (_chapterSearch.text.isNotEmpty) _chapterSearch.clear();
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final BuildContext? rowContext = _resumeRowKey.currentContext;
      if (rowContext != null) {
        Scrollable.ensureVisible(
          rowContext,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOut,
          alignment: 0.35,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Chapter? resume = _resumeChapter;
    final bool hasChapters = _book.chapters.isNotEmpty;
    final List<MapEntry<int, Chapter>> visibleChapters = _visibleChapters;
    final String narrator = _narratorOf(_book);

    return Scaffold(
      bottomNavigationBar: const SafeArea(top: false, child: MiniPlayer()),
      body: CustomScrollView(
        slivers: <Widget>[
          SliverAppBar(
            pinned: true,
            expandedHeight: 300,
            backgroundColor: scheme.surface,
            titleSpacing: 0,
            title: Text(
              _book.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleLarge,
            ),
            surfaceTintColor: Colors.transparent,
            leading: Padding(
              padding: const EdgeInsets.all(8),
              child: Material(
                color: AppTheme.containerOf(scheme),
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: IconButton(
                  icon: const Icon(Icons.arrow_back_rounded),
                  onPressed: () => Navigator.maybePop(context),
                ),
              ),
            ),
            actions: <Widget>[
              IconButton(
                icon: const Icon(Icons.edit_outlined),
                tooltip: '编辑书籍信息',
                onPressed: _editMetadata,
              ),
              IconButton(
                icon: const Icon(Icons.bookmark_add_outlined),
                tooltip: '添加当前位置书签',
                onPressed: _addBookmark,
              ),
              AnimatedBuilder(
                animation: app.library,
                builder: (BuildContext context, Widget? child) {
                  final bool favorite = app.library.isFavorite(_book.id);
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 8,
                    ),
                    child: Material(
                      color: favorite
                          ? scheme.primary
                          : AppTheme.containerOf(scheme),
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: IconButton(
                        icon: Icon(
                          favorite
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          color: favorite
                              ? scheme.onPrimary
                              : scheme.onSurfaceVariant,
                        ),
                        tooltip: favorite ? '取消收藏' : '加入收藏',
                        onPressed: () => app.toggleFavorite(_book),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(width: 8),
            ],
            flexibleSpace: FlexibleSpaceBar(
              collapseMode: CollapseMode.pin,
              background: _Header(book: _book),
            ),
          ),
          SliverToBoxAdapter(
            child: _metaRow(
              context,
              app.sourceOf(_book.sourceId)?.name ?? '',
              narrator,
            ),
          ),
          SliverToBoxAdapter(child: _actions(context, resume, hasChapters)),
          if (_book.description.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppTheme.gutter,
                  4,
                  AppTheme.gutter,
                  0,
                ),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('简介', style: theme.textTheme.titleSmall),
                        const SizedBox(height: 8),
                        Text(
                          _book.description,
                          maxLines: _expandDescription ? null : 4,
                          overflow: _expandDescription
                              ? TextOverflow.visible
                              : TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium!.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        if (_book.description.length > 90)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              onPressed: () => setState(
                                () => _expandDescription = !_expandDescription,
                              ),
                              child: Text(_expandDescription ? '收起' : '展开全部'),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: SectionHeader(
              title: '章节目录',
              subtitle: hasChapters
                  ? '${_chapterSearch.text.trim().isEmpty ? '共 ${_book.chapters.length}' : '筛选出 ${visibleChapters.length} / ${_book.chapters.length}'} 集 · ${_descending ? '倒序' : '正序'}'
                  : '这个数据源没有提供章节列表',
              action: !hasChapters
                  ? null
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        TonalIconButton(
                          icon: Icons.grid_view_rounded,
                          tooltip: '章节列数（当前 ${app.settings.chapterColumns} 列）',
                          size: 38,
                          onPressed: () =>
                              _pickChapterColumns(app.settings.chapterColumns),
                        ),
                        const SizedBox(width: 6),
                        TonalIconButton(
                          icon: Icons.delete_sweep_outlined,
                          tooltip: '删除本书缓存',
                          size: 38,
                          onPressed:
                              app.cache.cachedChapterIds(_book.id).isEmpty
                              ? null
                              : _removeBookCache,
                        ),
                        const SizedBox(width: 6),
                        TonalIconButton(
                          icon: Icons.swap_vert_rounded,
                          tooltip: _descending ? '切换为正序' : '切换为倒序',
                          size: 38,
                          onPressed: () =>
                              setState(() => _descending = !_descending),
                        ),
                        const SizedBox(width: 6),
                        TonalIconButton(
                          icon: Icons.my_location_rounded,
                          tooltip: '定位上次章节',
                          size: 38,
                          onPressed: resume == null ? null : _locateResume,
                        ),
                      ],
                    ),
            ),
          ),
          if (hasChapters)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppTheme.gutter,
                  0,
                  AppTheme.gutter,
                  12,
                ),
                child: TextField(
                  controller: _chapterSearch,
                  onChanged: (String value) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: '按章节标题筛选',
                    prefixIcon: const Icon(Icons.search_rounded),
                    isDense: true,
                    suffixIcon: _chapterSearch.text.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.clear_rounded),
                            tooltip: '清除筛选',
                            onPressed: () {
                              _chapterSearch.clear();
                              setState(() {});
                            },
                          ),
                  ),
                ),
              ),
            ),
          if (_loadingDetail)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: LoadingView(message: '正在读取目录…'),
              ),
            )
          else if (!hasChapters)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.only(bottom: 40),
                child: EmptyView(
                  icon: Icons.playlist_play_rounded,
                  title: '暂无目录',
                  message: '该数据源只提供官方页面播放，可以点上面的「打开源站」收听。',
                ),
              ),
            )
          else if (visibleChapters.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.only(bottom: 40),
                child: EmptyView(
                  icon: Icons.search_off_rounded,
                  title: '没有匹配章节',
                  message: '换一个标题关键词试试。',
                ),
              ),
            )
          else if (app.settings.chapterColumns <= 1)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                AppTheme.gutter,
                0,
                AppTheme.gutter,
                32,
              ),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (BuildContext context, int index) =>
                      _chapterRow(context, visibleChapters[index]),
                  childCount: visibleChapters.length,
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                AppTheme.gutter,
                0,
                AppTheme.gutter,
                32,
              ),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: app.settings.chapterColumns,
                  mainAxisExtent: app.settings.chapterColumns == 2 ? 78 : 88,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                ),
                delegate: SliverChildBuilderDelegate(
                  (BuildContext context, int index) => _chapterTile(
                    context,
                    visibleChapters[index],
                    app.settings.chapterColumns,
                  ),
                  childCount: visibleChapters.length,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _metaRow(BuildContext context, String sourceName, String narrator) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppTheme.gutter,
        16,
        AppTheme.gutter,
        0,
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: <Widget>[
          InfoPill(
            label: sourceName.isEmpty ? _book.sourceId : sourceName,
            icon: Icons.podcasts_rounded,
            tone: InfoPillTone.primary,
          ),
          if (_book.author.isNotEmpty)
            InfoPill(label: _book.author, icon: Icons.person_outline_rounded),
          if (narrator.isNotEmpty)
            InfoPill(
              label: '演播 $narrator',
              icon: Icons.record_voice_over_outlined,
            ),
          if (_book.chapters.isNotEmpty)
            InfoPill(
              label: '${_book.chapters.length} 集',
              icon: Icons.queue_music_rounded,
            ),
          if (_book.category.isNotEmpty)
            InfoPill(label: _book.category, icon: Icons.sell_outlined),
          InfoPill(
            label: _isCompleted(_book) ? '完本' : '连载',
            icon: _isCompleted(_book)
                ? Icons.done_all_rounded
                : Icons.more_horiz_rounded,
          ),
        ],
      ),
    );
  }

  Widget _actions(BuildContext context, Chapter? resume, bool hasChapters) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Chapter? target =
        resume ?? (hasChapters ? _book.chapters.first : null);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppTheme.gutter,
        16,
        AppTheme.gutter,
        0,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: PrimaryButton(
              expanded: true,
              onPressed: target == null ? null : () => _play(target),
              icon: resume == null
                  ? Icons.play_arrow_rounded
                  : Icons.play_circle_outline_rounded,
              label: target == null
                  ? '暂无章节'
                  : (resume == null ? '播放第一集' : '继续收听'),
            ),
          ),
          const SizedBox(width: 10),
          if (_book.sourceUrl.isNotEmpty)
            SizedBox(
              height: 48,
              width: 48,
              child: Material(
                color: scheme.secondaryContainer,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: IconButton(
                  icon: const Icon(Icons.open_in_new_rounded, size: 20),
                  color: scheme.onSecondaryContainer,
                  tooltip: '打开源站',
                  onPressed: () => launchExternal(context, _book.sourceUrl),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _chapterRow(BuildContext context, MapEntry<int, Chapter> item) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Chapter chapter = item.value;
    final LibraryStore library = AppScope.of(context).library;
    final LibraryEntry? entry = library.entryFor(_book.id);
    final ChapterProgress? chapterProgress = library.chapterProgress(
      _book.id,
      chapter.id,
    );
    final bool playing = _playingChapterId == chapter.id;
    final bool current = entry != null && entry.chapterId == chapter.id;
    final bool cached = AppScope.of(context).cache.has(_book.id, chapter.id);
    final Duration position = chapterProgress?.position ?? Duration.zero;
    final double? progress = chapterProgress?.progress;
    final String resumeText = position > Duration.zero
        ? ' · 听到 ${TextUtils.formatDuration(position)}'
        : '';
    final String percentText = progress == null || position == Duration.zero
        ? ''
        : ' · ${(progress * 100).round()}%';

    return Padding(
      key: current ? _resumeRowKey : null,
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: current
            ? scheme.primaryContainer.withValues(alpha: 0.5)
            : AppTheme.containerLowOf(scheme),
        borderRadius: BorderRadius.circular(AppTheme.rMd),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _play(chapter),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: <Widget>[
                Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: current
                        ? scheme.primary
                        : AppTheme.containerOf(scheme),
                  ),
                  child: playing
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: current ? scheme.onPrimary : scheme.primary,
                          ),
                        )
                      : Text(
                          '${item.key + 1}',
                          style: theme.textTheme.labelMedium!.copyWith(
                            color: current
                                ? scheme.onPrimary
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        chapter.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${TextUtils.formatDuration(chapter.duration)}$resumeText$percentText',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall!.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      if (progress != null &&
                          position > Duration.zero) ...<Widget>[
                        const SizedBox(height: 7),
                        ProgressLine(value: progress, height: 3),
                      ],
                    ],
                  ),
                ),
                if (cached) ...<Widget>[
                  const SizedBox(width: 6),
                  Icon(
                    Icons.download_done_rounded,
                    size: 18,
                    color: scheme.primary,
                  ),
                ],
                const SizedBox(width: 8),
                Icon(
                  current ? Icons.graphic_eq_rounded : Icons.play_arrow_rounded,
                  size: 20,
                  color: current ? scheme.primary : scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 多列目录用的紧凑章节卡片。
  Widget _chapterTile(
    BuildContext context,
    MapEntry<int, Chapter> item,
    int columns,
  ) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Chapter chapter = item.value;
    final LibraryStore library = AppScope.of(context).library;
    final LibraryEntry? entry = library.entryFor(_book.id);
    final ChapterProgress? chapterProgress = library.chapterProgress(
      _book.id,
      chapter.id,
    );
    final bool playing = _playingChapterId == chapter.id;
    final bool current = entry != null && entry.chapterId == chapter.id;
    final bool cached = AppScope.of(context).cache.has(_book.id, chapter.id);
    final Duration position = chapterProgress?.position ?? Duration.zero;
    final double? progress = chapterProgress?.progress;
    final String meta =
        '${TextUtils.formatDuration(chapter.duration)}'
        '${progress == null || position == Duration.zero ? '' : ' · ${(progress * 100).round()}%'}';

    return Material(
      color: current
          ? scheme.primaryContainer.withValues(alpha: 0.5)
          : AppTheme.containerLowOf(scheme),
      borderRadius: BorderRadius.circular(AppTheme.rMd),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _play(chapter),
        child: Padding(
          padding: EdgeInsets.all(columns >= 3 ? 8 : 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  if (playing)
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: scheme.primary,
                      ),
                    )
                  else
                    Text(
                      '${item.key + 1}',
                      style: theme.textTheme.labelSmall!.copyWith(
                        color: current
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      chapter.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium!.copyWith(
                        color: current ? scheme.primary : scheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (cached)
                    Icon(
                      Icons.download_done_rounded,
                      size: 14,
                      color: scheme.primary,
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                meta,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall!.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (progress != null && position > Duration.zero) ...<Widget>[
                const Spacer(),
                ProgressLine(value: progress, height: 2),
              ],
            ],
          ),
        ),
      ),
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

class _MetadataEditorDialog extends StatefulWidget {
  const _MetadataEditorDialog({required this.book});

  final Book book;

  @override
  State<_MetadataEditorDialog> createState() => _MetadataEditorDialogState();
}

class _MetadataEditorDialogState extends State<_MetadataEditorDialog> {
  late final TextEditingController _title = TextEditingController(
    text: widget.book.title,
  );
  late final TextEditingController _author = TextEditingController(
    text: widget.book.author,
  );
  late final TextEditingController _narrator = TextEditingController(
    text: _narratorOf(widget.book),
  );
  late final TextEditingController _category = TextEditingController(
    text: widget.book.category,
  );
  late final TextEditingController _coverUrl = TextEditingController(
    text: widget.book.coverUrl,
  );
  late bool _completed = _isCompleted(widget.book);
  bool _showTitleError = false;

  @override
  void dispose() {
    _title.dispose();
    _author.dispose();
    _narrator.dispose();
    _category.dispose();
    _coverUrl.dispose();
    super.dispose();
  }

  void _save() {
    if (_title.text.trim().isEmpty) {
      setState(() => _showTitleError = true);
      return;
    }
    Navigator.pop(
      context,
      widget.book.copyWith(
        title: _title.text.trim(),
        author: _author.text.trim(),
        category: _category.text.trim(),
        coverUrl: _coverUrl.text.trim(),
        extra: <String, dynamic>{
          ...widget.book.extra,
          'narrator': _narrator.text.trim(),
          'completed': _completed,
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('编辑书籍信息'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TextField(
                controller: _title,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: '书名',
                  errorText: _showTitleError ? '书名不能为空' : null,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _author,
                decoration: const InputDecoration(labelText: '作者'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _narrator,
                decoration: const InputDecoration(labelText: '演播'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _category,
                decoration: const InputDecoration(labelText: '分类'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _coverUrl,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(labelText: '封面 URL'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('连载状态'),
                subtitle: Text(_completed ? '完本' : '连载'),
                value: _completed,
                onChanged: (bool value) => setState(() => _completed = value),
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        TextButton(onPressed: _save, child: const Text('保存')),
      ],
    );
  }
}

/// 详情页头部：品牌色调渐变 + 居中的封面。
class _Header extends StatelessWidget {
  const _Header({required this.book});

  final Book book;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                scheme.primaryContainer.withValues(alpha: 0.85),
                Color.alphaBlend(
                  scheme.primaryContainer.withValues(alpha: 0.25),
                  scheme.surface,
                ),
                scheme.surface,
              ],
              stops: const <double>[0, 0.62, 1],
            ),
          ),
        ),
        Positioned(
          right: -30,
          top: -40,
          child: Icon(
            Icons.graphic_eq_rounded,
            size: 200,
            color: scheme.onPrimaryContainer.withValues(alpha: 0.06),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 76,
          child: Center(
            child: CoverImage(
              url: book.coverUrl,
              title: book.title,
              width: 150,
              height: 200,
              radius: AppTheme.rXl,
            ),
          ),
        ),
      ],
    );
  }
}
