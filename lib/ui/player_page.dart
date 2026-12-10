import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/text_utils.dart';
import 'app_scope.dart';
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
  final ValueChanged<Duration>? onSeek;
  final VoidCallback? onPlayPause;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback? onOpenSource;
  final ValueChanged<double>? onSpeed;
  final ValueChanged<int?>? onSleep;
  final VoidCallback? onFavorite;

  static const List<double> _speeds = <double>[0.75, 1.0, 1.25, 1.5, 2.0, 3.0];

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
                            child: InfoPill(
                              label: sourceName.isEmpty
                                  ? book.sourceId
                                  : sourceName,
                              icon: Icons.podcasts_rounded,
                              tone: InfoPillTone.primary,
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
          onPressed: onOpenSource,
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
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: <Widget>[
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
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 18, color: foreground),
              const SizedBox(width: 6),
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
    final double? picked = await showModalBottomSheet<double>(
      context: context,
      builder: (BuildContext context) => _SheetScaffold(
        title: '播放速度',
        subtitle: '语速会记住，下次继续用',
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _speeds.map((double item) {
            return ChoicePill(
              label: '${item.toString().replaceAll('.0', '')}x',
              selected: item == speed,
              onTap: () => Navigator.pop(context, item),
            );
          }).toList(),
        ),
      ),
    );
    if (picked != null) onSpeed?.call(picked);
  }

  Future<void> _showSleepSheet(BuildContext context) async {
    final int? picked = await showModalBottomSheet<int>(
      context: context,
      builder: (BuildContext context) => _SheetScaffold(
        title: '定时关闭',
        subtitle: '到点自动暂停，适合睡前听',
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <int?>[null, 15, 30, 60, 90].map((int? minutes) {
            final String label = minutes == null ? '关闭' : '$minutes 分钟';
            final bool selected = minutes == null
                ? sleepText.isEmpty
                : sleepText.contains('$minutes');
            return ChoicePill(
              label: label,
              selected: selected,
              onTap: () => Navigator.pop(context, minutes ?? 0),
            );
          }).toList(),
        ),
      ),
    );
    if (picked != null) onSleep?.call(picked);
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
