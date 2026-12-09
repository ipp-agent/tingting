import 'package:flutter/material.dart';

import '../models.dart';
import '../services/text_utils.dart';
import 'app_scope.dart';
import 'launch_utils.dart';
import 'widgets.dart';

class BookDetailPage extends StatefulWidget {
  const BookDetailPage({Key? key, required this.book}) : super(key: key);

  final Book book;

  @override
  State<BookDetailPage> createState() => _BookDetailPageState();
}

class _BookDetailPageState extends State<BookDetailPage> {
  late Book _book;
  bool _loadingDetail = false;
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
      final app = AppScope.of(context);
      final detailed = await app.openBook(_book);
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
      final externalUrl = await app.play(_book, chapter);
      if (externalUrl != null && mounted) {
        await launchExternal(context, externalUrl);
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('播放失败：$error')),
      );
    } finally {
      if (mounted) setState(() => _playingChapterId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(_book.title),
        actions: <Widget>[
          AnimatedBuilder(
            animation: app.library,
            builder: (BuildContext context, Widget? child) {
              final favorite = app.library.isFavorite(_book.id);
              return IconButton(
                icon: Icon(favorite ? Icons.favorite : Icons.favorite_border),
                tooltip: favorite ? '取消收藏' : '加入书架',
                onPressed: () => app.toggleFavorite(_book),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                CoverImage(url: _book.coverUrl, width: 96, height: 132),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        _book.title,
                        style: Theme.of(context).textTheme.headline6,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        <String>[
                          if (_book.author.isNotEmpty) _book.author,
                          app.sourceOf(_book.sourceId)?.name ?? _book.sourceId,
                          if (_book.chapters.isNotEmpty)
                            '${_book.chapters.length} 集',
                        ].join(' · '),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (_book.description.isNotEmpty)
              Text(_book.description, style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                ElevatedButton.icon(
                  onPressed: _book.chapters.isEmpty
                      ? null
                      : () => _play(_book.chapters.first),
                  icon: const Icon(Icons.play_arrow),
                  label: Text(_book.chapters.isEmpty ? '暂无章节' : '播放第一集'),
                ),
                const SizedBox(width: 12),
                if (_book.sourceUrl.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () => launchExternal(context, _book.sourceUrl),
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('打开源站'),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (_loadingDetail)
              const Center(child: CircularProgressIndicator())
            else if (_book.chapters.isEmpty)
              const EmptyView(
                message: '这个数据源没有提供章节列表。可以点「打开源站」收听。',
                icon: Icons.playlist_play,
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '章节目录',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  ..._book.chapters.asMap().entries.map(
                    (MapEntry<int, Chapter> entry) {
                      final index = entry.key;
                      final chapter = entry.value;
                      final entryRecord = app.library.entryFor(_book.id);
                      final resume = entryRecord != null &&
                              entryRecord.chapterId == chapter.id &&
                              entryRecord.position.inSeconds > 5
                          ? ' · 听到 ${TextUtils.formatDuration(entryRecord.position)}'
                          : '';
                      return ListTile(
                        dense: true,
                        leading: CircleAvatar(
                          child: Text('${index + 1}'),
                        ),
                        title: Text(chapter.title),
                        subtitle: Text(
                          '${TextUtils.formatDuration(chapter.duration)}$resume',
                        ),
                        trailing: _playingChapterId == chapter.id
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.play_circle_outline),
                        onTap: () => _play(chapter),
                      );
                    },
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
