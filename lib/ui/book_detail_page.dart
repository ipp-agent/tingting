import 'package:material_ui/material_ui.dart';

import '../models.dart';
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
  String? _playingChapterId;

  @override
  void initState() {
    super.initState();
    _book = widget.book;
    if (_book.chapters.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadDetail());
    }
  }

  Future<void> _loadDetail() async {
    setState(() => _loadingDetail = true);
    try {
      final Book detailed = await AppScope.of(context).openBook(_book);
      if (!mounted) return;
      setState(() => _book = detailed);
    } finally {
      if (mounted) setState(() => _loadingDetail = false);
    }
  }

  Future<void> _play(Chapter chapter) async {
    final app = AppScope.of(context);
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
    final entry = AppScope.of(context).library.entryFor(_book.id);
    if (entry == null) return null;
    for (final Chapter chapter in _book.chapters) {
      if (chapter.id == entry.chapterId) return chapter;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Chapter? resume = _resumeChapter;
    final bool hasChapters = _book.chapters.isNotEmpty;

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
            child: _metaRow(context, app.sourceOf(_book.sourceId)?.name ?? ''),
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
                  ? '共 ${_book.chapters.length} 集 · 点击任意一集开始收听'
                  : '这个数据源没有提供章节列表',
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
          else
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
                      _chapterRow(context, index),
                  childCount: _book.chapters.length,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _metaRow(BuildContext context, String sourceName) {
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
          if (_book.chapters.isNotEmpty)
            InfoPill(
              label: '${_book.chapters.length} 集',
              icon: Icons.queue_music_rounded,
            ),
          if (_book.category.isNotEmpty)
            InfoPill(label: _book.category, icon: Icons.sell_outlined),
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

  Widget _chapterRow(BuildContext context, int index) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Chapter chapter = _book.chapters[index];
    final entry = AppScope.of(context).library.entryFor(_book.id);
    final bool playing = _playingChapterId == chapter.id;
    final bool current = entry != null && entry.chapterId == chapter.id;
    final String resumeText = current && entry.position.inSeconds > 5
        ? ' · 听到 ${TextUtils.formatDuration(entry.position)}'
        : '';

    return Padding(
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
                          '${index + 1}',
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
                        '${TextUtils.formatDuration(chapter.duration)}$resumeText',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall!.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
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
