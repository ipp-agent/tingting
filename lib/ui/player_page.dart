import 'package:flutter/material.dart';

import '../models.dart';
import '../services/text_utils.dart';
import 'app_scope.dart';
import 'launch_utils.dart';
import 'widgets.dart';

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return AnimatedBuilder(
      animation: app.player,
      builder: (BuildContext context, Widget? child) {
        final player = app.player;
        final book = player.book;
        if (book == null) return const SizedBox.shrink();
        return Container(
          decoration: BoxDecoration(
            color: Colors.teal.shade50,
            border: Border(top: BorderSide(color: Colors.teal.shade100)),
          ),
          child: ListTile(
            dense: true,
            leading: player.isExternal
                ? const Icon(Icons.open_in_new, color: Colors.teal)
                : Icon(
                    player.isPlaying ? Icons.pause_circle : Icons.play_circle,
                    color: Colors.teal,
                  ),
            title: Text(
              book.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              player.chapter?.title ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Text(TextUtils.formatDuration(player.position)),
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
          ),
        );
      },
    );
  }
}

class PlayerPage extends StatelessWidget {
  const PlayerPage({Key? key}) : super(key: key);

  Future<void> _playIndex(BuildContext context, int delta) async {
    final app = AppScope.of(context);
    final player = app.player;
    final book = player.book;
    final chapter = player.chapter;
    if (book == null || chapter == null || book.chapters.isEmpty) return;
    final current = book.chapters.indexWhere((Chapter c) => c.id == chapter.id);
    final next = current + delta;
    if (next < 0 || next >= book.chapters.length) return;
    try {
      final external = await app.play(book, book.chapters[next]);
      if (external != null) {
        // ignore: use_build_context_synchronously
        await launchExternal(context, external);
      }
    } catch (error) {
      // ignore: use_build_context_synchronously
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('切换失败：$error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return AnimatedBuilder(
      animation: app.player,
      builder: (BuildContext context, Widget? child) {
        final player = app.player;
        final book = player.book;
        final chapter = player.chapter;
        if (book == null || chapter == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('正在播放')),
            body: const Center(child: Text('还没有播放任何内容')),
          );
        }

        final duration = player.duration;
        final max = duration.inSeconds < 1 ? 1.0 : duration.inSeconds.toDouble();
        final value = duration.inSeconds < 1
            ? 0.0
            : (player.position.inSeconds > duration.inSeconds
                ? max
                : player.position.inSeconds.toDouble());

        return Scaffold(
          appBar: AppBar(
            title: const Text('正在播放'),
            actions: <Widget>[
              IconButton(
                icon: const Icon(Icons.open_in_new),
                tooltip: '打开源站',
                onPressed: () {
                  final url = book.sourceUrl;
                  if (url.isNotEmpty) launchExternal(context, url);
                },
              ),
            ],
          ),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  CoverImage(url: book.coverUrl, width: 120, height: 160),
                  const SizedBox(height: 20),
                  Text(
                    book.title,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headline6,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    chapter.title,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 24),
                  if (player.isExternal)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Column(
                        children: <Widget>[
                          const Text(
                            '该数据源只提供官方页面播放，点击下面按钮在浏览器打开。',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                          ElevatedButton.icon(
                            onPressed: () => launchExternal(
                              context,
                              player.playable?.url ?? book.sourceUrl,
                            ),
                            icon: const Icon(Icons.open_in_new),
                            label: const Text('打开官方页面'),
                          ),
                        ],
                      ),
                    )
                  else
                    Column(
                      children: <Widget>[
                        Slider(
                          value: value,
                          max: max,
                          onChanged: (double next) =>
                              player.seek(Duration(seconds: next.toInt())),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: <Widget>[
                              Text(TextUtils.formatDuration(player.position)),
                              Text(TextUtils.formatDuration(player.duration)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: <Widget>[
                      IconButton(
                        icon: const Icon(Icons.skip_previous, size: 36),
                        onPressed: () => _playIndex(context, -1),
                      ),
                      CircleAvatar(
                        radius: 32,
                        child: IconButton(
                          icon: Icon(
                            player.isPlaying ? Icons.pause : Icons.play_arrow,
                            size: 32,
                          ),
                          onPressed: player.isExternal
                              ? null
                              : () => player.playPause(),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.skip_next, size: 36),
                        onPressed: () => _playIndex(context, 1),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Row(
                    children: <Widget>[
                      const Icon(Icons.speed),
                      const SizedBox(width: 12),
                      DropdownButton<double>(
                        value: player.speed,
                        items: const <double>[0.75, 1.0, 1.25, 1.5, 2.0, 3.0]
                            .map((double speed) => DropdownMenuItem<double>(
                                  value: speed,
                                  child: Text('${speed}x'),
                                ))
                            .toList(),
                        onChanged: (double? value) {
                          if (value == null) return;
                          player.setSpeed(value);
                          app.settings.setSpeed(value);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      const Icon(Icons.timer),
                      const SizedBox(width: 12),
                      const Text('定时关闭：'),
                      const SizedBox(width: 4),
                      DropdownButton<int>(
                        value: 0,
                        hint: Text(
                          player.sleepRemainingText.isEmpty
                              ? '关闭'
                              : player.sleepRemainingText,
                        ),
                        items: const <DropdownMenuItem<int>>[
                          DropdownMenuItem<int>(value: 0, child: Text('关闭')),
                          DropdownMenuItem<int>(value: 15, child: Text('15 分钟')),
                          DropdownMenuItem<int>(value: 30, child: Text('30 分钟')),
                          DropdownMenuItem<int>(value: 60, child: Text('60 分钟')),
                        ],
                        onChanged: (int? minutes) {
                          if (minutes == null) return;
                          if (minutes == 0) {
                            player.cancelSleepTimer();
                          } else {
                            player.setSleepTimer(minutes);
                          }
                        },
                      ),
                    ],
                  ),
                  if (player.error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Text(
                        '播放错误：${player.error}',
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
