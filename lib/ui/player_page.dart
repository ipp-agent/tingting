import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/app_controller.dart';
import '../services/player_service.dart';
import '../services/settings_store.dart';
import '../services/text_utils.dart';
import '../services/transcript_service.dart';
import 'app_scope.dart';
import 'cache_page.dart';
import 'launch_utils.dart';
import 'search_page.dart';
import 'transcript_page.dart';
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

  /// 把当前位置存成书签，备注可选。
  Future<void> _addBookmark(BuildContext context) async {
    final AppController app = AppScope.of(context);
    final Book? book = app.player.book;
    final Chapter? chapter = app.player.chapter;
    if (book == null || chapter == null) return;
    final Duration position = app.player.position;
    final TextEditingController controller = TextEditingController();
    final String? note = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('添加位置书签'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '${chapter.title} · ${TextUtils.formatDuration(position)}',
              style: Theme.of(dialogContext).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(labelText: '备注（可选）'),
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
            child: const Text('保存'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (note == null) return;
    app.library.addBookmark(book, chapter, position, note: note);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '已添加书签：${chapter.title} ${TextUtils.formatDuration(position)}',
        ),
      ),
    );
  }

  /// 用当前书名搜索其它书源，便于找到同一本书换个源继续听。
  Future<void> _searchCurrentBook(BuildContext context) async {
    final Book? book = AppScope.of(context).player.book;
    if (book == null) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (BuildContext context) =>
            SearchPage(initialKeyword: book.title, title: '搜索当前书籍'),
      ),
    );
  }

  Future<void> _openTranscript(BuildContext context) async {
    final AppController app = AppScope.of(context);
    final Book? book = app.player.book;
    final Chapter? chapter = app.player.chapter;
    if (book == null || chapter == null) return;
    try {
      final List<TranscriptCue>? existing = await app.transcripts.load(
        bookId: book.id,
        chapterId: chapter.id,
      );
      if (existing == null) {
        String? path = app.cache.pathOf(book.id, chapter.id);
        if (path == null) {
          final String url = app.player.playable?.url ?? '';
          final Uri uri = Uri.parse(url);
          if (uri.scheme == 'file') path = uri.toFilePath();
        }
        if (path != null) {
          final List<TranscriptCue>? cues =
              await AudioTranscriptReader.readCues(path);
          if (cues != null && cues.isNotEmpty) {
            await app.transcripts.save(
              bookId: book.id,
              chapterId: chapter.id,
              cues: cues,
            );
          }
        }
      }
    } catch (_) {
      // 内嵌歌词读取失败不阻断手动导入文稿。
    }
    if (!context.mounted) return;
    final PlayerTranscriptPosition position = PlayerTranscriptPosition(
      app.player,
    );
    try {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (BuildContext context) => TranscriptPage(
            store: app.transcripts,
            bookId: book.id,
            chapterId: chapter.id,
            chapterTitle: chapter.title,
            positionListenable: position,
            onSeek: app.player.seek,
            textScale: app.settings.transcriptTextScale,
          ),
        ),
      );
    } finally {
      position.dispose();
    }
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
                      Text(
                        '缓存设置',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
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
                    subtitle: const Text('关闭后，播完当前集即停止'),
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
      animation: Listenable.merge(<Listenable>[
        app.player,
        app.settings,
        app.library,
      ]),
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
            volume: player.volume,
            playbackMode: app.settings.playbackModeFor(book.id),
            seekStepSeconds: app.settings.seekStepSeconds,
            skipIntroSeconds: app.settings.skipIntroFor(book.id),
            skipOutroSeconds: app.settings.skipOutroFor(book.id),
            skipSilence: app.settings.skipSilence,
            appearance: app.settings.playerAppearance,
            audioEffect: player.audioEffect,
            audioEffectStatusText: player.audioEffectStatusText,
            audioEffectsSupported: player.audioEffectsSupported,
            notificationLayout: player.notificationLayout,
            sleepText: player.sleepRemainingText,
            sleepMode: player.sleepMode,
            sleepChaptersRemaining: player.sleepChaptersRemaining,
            isExternal: player.isExternal,
            live: player.isLive,
            error: player.error,
            onBack: () => Navigator.maybePop(context),
            onSeek: player.isLive ? null : player.seek,
            onRewind: player.isLive || player.isExternal
                ? null
                : () => unawaited(player.rewind(app.settings.seekStepSeconds)),
            onFastForward: player.isLive || player.isExternal
                ? null
                : () => unawaited(
                    player.fastForward(app.settings.seekStepSeconds),
                  ),
            onPlayPause: player.isExternal ? null : player.playPause,
            onPrevious: player.isLive ? null : () => _playIndex(context, -1),
            onNext: player.isLive ? null : () => _playIndex(context, 1),
            onQueue: () => _showQueue(context),
            cached: app.cache.has(book.id, chapter.id),
            fromCache: player.playable?.cached ?? false,
            onCache: () => _showCacheSheet(context),
            onOpenTranscript: () => _openTranscript(context),
            onOpenCachePage: () {
              Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (BuildContext context) => const CachePage(),
                ),
              );
            },
            onPlaybackMode: (PlaybackMode mode) {
              unawaited(app.settings.setPlaybackMode(book.id, mode));
            },
            onVolume: player.isExternal
                ? null
                : (double value) {
                    unawaited(app.setBookVolume(book.id, value));
                  },
            onSeekStepChanged: (int value) {
              unawaited(app.settings.setSeekStepSeconds(value));
            },
            onSkipOffsets: player.isLive || player.isExternal
                ? null
                : (int intro, int outro) {
                    unawaited(
                      app.setBookSkip(
                        book.id,
                        introSeconds: intro,
                        outroSeconds: outro,
                      ),
                    );
                  },
            onSkipSilence: player.isExternal
                ? null
                : (bool value) {
                    unawaited(app.setSkipSilence(value));
                  },
            onAppearance: (String value) {
              unawaited(app.setPlayerAppearance(value));
            },
            onAudioEffect: player.isExternal
                ? null
                : (String value) {
                    unawaited(app.setAudioEffect(value));
                  },
            onNotificationLayout: (String value) {
              unawaited(app.setNotificationLayout(value));
            },
            onOpenSource: () {
              final String url = book.sourceUrl;
              if (url.isNotEmpty) launchExternal(context, url);
            },
            onSpeed: (double value) {
              unawaited(app.setBookSpeed(book.id, value));
            },
            onSleep: (int? minutes) {
              if (minutes == null || minutes <= 0) {
                player.cancelSleepTimer();
              } else {
                player.setSleepTimer(minutes);
              }
            },
            onSleepCurrentChapter: player.isLive || player.isExternal
                ? null
                : player.setSleepAfterCurrentChapter,
            onSleepChapterCount: player.isLive || player.isExternal
                ? null
                : player.setSleepAfterChapters,
            onFavorite: () => app.toggleFavorite(book),
            favorite: app.library.isFavorite(book.id),
            showPlaybackMode: app.settings.showPlaybackMode,
            onShowPlaybackModeChanged: (bool value) {
              unawaited(app.settings.setShowPlaybackMode(value));
            },
            onAddBookmark: () => _addBookmark(context),
            onSearchBook: () => _searchCurrentBook(context),
            transcriptFontSize: app.settings.transcriptFontSize,
            onTranscriptFontSizeChanged: (String value) {
              unawaited(app.settings.setTranscriptFontSize(value));
            },
          ),
        );
      },
    );
  }
}

/// 播放页的垂直节奏：区块之间用 [_gapBlock]，块内用更小的间距。
const double _gapBlock = 12;

/// 封面尺寸下限：再小就认不出封面了。
const double _coverMin = 120;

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
    this.volume = 1.0,
    this.playbackMode = PlaybackMode.sequential,
    this.seekStepSeconds = 10,
    this.skipIntroSeconds = 0,
    this.skipOutroSeconds = 0,
    this.skipSilence = false,
    this.appearance = 'classic',
    this.audioEffect = 'standard',
    this.audioEffectStatusText = '标准 · 原声',
    this.audioEffectsSupported = false,
    this.notificationLayout = 'default',
    this.sleepText = '',
    this.sleepMode = SleepTimerMode.off,
    this.sleepChaptersRemaining = 0,
    this.isExternal = false,
    this.live = false,
    this.error,
    this.favorite = false,
    this.onBack,
    this.onSeek,
    this.onRewind,
    this.onFastForward,
    this.onPlayPause,
    this.onPrevious,
    this.onNext,
    this.onOpenSource,
    this.onOpenTranscript,
    this.onOpenCachePage,
    this.fromCache = false,
    this.onQueue,
    this.onCache,
    this.cached = false,
    this.onSpeed,
    this.onVolume,
    this.onPlaybackMode,
    this.onSeekStepChanged,
    this.onSkipOffsets,
    this.onSkipSilence,
    this.onAppearance,
    this.onAudioEffect,
    this.onNotificationLayout,
    this.onSleep,
    this.onSleepCurrentChapter,
    this.onSleepChapterCount,
    this.onFavorite,
    this.showPlaybackMode = true,
    this.onShowPlaybackModeChanged,
    this.onAddBookmark,
    this.onSearchBook,
    this.transcriptFontSize = 'medium',
    this.onTranscriptFontSizeChanged,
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
  final double volume;
  final PlaybackMode playbackMode;
  final int seekStepSeconds;
  final int skipIntroSeconds;
  final int skipOutroSeconds;
  final bool skipSilence;
  final String appearance;
  final String audioEffect;
  final String audioEffectStatusText;
  final bool audioEffectsSupported;
  final String notificationLayout;
  final String sleepText;
  final SleepTimerMode sleepMode;
  final int sleepChaptersRemaining;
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
  final VoidCallback? onRewind;
  final VoidCallback? onFastForward;
  final VoidCallback? onPlayPause;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback? onOpenSource;

  /// 「更多」弹层里的章节文稿入口。
  final VoidCallback? onOpenTranscript;

  /// 「更多」弹层里的缓存管理入口。
  final VoidCallback? onOpenCachePage;

  /// 当前播放的是本地缓存文件。
  final bool fromCache;
  final ValueChanged<double>? onSpeed;
  final ValueChanged<double>? onVolume;
  final ValueChanged<PlaybackMode>? onPlaybackMode;
  final ValueChanged<int>? onSeekStepChanged;
  final void Function(int introSeconds, int outroSeconds)? onSkipOffsets;
  final ValueChanged<bool>? onSkipSilence;
  final ValueChanged<String>? onAppearance;
  final ValueChanged<String>? onAudioEffect;
  final ValueChanged<String>? onNotificationLayout;
  final ValueChanged<int?>? onSleep;
  final VoidCallback? onSleepCurrentChapter;
  final ValueChanged<int>? onSleepChapterCount;
  final VoidCallback? onFavorite;

  /// 是否在快捷栏显示播放模式按钮；关闭后只能从详情页等入口切换。
  final bool showPlaybackMode;
  final ValueChanged<bool>? onShowPlaybackModeChanged;

  /// 顶栏与「更多」里的书签、搜索当前书籍入口。
  final VoidCallback? onAddBookmark;
  final VoidCallback? onSearchBook;

  /// 字幕与歌词的字号档位：small / medium / large。
  final String transcriptFontSize;
  final ValueChanged<String>? onTranscriptFontSizeChanged;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final String currentAppearance = SettingsStore.normalizePlayerAppearance(
      appearance,
    );
    final double total = duration.inSeconds.toDouble();
    final double max = total < 1 ? 1 : total;
    final double value = total < 1
        ? 0
        : math.min(position.inSeconds.toDouble(), total).toDouble();

    final bool compactHeader =
        currentAppearance == 'minimal' || currentAppearance == 'transcript';

    return DecoratedBox(
      decoration: _backgroundDecoration(scheme, currentAppearance),
      child: SafeArea(
        child: Column(
          children: <Widget>[
            _topBar(context),
            Expanded(
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  // 极矮的屏幕（如 320×568）再收一档间距，保证封面不用低于下限。
                  final double gap = constraints.maxHeight < 520
                      ? 6
                      : _gapBlock;
                  final double cover = _coverSize(
                    constraints,
                    currentAppearance,
                    gap,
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
                        mainAxisAlignment: compactHeader
                            ? MainAxisAlignment.start
                            : MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          ..._header(context, currentAppearance, cover),
                          if (currentAppearance == 'transcript')
                            _transcriptPlaceholder(context)
                          else
                            SizedBox(height: gap),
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
                          SizedBox(height: gap),
                          _controls(context),
                          SizedBox(height: gap),
                          _secondaryActions(
                            context,
                            compact: currentAppearance == 'minimal',
                          ),
                          if (error != null) ...<Widget>[
                            SizedBox(height: gap),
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
                          SizedBox(height: gap),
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

  /// 封面尺寸：先给控件区留够高度预算，剩下的才给封面。
  ///
  /// 这样 360×640 / 390×844 这类屏幕上都能一屏放下，
  /// 极矮的屏幕则把封面压到 [_coverMin] 并收紧间距。
  double _coverSize(BoxConstraints constraints, String appearance, double gap) {
    if (appearance == 'minimal' || appearance == 'transcript') return 96;
    final double cap = switch (appearance) {
      'immersive' => math.min(
        constraints.maxWidth - 48,
        constraints.maxHeight * 0.56,
      ),
      'vinyl' => math.min(
        constraints.maxWidth - 72,
        constraints.maxHeight * 0.48,
      ),
      _ => math.min(constraints.maxWidth - 96, constraints.maxHeight * 0.34),
    };
    final double budget =
        constraints.maxHeight - _chromeHeight(appearance, gap);
    return math.max(_coverMin, math.min(cap, budget));
  }

  /// 封面之外的固定占用：标题区、进度条、控制键、快捷按钮和它们之间的间距。
  double _chromeHeight(String appearance, double gap) {
    double sum = 12; // 封面与标题之间
    // 书名 / 章节 / 书源信息药丸；沉浸外观的书名更大一号。
    sum += (appearance == 'immersive' ? 40 : 32) + 4 + 20 + 8 + 26;
    sum += gap; // 标题区之后
    if (isExternal) {
      sum += 176; // 外链提示卡
    } else if (live) {
      sum += 48; // 直播提示条
    } else {
      sum += 40 + 18; // 进度条 + 时间行
    }
    sum += gap; // 进度条之后
    sum += 76; // 播放 / 上一集 / 下一集
    if (onRewind != null || onFastForward != null) sum += 6 + 48;
    sum += gap + 58 + gap; // 快捷按钮行与间距
    if (error != null) sum += gap + 44;
    return sum;
  }

  BoxDecoration _backgroundDecoration(ColorScheme scheme, String appearance) {
    if (appearance == 'minimal' || appearance == 'transcript') {
      return BoxDecoration(color: scheme.surface);
    }
    if (appearance == 'immersive') {
      return BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            scheme.primary.withValues(alpha: 0.42),
            scheme.primaryContainer,
            scheme.secondaryContainer.withValues(alpha: 0.72),
            scheme.surface,
          ],
          stops: const <double>[0, 0.4, 0.72, 1],
        ),
      );
    }
    if (appearance == 'vinyl') {
      return BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Color.alphaBlend(
              scheme.inverseSurface.withValues(alpha: 0.12),
              scheme.surface,
            ),
            scheme.surface,
          ],
        ),
      );
    }
    return BoxDecoration(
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
    );
  }

  List<Widget> _header(
    BuildContext context,
    String appearance,
    double coverSize,
  ) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final bool compact = appearance == 'minimal' || appearance == 'transcript';
    if (compact) {
      return <Widget>[
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            CoverImage(
              url: book.coverUrl,
              title: book.title,
              width: coverSize,
              height: coverSize,
              radius: appearance == 'minimal' ? AppTheme.rXl : AppTheme.rMd,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    book.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    chapter.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ];
    }
    return <Widget>[
      Center(
        child: appearance == 'vinyl'
            ? _VinylDisc(
                size: coverSize,
                playing: playing,
                coverUrl: book.coverUrl,
                title: book.title,
              )
            : _cover(coverSize, immersive: appearance == 'immersive'),
      ),
      SizedBox(height: appearance == 'immersive' ? 20 : 16),
      Text(
        book.title,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: appearance == 'immersive'
            ? theme.textTheme.headlineMedium
            : theme.textTheme.headlineSmall,
      ),
      const SizedBox(height: 4),
      Text(
        chapter.title,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyMedium!.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 8),
      Center(
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          children: <Widget>[
            InfoPill(
              label: sourceName.isEmpty ? book.sourceId : sourceName,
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
    ];
  }

  Widget _transcriptPlaceholder(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Container(
      constraints: const BoxConstraints(minHeight: 220),
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppTheme.containerOf(scheme),
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(
            Icons.subtitles_outlined,
            size: 40,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(height: 16),
          Text('当前集暂无文稿', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
            '从文稿页导入字幕后显示',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium!.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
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
        if (onAddBookmark != null)
          IconButton(
            icon: const Icon(Icons.bookmark_add_outlined, size: 23),
            tooltip: '添加位置书签',
            onPressed: onAddBookmark,
          ),
        if (onFavorite != null)
          IconButton(
            icon: Icon(
              favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              size: 23,
              color: favorite ? scheme.primary : null,
            ),
            tooltip: favorite ? '取消收藏' : '收藏',
            onPressed: onFavorite,
          ),
        if (onAppearance != null)
          IconButton(
            icon: const Icon(Icons.palette_outlined, size: 23),
            tooltip: '播放器外观',
            onPressed: () => _showAppearanceSheet(context),
          ),
        IconButton(
          icon: const Icon(Icons.more_horiz_rounded, size: 24),
          tooltip: '更多',
          onPressed: () => _showMoreSheet(context),
        ),
      ],
    );
  }

  Widget _cover(double size, {bool immersive = false}) {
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
                color: scheme.primary.withValues(alpha: immersive ? 0.3 : 0.16),
                blurRadius: immersive ? 64 : 48,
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
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: <Widget>[
            if (onQueue != null)
              IconButton(
                iconSize: 28,
                icon: const Icon(Icons.queue_music_rounded),
                tooltip: '待播放列表',
                onPressed: onQueue,
              ),
            if (!live)
              IconButton(
                iconSize: 34,
                icon: const Icon(Icons.skip_previous_rounded),
                tooltip: '上一集',
                onPressed: onPrevious,
              ),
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
                          playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 40,
                          color: scheme.onPrimary,
                        ),
                ),
              ),
            ),
            if (!live)
              IconButton(
                iconSize: 34,
                icon: const Icon(Icons.skip_next_rounded),
                tooltip: '下一集',
                onPressed: onNext,
              ),
          ],
        ),
        if (onRewind != null || onFastForward != null) ...<Widget>[
          const SizedBox(height: 6),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 4,
            children: <Widget>[
              if (onRewind != null)
                TextButton.icon(
                  onPressed: onRewind,
                  icon: const Icon(Icons.fast_rewind_rounded),
                  label: Text('$seekStepSeconds 秒'),
                ),
              if (onFastForward != null)
                TextButton.icon(
                  onPressed: onFastForward,
                  icon: const Icon(Icons.fast_forward_rounded),
                  label: Text('$seekStepSeconds 秒'),
                ),
            ],
          ),
        ],
      ],
    );
  }

  /// 快捷按钮：一行五个等宽格子，只放最常用的开关，其余都收进「更多」。
  Widget _secondaryActions(BuildContext context, {bool compact = false}) {
    final List<Widget> tiles = <Widget>[
      if (!compact && onPlaybackMode != null && showPlaybackMode)
        _actionTile(
          context,
          icon: switch (playbackMode) {
            PlaybackMode.sequential => Icons.format_list_numbered_rounded,
            PlaybackMode.single => Icons.repeat_one_rounded,
            PlaybackMode.list => Icons.repeat_rounded,
          },
          label: switch (playbackMode) {
            PlaybackMode.sequential => '顺序',
            PlaybackMode.single => '单曲',
            PlaybackMode.list => '列表',
          },
          tooltip: switch (playbackMode) {
            PlaybackMode.sequential => '顺序播放，点按切换',
            PlaybackMode.single => '单曲循环，点按切换',
            PlaybackMode.list => '列表循环，点按切换',
          },
          active: playbackMode != PlaybackMode.sequential,
          onTap: () {
            final PlaybackMode next = switch (playbackMode) {
              PlaybackMode.sequential => PlaybackMode.single,
              PlaybackMode.single => PlaybackMode.list,
              PlaybackMode.list => PlaybackMode.sequential,
            };
            onPlaybackMode!.call(next);
          },
        ),
      if (!compact && onCache != null && !live)
        _actionTile(
          context,
          icon: cached ? Icons.download_done_rounded : Icons.download_outlined,
          label: cached ? '已缓存' : '缓存',
          tooltip: cached ? '本集已缓存' : '缓存本集',
          onTap: onCache,
          active: cached,
        ),
      if (!live)
        _actionTile(
          context,
          icon: Icons.speed_rounded,
          label: '${speed.toString().replaceAll('.0', '')}x',
          tooltip: '播放速度 ${speed.toString().replaceAll('.0', '')}x',
          onTap: () => _showSpeedSheet(context),
        ),
      if (onVolume != null)
        _actionTile(
          context,
          icon: Icons.volume_up_rounded,
          label: '音量',
          tooltip: '本书音量 ${volume.toStringAsFixed(1)}',
          onTap: () => _showVolumeSheet(context),
        ),
      _actionTile(
        context,
        icon: Icons.tune_rounded,
        label: '更多',
        tooltip: '更多播放设置',
        active: _hasAdvancedSettings,
        onTap: () => _showMoreSheet(context),
      ),
    ];
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (int i = 0; i < tiles.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: tiles[i]),
          ],
        ],
      ),
    );
  }

  /// 「更多」里是否已有非默认设置，用来给入口一个状态提示。
  bool get _hasAdvancedSettings =>
      sleepText.isNotEmpty ||
      skipSilence ||
      skipIntroSeconds > 0 ||
      skipOutroSeconds > 0 ||
      audioEffect != 'standard' ||
      notificationLayout != 'default';

  String _notificationLayoutLabel(String value) => switch (value) {
    'audiobook' => '听书',
    'chapter' => '章节',
    _ => '默认',
  };

  String _fontSizeLabel(String value) => switch (value) {
    'small' => '小',
    'large' => '大',
    _ => '中',
  };

  /// 等宽格子的快捷按钮：图标在上、短文案在下，保证一行排满且不挤压。
  Widget _actionTile(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String tooltip,
    required VoidCallback? onTap,
    bool active = false,
  }) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Color foreground = active ? scheme.primary : scheme.onSurfaceVariant;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active
            ? scheme.primaryContainer.withValues(alpha: 0.6)
            : AppTheme.containerOf(scheme),
        borderRadius: BorderRadius.circular(AppTheme.rMd),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(icon, size: 22, color: foreground),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelMedium!.copyWith(
                    color: foreground,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sheetSection(ThemeData theme, String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        title,
        style: theme.textTheme.labelLarge!.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );
  }

  /// 「更多」弹层：放不进主屏的设置按「播放 / 声音 / 其他」分区排列。
  Future<void> _showMoreSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) {
        final ThemeData theme = Theme.of(sheetContext);
        void open(VoidCallback next) {
          Navigator.pop(sheetContext);
          next();
        }

        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(sheetContext).size.height * 0.78,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _sheetSection(theme, '播放'),
                  if (book.description.trim().isNotEmpty)
                    ListTile(
                      leading: const Icon(Icons.info_outline_rounded),
                      title: const Text('简介'),
                      subtitle: const Text('查看书籍简介'),
                      onTap: () => open(() => _showIntroSheet(context)),
                    ),
                  if (onSearchBook != null)
                    ListTile(
                      leading: const Icon(Icons.manage_search_rounded),
                      title: const Text('搜索当前书籍'),
                      subtitle: const Text('用书名搜索其它数据源'),
                      onTap: () => open(onSearchBook!),
                    ),
                  if (onAddBookmark != null)
                    ListTile(
                      leading: const Icon(Icons.bookmark_add_outlined),
                      title: const Text('添加位置书签'),
                      subtitle: const Text('把当前进度存成书签'),
                      onTap: () => open(onAddBookmark!),
                    ),
                  if (onQueue != null)
                    ListTile(
                      leading: const Icon(Icons.queue_music_rounded),
                      title: const Text('待播放列表'),
                      subtitle: const Text('查看并跳转到其它集'),
                      onTap: () => open(onQueue!),
                    ),
                  if (!live && onSeekStepChanged != null)
                    ListTile(
                      leading: const Icon(Icons.av_timer_rounded),
                      title: const Text('快进快退步长'),
                      subtitle: Text('当前 $seekStepSeconds 秒'),
                      onTap: () => open(() => _showSeekStepSheet(context)),
                    ),
                  if (!live && onSkipOffsets != null)
                    ListTile(
                      leading: const Icon(Icons.cut_outlined),
                      title: const Text('片头片尾'),
                      subtitle: Text(
                        skipIntroSeconds == 0 && skipOutroSeconds == 0
                            ? '未设置，点按调整'
                            : '片头 $skipIntroSeconds 秒 / 片尾 $skipOutroSeconds 秒',
                      ),
                      onTap: () => open(() => _showSkipOffsetsSheet(context)),
                    ),
                  if (!live && onSkipSilence != null)
                    SwitchListTile(
                      secondary: const Icon(Icons.volume_off_outlined),
                      title: const Text('跳过静音'),
                      subtitle: const Text('自动略过长时间无声片段'),
                      value: skipSilence,
                      onChanged: (bool value) => onSkipSilence!.call(value),
                    ),
                  SwitchListTile(
                    secondary: const Icon(Icons.swap_horiz_rounded),
                    title: const Text('显示播放模式'),
                    subtitle: const Text('在快捷栏显示顺序 / 单曲 / 列表按钮'),
                    value: showPlaybackMode,
                    onChanged: onShowPlaybackModeChanged == null
                        ? null
                        : (bool value) => onShowPlaybackModeChanged!(value),
                  ),
                  _sheetSection(theme, '声音'),
                  if (onVolume != null)
                    ListTile(
                      leading: const Icon(Icons.volume_up_rounded),
                      title: const Text('音量'),
                      subtitle: Text(
                        '${volume.toStringAsFixed(1)} · 0.0–5.0，按书独立保存',
                      ),
                      onTap: () => open(() => _showVolumeSheet(context)),
                    ),
                  if (onAudioEffect != null)
                    ListTile(
                      leading: const Icon(Icons.equalizer_rounded),
                      title: Text(
                        '音效 · ${audioEffectPresetFor(audioEffect).label}',
                      ),
                      subtitle: Text(audioEffectStatusText),
                      onTap: () => open(() => _showAudioEffectSheet(context)),
                    ),
                  _sheetSection(theme, '其他'),
                  if (onNotificationLayout != null)
                    ListTile(
                      leading: const Icon(Icons.notifications_outlined),
                      title: const Text('通知栏布局'),
                      subtitle: Text(
                        _notificationLayoutLabel(notificationLayout),
                      ),
                      onTap: () => open(() => _showNotificationSheet(context)),
                    ),
                  ListTile(
                    leading: const Icon(Icons.bedtime_outlined),
                    title: const Text('定时关闭'),
                    subtitle: Text(sleepText.isEmpty ? '未开启' : sleepText),
                    onTap: () => open(() => _showSleepSheet(context)),
                  ),
                  if (onOpenTranscript != null)
                    ListTile(
                      leading: const Icon(Icons.lyrics_outlined),
                      title: const Text('章节文稿'),
                      subtitle: const Text('跟随播放、搜索、跳转或导入字幕'),
                      onTap: () => open(onOpenTranscript!),
                    ),
                  ListTile(
                    leading: const Icon(Icons.text_fields_rounded),
                    title: const Text('字幕与歌词设置'),
                    subtitle: Text(
                      '文稿字号：${_fontSizeLabel(transcriptFontSize)}',
                    ),
                    onTap: () =>
                        open(() => _showTranscriptSettingsSheet(context)),
                  ),
                  if (onCache != null && !live)
                    ListTile(
                      leading: const Icon(Icons.download_done_rounded),
                      title: const Text('缓存设置'),
                      subtitle: const Text('选择要缓存到本地的集数'),
                      onTap: () => open(onCache!),
                    ),
                  if (onOpenCachePage != null)
                    ListTile(
                      leading: const Icon(Icons.download_for_offline_outlined),
                      title: const Text('缓存管理'),
                      onTap: () => open(onOpenCachePage!),
                    ),
                  if (book.sourceUrl.isNotEmpty && onOpenSource != null)
                    ListTile(
                      leading: const Icon(Icons.open_in_new_rounded),
                      title: const Text('打开来源页面'),
                      subtitle: const Text('在浏览器里查看原始页面'),
                      onTap: () => open(onOpenSource!),
                    ),
                ],
              ),
            ),
          ),
        );
      },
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

  Future<void> _showAppearanceSheet(BuildContext context) async {
    const List<({String id, String label})> choices =
        <({String id, String label})>[
          (id: 'classic', label: '经典'),
          (id: 'immersive', label: '沉浸'),
          (id: 'vinyl', label: '黑胶'),
          (id: 'minimal', label: '极简'),
          (id: 'transcript', label: '文稿'),
        ];
    final String? picked = await showModalBottomSheet<String>(
      context: context,
      builder: (BuildContext sheetContext) => _SheetScaffold(
        title: '播放器外观',
        subtitle: '五种布局共用完整播放控制，选择会自动保存',
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: choices
              .map(
                (({String id, String label}) choice) => ChoicePill(
                  label: choice.label,
                  selected: appearance == choice.id,
                  onTap: () => Navigator.pop(sheetContext, choice.id),
                ),
              )
              .toList(),
        ),
      ),
    );
    if (picked != null) onAppearance?.call(picked);
  }

  Future<void> _showAudioEffectSheet(BuildContext context) async {
    final String? picked = await showModalBottomSheet<String>(
      context: context,
      builder: (BuildContext sheetContext) => _SheetScaffold(
        title: '播放音效',
        subtitle: audioEffectStatusText,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: AudioEffectPreset.values
                  .map(
                    (AudioEffectPreset preset) => ChoicePill(
                      label: preset.label,
                      selected: audioEffect == preset.id,
                      onTap: () => Navigator.pop(sheetContext, preset.id),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),
            Text(
              audioEffectsSupported
                  ? '均衡器会按设备实际频段映射增益；设备不支持时自动回退原声，不中断播放。'
                  : '当前使用原声。音效选择会保存，在支持的 Android 设备上恢复。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
    if (picked != null) onAudioEffect?.call(picked);
  }

  Future<void> _showNotificationSheet(BuildContext context) async {
    const List<({String id, String label})> choices =
        <({String id, String label})>[
          (id: 'default', label: '默认'),
          (id: 'audiobook', label: '听书'),
          (id: 'chapter', label: '章节'),
        ];
    final String? picked = await showModalBottomSheet<String>(
      context: context,
      builder: (BuildContext sheetContext) => _SheetScaffold(
        title: '通知栏布局',
        subtitle: '保存偏好，并在下一次加载或切集时写入媒体信息',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: choices
                  .map(
                    (({String id, String label}) choice) => ChoicePill(
                      label: choice.label,
                      selected: notificationLayout == choice.id,
                      onTap: () => Navigator.pop(sheetContext, choice.id),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),
            Text(
              '听书布局将前后操作语义设为快退/快进，默认与章节布局设为上一集/下一集。实际通知按钮由 just_audio_background 与系统决定，不保证新增系统不支持的按钮。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
    if (picked != null) onNotificationLayout?.call(picked);
  }

  /// 书籍简介弹层：长文本可滚动、可选中复制。
  Future<void> _showIntroSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) {
        final ThemeData theme = Theme.of(sheetContext);
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(sheetContext).size.height * 0.7,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('简介', style: theme.textTheme.titleLarge),
                  const SizedBox(height: 4),
                  Text(
                    book.title,
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  SelectableText(
                    book.description.trim(),
                    style: theme.textTheme.bodyMedium!.copyWith(height: 1.7),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// 字幕与歌词设置：目前提供文稿字号三档。
  Future<void> _showTranscriptSettingsSheet(BuildContext context) async {
    String current = transcriptFontSize;
    final String? picked = await showModalBottomSheet<String>(
      context: context,
      builder: (BuildContext sheetContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setSheetState) =>
            _SheetScaffold(
              title: '字幕与歌词',
              subtitle: '调整章节文稿与歌词的字号',
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      for (final MapEntry<String, String> item
                          in const <String, String>{
                            'small': '小',
                            'medium': '中',
                            'large': '大',
                          }.entries)
                        ChoicePill(
                          label: item.value,
                          selected: current == item.key,
                          onTap: () => setSheetState(() => current = item.key),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  PrimaryButton(
                    label: '使用${_fontSizeLabel(current)}字号',
                    expanded: true,
                    onPressed: () => Navigator.pop(sheetContext, current),
                  ),
                ],
              ),
            ),
      ),
    );
    if (picked != null) onTranscriptFontSizeChanged?.call(picked);
  }

  Future<void> _showVolumeSheet(BuildContext context) async {
    double value = volume.clamp(0.0, 5.0);
    final double? picked = await showModalBottomSheet<double>(
      context: context,
      builder: (BuildContext sheetContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setSheetState) {
          return _SheetScaffold(
            title: '本书音量',
            subtitle: '0.0–5.0，切换书籍后恢复各自的音量',
            child: Column(
              children: <Widget>[
                Slider(
                  value: value,
                  min: 0,
                  max: 5,
                  divisions: 50,
                  label: value.toStringAsFixed(1),
                  onChanged: (double next) => setSheetState(() => value = next),
                ),
                Text(
                  value.toStringAsFixed(1),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    TonalButton(
                      label: '音量 −',
                      onPressed: () => setSheetState(
                        () => value = (value - 0.2).clamp(0.0, 5.0),
                      ),
                    ),
                    const SizedBox(width: 12),
                    TonalButton(
                      label: '音量 +',
                      onPressed: () => setSheetState(
                        () => value = (value + 0.2).clamp(0.0, 5.0),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                PrimaryButton(
                  label: '应用音量 ${value.toStringAsFixed(1)}',
                  expanded: true,
                  onPressed: () => Navigator.pop(sheetContext, value),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (picked != null) onVolume?.call(picked);
  }

  Future<void> _showSeekStepSheet(BuildContext context) async {
    int value = seekStepSeconds.clamp(5, 120);
    final int? picked = await showModalBottomSheet<int>(
      context: context,
      builder: (BuildContext sheetContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setSheetState) {
          return _SheetScaffold(
            title: '快进快退步长',
            subtitle: '全局设置，可选 5–120 秒',
            child: Column(
              children: <Widget>[
                Slider(
                  value: value.toDouble(),
                  min: 5,
                  max: 120,
                  divisions: 115,
                  label: '$value 秒',
                  onChanged: (double next) =>
                      setSheetState(() => value = next.round()),
                ),
                Text('$value 秒', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 16),
                PrimaryButton(
                  label: '使用 $value 秒步长',
                  expanded: true,
                  onPressed: () => Navigator.pop(sheetContext, value),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (picked != null) onSeekStepChanged?.call(picked);
  }

  Future<void> _showSkipOffsetsSheet(BuildContext context) async {
    int intro = skipIntroSeconds.clamp(0, 600);
    int outro = skipOutroSeconds.clamp(0, 600);
    final ({int intro, int outro})? picked =
        await showModalBottomSheet<({int intro, int outro})>(
          context: context,
          builder: (BuildContext sheetContext) => StatefulBuilder(
            builder: (BuildContext context, StateSetter setSheetState) {
              return _SheetScaffold(
                title: '本书片头片尾',
                subtitle: '开始播放时跳过片头，到片尾前自动完成本集',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text('跳过片头 $intro 秒'),
                    Slider(
                      value: intro.toDouble(),
                      min: 0,
                      max: 600,
                      divisions: 120,
                      label: '$intro 秒',
                      onChanged: (double next) =>
                          setSheetState(() => intro = next.round()),
                    ),
                    Text('跳过片尾 $outro 秒'),
                    Slider(
                      value: outro.toDouble(),
                      min: 0,
                      max: 600,
                      divisions: 120,
                      label: '$outro 秒',
                      onChanged: (double next) =>
                          setSheetState(() => outro = next.round()),
                    ),
                    const SizedBox(height: 8),
                    PrimaryButton(
                      label: '保存片头片尾',
                      expanded: true,
                      onPressed: () => Navigator.pop(sheetContext, (
                        intro: intro,
                        outro: outro,
                      )),
                    ),
                  ],
                ),
              );
            },
          ),
        );
    if (picked != null) {
      onSkipOffsets?.call(picked.intro, picked.outro);
    }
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
            subtitle: '本书独立设置，0.5x–3.0x；新书使用全局默认倍速',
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
                if (onSleepCurrentChapter != null)
                  ChoicePill(
                    label: '当前集结束',
                    selected: sleepMode == SleepTimerMode.chapterEnd,
                    onTap: () {
                      onSleepCurrentChapter!.call();
                      Navigator.pop(sheetContext);
                    },
                  ),
                if (onSleepChapterCount != null) ...<Widget>[
                  for (final int count in <int>[2, 3, 5, 10])
                    ChoicePill(
                      label: '播完 $count 集',
                      selected:
                          sleepMode == SleepTimerMode.chapterCount &&
                          sleepChaptersRemaining == count,
                      onTap: () {
                        onSleepChapterCount!(count);
                        Navigator.pop(sheetContext);
                      },
                    ),
                  ChoicePill(
                    label: '自定义集数…',
                    selected: false,
                    onTap: () async {
                      final int? count = await _askChapterCount(context);
                      if (count != null && sheetContext.mounted) {
                        onSleepChapterCount!(count);
                        Navigator.pop(sheetContext);
                      }
                    },
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '可选 1–720 分钟、当前集结束或播完 N 集；最后 10 秒音量渐弱，停止后恢复。',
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

  Future<int?> _askChapterCount(BuildContext context) async {
    final TextEditingController controller = TextEditingController(text: '3');
    final int? count = await showDialog<int>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('播完指定集数'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '集数（包含当前集）',
            helperText: '1–100',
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
              if (value == null || value < 1 || value > 100) return;
              Navigator.pop(dialogContext, value);
            },
            child: const Text('开始'),
          ),
        ],
      ),
    );
    controller.dispose();
    return count;
  }
}

class _VinylDisc extends StatefulWidget {
  const _VinylDisc({
    required this.size,
    required this.playing,
    required this.coverUrl,
    required this.title,
  });

  final double size;
  final bool playing;
  final String coverUrl;
  final String title;

  @override
  State<_VinylDisc> createState() => _VinylDiscState();
}

class _VinylDiscState extends State<_VinylDisc>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  );

  @override
  void initState() {
    super.initState();
    _syncRotation();
  }

  @override
  void didUpdateWidget(covariant _VinylDisc oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing != widget.playing) _syncRotation();
  }

  void _syncRotation() {
    if (widget.playing) {
      if (!_controller.isAnimating) _controller.repeat();
    } else if (_controller.isAnimating) {
      // 保留当前角度，继续播放时从这里接着转。
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: '黑胶唱片，播放时旋转',
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: RotationTransition(
          key: const ValueKey<String>('vinyl-disc-rotation'),
          turns: _controller,
          child: CustomPaint(
            foregroundPainter: const _VinylGroovesPainter(),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const RadialGradient(
                  colors: <Color>[
                    Color(0xFF333338),
                    Color(0xFF111114),
                    Color(0xFF050506),
                  ],
                  stops: <double>[0, 0.55, 1],
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: scheme.shadow.withValues(alpha: 0.35),
                    blurRadius: 28,
                    offset: const Offset(0, 14),
                  ),
                ],
              ),
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  CoverImage(
                    url: widget.coverUrl,
                    title: widget.title,
                    width: widget.size * 0.44,
                    height: widget.size * 0.44,
                    radius: widget.size * 0.22,
                  ),
                  Container(
                    width: math.max(8, widget.size * 0.035),
                    height: math.max(8, widget.size * 0.035),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: scheme.surface,
                      border: Border.all(color: scheme.outline, width: 2),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VinylGroovesPainter extends CustomPainter {
  const _VinylGroovesPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = size.center(Offset.zero);
    final Paint paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0xFFFFFFFF).withValues(alpha: 0.09);
    for (
      double radius = size.width * 0.28;
      radius < size.width * 0.49;
      radius += 6
    ) {
      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _VinylGroovesPainter oldDelegate) => false;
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
