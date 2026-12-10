import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/app_controller.dart';
import '../services/text_utils.dart';
import 'app_scope.dart';
import 'cache_page.dart';
import 'launch_utils.dart';
import 'theme.dart';
import 'widgets.dart';

/// 底部悬浮迷你播放器：只在有播放内容时出现。
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return AnimatedBuilder(
      animation: app.player,
      builder: (BuildContext context, Widget? child) {
        final player = app.player;
        final Book? book = player.book;
        if (book == null) return const SizedBox.shrink();
        final double progress = player.duration.inSeconds <= 0
            ? 0
            : player.position.inSeconds / player.duration.inSeconds;
        return MiniPlayerBar(
          book: book,
          chapterTitle: player.isLive ? '正在直播' : (player.chapter?.title ?? ''),
          progress: progress,
          playing: player.isPlaying,
          isExternal: player.isExternal,
          onTap: () async {
            if (player.isExternal && player.playable != null) {
              await launchExternal(context, player.playable!.url);
              return;
            }
            await Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (BuildContext context) => const PlayerPage(),
              ),
            );
          },
          onPlayPause: player.isExternal ? null : player.playPause,
        );
      },
    );
  }
}

/// 迷你播放器的纯展示版本，便于预览与测试。
class MiniPlayerBar extends StatelessWidget {
  const MiniPlayerBar({
    super.key,
    required this.book,
    required this.chapterTitle,
    required this.progress,
    required this.playing,
    this.isExternal = false,
    this.onTap,
    this.onPlayPause,
  });

  final Book book;
  final String chapterTitle;
  final double progress;
  final bool playing;
  final bool isExternal;
  final VoidCallback? onTap;
  final VoidCallback? onPlayPause;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Material(
        color: AppTheme.containerHighOf(scheme),
        elevation: 3,
        shadowColor: scheme.shadow.withValues(alpha: 0.28),
        surfaceTintColor: Colors.transparent,
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                child: Row(
                  children: <Widget>[
                    CoverImage(
                      url: book.coverUrl,
                      title: book.title,
                      width: 40,
                      height: 48,
                      radius: AppTheme.rSm,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            book.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            chapterTitle.isEmpty ? '未选择章节' : chapterTitle,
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
                    TonalIconButton(
                      icon: isExternal
                          ? Icons.open_in_new_rounded
                          : (playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded),
                      tooltip: playing ? '暂停' : '播放',
                      size: 40,
                      filled: true,
                      onPressed: onPlayPause,
                    ),
                  ],
                ),
              ),
              ProgressLine(value: progress, height: 3),
            ],
          ),
        ),
      ),
    );
  }
}

class PlayerPage extends StatelessWidget {
  const PlayerPage({super.key});

  Future<void> _playIndex(BuildContext context, int delta) async {
    final app = AppScope.of(context);
    final player = app.player;
    final Book? book = player.book;
    final Chapter? chapter = player.chapter;
    if (book == null || chapter == null || book.chapters.isEmpty) return;
    final int current = book.chapters.indexWhere(
      (Chapter c) => c.id == chapter.id,
    );
    final int next = current + delta;
    if (next < 0 || next >= book.chapters.length) return;
    try {
      final String? external = await app.play(book, book.chapters[next]);
      if (external != null) {
        // ignore: use_build_context_synchronously
        await launchExternal(context, external);
      }
    } catch (error) {
      // ignore: use_build_context_synchronously
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('切换失败：$error')));
    }
  }

  Future<void> _showMoreSheet(BuildContext context) async {
    final AppController app = AppScope.of(context);
    final Book? book = app.player.book;
    if (book == null) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (book.sourceUrl.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.open_in_new_rounded),
                title: const Text('打开来源页面'),
                subtitle: const Text('在浏览器里查看原始页面'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  launchExternal(context, book.sourceUrl);
                },
              ),
            ListTile(
              leading: const Icon(Icons.queue_music_rounded),
              title: const Text('待播放列表'),
              onTap: () {
                Navigator.pop(sheetContext);
                _showQueue(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.download_done_rounded),
              title: const Text('缓存'),
              subtitle: Text(
                '已缓存 ${app.cache.cachedChapterIds(book.id).length} 集',
              ),
              onTap: () {
                Navigator.pop(sheetContext);
                _showCacheSheet(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.download_for_offline_outlined),
              title: const Text('缓存管理'),
              onTap: () {
                Navigator.pop(sheetContext);
                Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (BuildContext context) => const CachePage(),
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _showCacheSheet(BuildContext context) async {
    final AppController app = AppScope.of(context);
    final Book? book = app.player.book;
    final Chapter? chapter = app.player.chapter;
    if (book == null || chapter == null) return;
    if (app.player.isLive) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('直播流不支持缓存')));
      return;
    }

    final Set<String> cached = app.cache.cachedChapterIds(book.id);
    final Set<String> selected = <String>{
      if (!cached.contains(chapter.id)) chapter.id,
    };
    bool busy = false;
    int done = 0;
    int total = 0;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setSheetState) {
          final int missing = book.chapters
              .where((Chapter item) => !cached.contains(item.id))
              .length;
          return SizedBox(
            height: MediaQuery.of(context).size.height * 0.72,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('缓存', style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 4),
                      Text(
                        missing == 0
                            ? '整本已缓存，共 ${cached.length} 集'
                            : '勾选要缓存的集数，整本还有 $missing 集未缓存',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (busy)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: LinearProgressIndicator(
                      value: total == 0 ? null : done / total,
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                  child: Row(
                    children: <Widget>[
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => setSheetState(() {
                                selected
                                  ..clear()
                                  ..addAll(
                                    book.chapters
                                        .where(
                                          (Chapter item) =>
                                              !cached.contains(item.id),
                                        )
                                        .map((Chapter item) => item.id),
                                  );
                              }),
                        child: const Text('全选未缓存'),
                      ),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => setSheetState(selected.clear),
                        child: const Text('清空选择'),
                      ),
                      const Spacer(),
                      Text(
                        '已选 ${selected.length} 集',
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
                      final Chapter item = book.chapters[index];
                      final bool isCached = cached.contains(item.id);
                      final bool isSelected = selected.contains(item.id);
                      return CheckboxListTile(
                        dense: true,
                        value: isCached || isSelected,
                        onChanged: isCached || busy
                            ? null
                            : (bool? value) => setSheetState(() {
                                if (value == true) {
                                  selected.add(item.id);
                                } else {
                                  selected.remove(item.id);
                                }
                              }),
                        secondary: SizedBox(
                          width: 32,
                          child: Text(
                            '${index + 1}',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                        title: Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: isCached
                            ? Text(
                                '已缓存',
                                style: Theme.of(context).textTheme.bodySmall,
                              )
                            : null,
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: PrimaryButton(
                    label: busy
                        ? '缓存中 $done/$total'
                        : selected.isEmpty
                        ? '请勾选要缓存的集数'
                        : '缓存所选 ${selected.length} 集',
                    icon: Icons.download_rounded,
                    expanded: true,
                    onPressed: busy || selected.isEmpty
                        ? null
                        : () async {
                            final List<Chapter> targets = book.chapters
                                .where(
                                  (Chapter item) =>
                                      selected.contains(item.id) &&
                                      !cached.contains(item.id),
                                )
                                .toList();
                            setSheetState(() {
                              busy = true;
                              done = 0;
                              total = targets.length;
                            });
                            for (final Chapter item in targets) {
                              if (!sheetContext.mounted) return;
                              try {
                                await app.cacheChapter(book, item);
                              } catch (_) {}
                              done++;
                              cached.add(item.id);
                              if (sheetContext.mounted) {
                                setSheetState(() {});
                              }
                            }
                            if (!sheetContext.mounted) return;
                            setSheetState(() {
                              busy = false;
                              selected.clear();
                            });
                          },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _showQueue(BuildContext context) async {
    final app = AppScope.of(context);
    final Book? book = app.player.book;
    if (book == null || book.chapters.isEmpty) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return AnimatedBuilder(
          animation: app.player,
          builder: (BuildContext context, Widget? child) {
            final String currentId = app.player.chapter?.id ?? '';
            final int currentIndex = book.chapters.indexWhere(
              (Chapter item) => item.id == currentId,
            );
            return SizedBox(
              height: MediaQuery.of(context).size.height * 0.62,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '待播放列表',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '共 ${book.chapters.length} 集'
                          '${currentIndex >= 0 ? ' · 正在播第 ${currentIndex + 1} 集' : ''}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  SwitchListTile(
                    value: app.settings.autoPlayNext,
                    onChanged: app.settings.setAutoPlayNext,
                    title: const Text('自动连播下一集'),
                    dense: true,
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView.builder(
                      itemCount: book.chapters.length,
                      itemBuilder: (BuildContext context, int index) {
                        final Chapter chapter = book.chapters[index];
                        final bool isCurrent = chapter.id == currentId;
                        return ListTile(
                          dense: true,
                          selected: isCurrent,
                          leading: SizedBox(
                            width: 28,
                            child: Text(
                              '${index + 1}',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                          title: Text(
                            chapter.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: isCurrent
                              ? Icon(
                                  Icons.graphic_eq_rounded,
                                  color: Theme.of(context).colorScheme.primary,
                                )
                              : null,
                          onTap: () async {
                            if (isCurrent) {
                              Navigator.pop(sheetContext);
                              return;
                            }
                            Navigator.pop(sheetContext);
                            final String? external = await app.play(
                              book,
                              chapter,
                            );
                            if (external != null && context.mounted) {
                              await launchExternal(context, external);
                            }
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return AnimatedBuilder(
      animation: app.player,
      builder: (BuildContext context, Widget? child) {
        final player = app.player;
        final Book? book = player.book;
        final Chapter? chapter = player.chapter;
        if (book == null || chapter == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('正在播放')),
            body: const EmptyView(
              icon: Icons.headphones_rounded,
              title: '还没有播放内容',
              message: '去书源里挑一本，或搜索任意关键词开始。',
            ),
          );
        }
        return Scaffold(
          body: PlayerView(
            book: book,
            chapter: chapter,
            sourceName: app.sourceOf(book.sourceId)?.name ?? '',
            position: player.position,
            duration: player.duration,
            playing: player.isPlaying,
            buffering: player.isBuffering,
            speed: player.speed,
            sleepText: player.sleepRemainingText,
            isExternal: player.isExternal,
            live: player.isLive,
            error: player.error,
            onBack: () => Navigator.maybePop(context),
            onSeek: player.isLive ? null : player.seek,
            onPlayPause: player.isExternal ? null : player.playPause,
            onPrevious: player.isLive ? null : () => _playIndex(context, -1),
            onNext: player.isLive ? null : () => _playIndex(context, 1),
            onQueue: () => _showQueue(context),
            cached: app.cache.has(book.id, chapter.id),
            fromCache: player.playable?.cached ?? false,
            onCache: () => _showCacheSheet(context),
            onMore: () => _showMoreSheet(context),
            onOpenSource: () {
              final String url = book.sourceUrl;
              if (url.isNotEmpty) launchExternal(context, url);
            },
            onSpeed: (double value) {
              player.setSpeed(value);
              app.settings.setSpeed(value);
            },
            onSleep: (int? minutes) {
              if (minutes == null || minutes <= 0) {
                player.cancelSleepTimer();
              } else {
                player.setSleepTimer(minutes);
              }
            },
            onFavorite: () => app.toggleFavorite(book),
            favorite: app.library.isFavorite(book.id),
          ),
        );
      },
    );
  }
}

/// 播放页的纯展示组件：所有状态由外部传入，便于设计预览与截图。
class PlayerView extends StatelessWidget {
  const PlayerView({
    super.key,
    required this.book,
    required this.chapter,
    required this.sourceName,
    required this.position,
    required this.duration,
    required this.playing,
    required this.speed,
    this.sleepText = '',
    this.isExternal = false,
    this.live = false,
    this.error,
    this.favorite = false,
    this.onBack,
    this.onSeek,
    this.onPlayPause,
    this.onPrevious,
    this.onNext,
    this.onOpenSource,
    this.onMore,
    this.fromCache = false,
    this.onQueue,
    this.onCache,
    this.cached = false,
    this.onSpeed,
    this.onSleep,
    this.onFavorite,
    this.buffering = false,
  });

  final Book book;
  final Chapter chapter;
  final String sourceName;
  final Duration position;
  final Duration duration;
  final bool playing;
  final bool buffering;
  final double speed;
  final String sleepText;
  final bool isExternal;
  final bool live;
  final String? error;
  final bool favorite;
  final VoidCallback? onBack;
  final VoidCallback? onQueue;
  final VoidCallback? onCache;

  /// 当前这一集是否已经在本地缓存里。
  final bool cached;
  final ValueChanged<Duration>? onSeek;
  final VoidCallback? onPlayPause;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback? onOpenSource;
  final VoidCallback? onMore;

  /// 当前播放的是本地缓存文件。
  final bool fromCache;
  final ValueChanged<double>? onSpeed;
  final ValueChanged<int?>? onSleep;
  final VoidCallback? onFavorite;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final double total = duration.inSeconds.toDouble();
    final double max = total < 1 ? 1 : total;
    final double value = total < 1
        ? 0
        : math.min(position.inSeconds.toDouble(), total).toDouble();

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            scheme.primaryContainer.withValues(alpha: 0.75),
            Color.alphaBlend(
              scheme.primaryContainer.withValues(alpha: 0.18),
              scheme.surface,
            ),
            scheme.surface,
          ],
          stops: const <double>[0, 0.45, 1],
        ),
      ),
      child: SafeArea(
        child: Column(
          children: <Widget>[
            _topBar(context),
            Expanded(
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final double cover = math.min(
                    constraints.maxWidth - 96,
                    constraints.maxHeight * 0.46,
                  );
                  return SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppTheme.gutter,
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Center(child: _cover(math.max(cover, 148))),
                          const SizedBox(height: 28),
                          Text(
                            book.title,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.headlineSmall,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            chapter.title,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium!.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Center(
                            child: Wrap(
                              spacing: 6,
                              children: <Widget>[
                                InfoPill(
                                  label: sourceName.isEmpty
                                      ? book.sourceId
                                      : sourceName,
                                  icon: Icons.podcasts_rounded,
                                  tone: InfoPillTone.primary,
                                ),
                                InfoPill(
                                  label: fromCache ? '缓存' : '在线',
                                  icon: fromCache
                                      ? Icons.download_done_rounded
                                      : Icons.cloud_outlined,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),
                          if (isExternal)
                            _externalNotice(context)
                          else if (live)
                            _liveNotice(context)
                          else ...<Widget>[
                            Slider(
                              value: value,
                              max: max,
                              onChanged: onSeek == null
                                  ? null
                                  : (double next) => onSeek!(
                                      Duration(seconds: next.toInt()),
                                    ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: <Widget>[
                                  Text(
                                    TextUtils.formatDuration(position),
                                    style: theme.textTheme.labelMedium!
                                        .copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                  ),
                                  Text(
                                    TextUtils.formatDuration(duration),
                                    style: theme.textTheme.labelMedium!
                                        .copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 18),
                          _controls(context),
                          const SizedBox(height: 20),
                          _secondaryActions(context),
                          if (error != null) ...<Widget>[
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: scheme.errorContainer,
                                borderRadius: BorderRadius.circular(
                                  AppTheme.rMd,
                                ),
                              ),
                              child: Text(
                                '播放错误：$error',
                                style: theme.textTheme.bodySmall!.copyWith(
                                  color: scheme.onErrorContainer,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 24),
                        ],
                      ),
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

  Widget _topBar(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Row(
      children: <Widget>[
        IconButton(
          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 28),
          tooltip: '收起',
          onPressed: onBack,
        ),
        Expanded(
          child: Column(
            children: <Widget>[
              Text(
                '正在播放',
                style: theme.textTheme.labelMedium!.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                book.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall,
              ),
            ],
          ),
        ),
        IconButton(
          icon: const Icon(Icons.more_horiz_rounded, size: 24),
          tooltip: '更多',
          onPressed: onMore ?? onOpenSource,
        ),
      ],
    );
  }

  Widget _cover(double size) {
    return Builder(
      builder: (BuildContext context) {
        final ColorScheme scheme = Theme.of(context).colorScheme;
        return Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTheme.rXl),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: scheme.primary.withValues(alpha: 0.16),
                blurRadius: 48,
                spreadRadius: -10,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: CoverImage(
            url: book.coverUrl,
            title: book.title,
            radius: AppTheme.rXl,
          ),
        );
      },
    );
  }

  Widget _controls(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        if (onQueue != null)
          IconButton(
            iconSize: 28,
            icon: const Icon(Icons.queue_music_rounded),
            tooltip: '待播放列表',
            onPressed: onQueue,
          ),
        if (!live && onQueue != null) const SizedBox(width: 4),
        if (!live)
          IconButton(
            iconSize: 34,
            icon: const Icon(Icons.skip_previous_rounded),
            tooltip: '上一集',
            onPressed: onPrevious,
          ),
        if (!live) const SizedBox(width: 20),
        SizedBox(
          width: 76,
          height: 76,
          child: Material(
            color: scheme.primary,
            shape: const CircleBorder(),
            elevation: 2,
            shadowColor: scheme.primary.withValues(alpha: 0.4),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPlayPause,
              child: buffering
                  ? Padding(
                      padding: const EdgeInsets.all(22),
                      child: CircularProgressIndicator(
                        strokeWidth: 3,
                        color: scheme.onPrimary,
                      ),
                    )
                  : Icon(
                      playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      size: 40,
                      color: scheme.onPrimary,
                    ),
            ),
          ),
        ),
        if (!live) ...<Widget>[
          const SizedBox(width: 20),
          IconButton(
            iconSize: 34,
            icon: const Icon(Icons.skip_next_rounded),
            tooltip: '下一集',
            onPressed: onNext,
          ),
        ],
      ],
    );
  }

  Widget _secondaryActions(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 6,
      runSpacing: 8,
      children: <Widget>[
        if (onCache != null && !live)
          _actionPill(
            context,
            icon: cached
                ? Icons.download_done_rounded
                : Icons.download_outlined,
            label: cached ? '已缓存' : '缓存',
            onTap: onCache,
            active: cached,
          ),
        if (!live)
          _actionPill(
            context,
            icon: Icons.speed_rounded,
            label: '${speed.toString().replaceAll('.0', '')}x',
            onTap: () => _showSpeedSheet(context),
          ),
        _actionPill(
          context,
          icon: Icons.bedtime_outlined,
          label: sleepText.isEmpty ? '定时' : sleepText,
          onTap: () => _showSleepSheet(context),
          active: sleepText.isNotEmpty,
        ),
        _actionPill(
          context,
          icon: favorite
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          label: favorite ? '已收藏' : '收藏',
          onTap: onFavorite,
          active: favorite,
          activeColor: scheme.primary,
        ),
      ],
    );
  }

  Widget _actionPill(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
    bool active = false,
    Color? activeColor,
  }) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Color foreground = active
        ? (activeColor ?? scheme.primary)
        : scheme.onSurfaceVariant;
    return Material(
      color: active
          ? scheme.primaryContainer.withValues(alpha: 0.6)
          : AppTheme.containerOf(scheme),
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 18, color: foreground),
              const SizedBox(width: 5),
              Text(
                label,
                style: theme.textTheme.labelLarge!.copyWith(color: foreground),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _liveNotice(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: scheme.errorContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(AppTheme.rMd),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          const LiveBadge(),
          const SizedBox(width: 10),
          Text(
            '直播中 · 不支持拖动进度',
            style: theme.textTheme.bodySmall!.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _externalNotice(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Card(
      color: scheme.secondaryContainer.withValues(alpha: 0.6),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  Icons.open_in_new_rounded,
                  size: 18,
                  color: scheme.onSecondaryContainer,
                ),
                const SizedBox(width: 8),
                Text(
                  '需要到官方页面播放',
                  style: theme.textTheme.titleSmall!.copyWith(
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '该数据源只提供官方页面播放（尊重版权与登录态，不做解密或绕过会员）。',
              style: theme.textTheme.bodySmall!.copyWith(
                color: scheme.onSecondaryContainer,
              ),
            ),
            const SizedBox(height: 12),
            PrimaryButton(
              onPressed: onOpenSource,
              icon: Icons.open_in_browser_rounded,
              label: '打开官方页面',
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showSpeedSheet(BuildContext context) async {
    double value = speed.clamp(0.5, 3.0);
    final double? picked = await showModalBottomSheet<double>(
      context: context,
      builder: (BuildContext sheetContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setSheetState) {
          final String label = value
              .toStringAsFixed(2)
              .replaceAll(RegExp(r'0+$'), '')
              .replaceAll(RegExp(r'\.$'), '');
          return _SheetScaffold(
            title: '播放速度',
            subtitle: '0.5x–3.0x 任意调，语速会记住',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <double>[0.75, 1.0, 1.25, 1.5, 2.0, 3.0]
                      .map(
                        (double item) => ChoicePill(
                          label: '${item.toString().replaceAll('.0', '')}x',
                          selected: (value - item).abs() < 0.001,
                          onTap: () => setSheetState(() => value = item),
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    Text('自定义', style: Theme.of(context).textTheme.bodySmall),
                    Expanded(
                      child: Slider(
                        value: value,
                        min: 0.5,
                        max: 3.0,
                        divisions: 50,
                        label: '${label}x',
                        onChanged: (double next) =>
                            setSheetState(() => value = next),
                      ),
                    ),
                    SizedBox(
                      width: 52,
                      child: Text(
                        '${label}x',
                        textAlign: TextAlign.end,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                PrimaryButton(
                  label: '应用 ${label}x',
                  expanded: true,
                  onPressed: () => Navigator.pop(sheetContext, value),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (picked != null) onSpeed?.call(picked);
  }

  Future<void> _showSleepSheet(BuildContext context) async {
    final int? picked = await showModalBottomSheet<int>(
      context: context,
      builder: (BuildContext sheetContext) => _SheetScaffold(
        title: '定时关闭',
        subtitle: '到点自动暂停，适合睡前听',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                ChoicePill(
                  label: '关闭',
                  selected: sleepText.isEmpty,
                  onTap: () => Navigator.pop(sheetContext, 0),
                ),
                for (final int minutes in <int>[15, 30, 60, 90, 120])
                  ChoicePill(
                    label: '$minutes 分钟',
                    selected: sleepText.contains('$minutes'),
                    onTap: () => Navigator.pop(sheetContext, minutes),
                  ),
                ChoicePill(
                  label: '自定义…',
                  selected: false,
                  onTap: () async {
                    final int? custom = await _askMinutes(context);
                    if (custom != null && context.mounted) {
                      Navigator.pop(sheetContext, custom);
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '可选 1–720 分钟；关闭重开应用后定时会失效。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
    if (picked != null) onSleep?.call(picked);
  }

  Future<int?> _askMinutes(BuildContext context) async {
    final TextEditingController controller = TextEditingController(text: '45');
    final int? minutes = await showDialog<int>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('自定义定时'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '分钟',
            helperText: '1–720',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () {
              final int? value = int.tryParse(controller.text.trim());
              if (value == null || value < 1 || value > 720) {
                return;
              }
              Navigator.pop(dialogContext, value);
            },
            child: const Text('开始'),
          ),
        ],
      ),
    );
    controller.dispose();
    return minutes;
  }
}

class _SheetScaffold extends StatelessWidget {
  const _SheetScaffold({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Center(child: SheetGrabber()),
            const SizedBox(height: 8),
            Text(title, style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: theme.textTheme.bodySmall!.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            child,
          ],
        ),
      ),
    );
  }
}
