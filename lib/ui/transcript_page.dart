import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../services/player_service.dart';
import '../services/transcript_service.dart';

/// 把现有 PlayerService 适配成页面需要的 `ValueListenable<Duration>`。
/// 适配器只移除自己的监听，不会释放 PlayerService。
class PlayerTranscriptPosition extends ChangeNotifier
    implements ValueListenable<Duration> {
  PlayerTranscriptPosition(this._player) : _value = _player.position {
    _player.addListener(_sync);
  }

  final PlayerService _player;
  Duration _value;

  @override
  Duration get value => _value;

  void _sync() {
    if (_value == _player.position) return;
    _value = _player.position;
    notifyListeners();
  }

  @override
  void dispose() {
    _player.removeListener(_sync);
    super.dispose();
  }
}

class TranscriptPage extends StatefulWidget {
  const TranscriptPage({
    super.key,
    required this.store,
    required this.bookId,
    required this.chapterId,
    required this.positionListenable,
    required this.onSeek,
    this.chapterTitle = '',
    this.textScale = 1.0,
  });

  final TranscriptStore store;
  final String bookId;
  final String chapterId;
  final String chapterTitle;
  final ValueListenable<Duration> positionListenable;
  final Future<void> Function(Duration position) onSeek;

  /// 文稿字号倍率（来自设置里的字幕与歌词设置）。
  final double textScale;

  @override
  State<TranscriptPage> createState() => _TranscriptPageState();
}

class _TranscriptPageState extends State<TranscriptPage> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  List<TranscriptCue> _cues = const <TranscriptCue>[];
  List<GlobalKey> _itemKeys = <GlobalKey>[];
  List<int> _visibleIndices = const <int>[];
  Duration _position = Duration.zero;
  String _query = '';
  int _activeIndex = -1;
  int _loadGeneration = 0;
  bool _loading = true;
  bool _autoScroll = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _position = widget.positionListenable.value;
    widget.positionListenable.addListener(_positionChanged);
    widget.store.addListener(_storeChanged);
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant TranscriptPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.positionListenable != widget.positionListenable) {
      oldWidget.positionListenable.removeListener(_positionChanged);
      widget.positionListenable.addListener(_positionChanged);
      _position = widget.positionListenable.value;
    }
    if (oldWidget.store != widget.store) {
      oldWidget.store.removeListener(_storeChanged);
      widget.store.addListener(_storeChanged);
    }
    if (oldWidget.store != widget.store ||
        oldWidget.bookId != widget.bookId ||
        oldWidget.chapterId != widget.chapterId) {
      unawaited(_load());
    } else if (oldWidget.positionListenable != widget.positionListenable) {
      _updateActive(scroll: true);
    }
  }

  @override
  void dispose() {
    _loadGeneration += 1;
    widget.positionListenable.removeListener(_positionChanged);
    widget.store.removeListener(_storeChanged);
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final int generation = ++_loadGeneration;
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final List<TranscriptCue>? cues = await widget.store.load(
        bookId: widget.bookId,
        chapterId: widget.chapterId,
      );
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _cues = cues ?? const <TranscriptCue>[];
        _itemKeys = List<GlobalKey>.generate(
          _cues.length,
          (int index) => GlobalKey(),
        );
        _loading = false;
        _error = null;
        _rebuildVisibleIndices();
        _activeIndex = _findActiveIndex();
      });
      _scheduleActiveScroll();
    } on Object catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  void _storeChanged() {
    unawaited(_load());
  }

  void _positionChanged() {
    if (!mounted) return;
    _position = widget.positionListenable.value;
    _updateActive(scroll: true);
  }

  void _updateActive({required bool scroll}) {
    final int next = _findActiveIndex();
    if (next == _activeIndex) return;
    setState(() => _activeIndex = next);
    if (scroll) _scheduleActiveScroll();
  }

  int _findActiveIndex() {
    var result = -1;
    for (var index = 0; index < _cues.length; index += 1) {
      final TranscriptCue cue = _cues[index];
      if (cue.start > _position) break;
      // start == end 用于无时间正文和 LRC 最后一条；保持到最后一个后续 cue。
      if (cue.end == cue.start || _position < cue.end) result = index;
    }
    return result;
  }

  void _rebuildVisibleIndices() {
    final String needle = _query.trim().toLowerCase();
    _visibleIndices = List<int>.unmodifiable(<int>[
      for (var index = 0; index < _cues.length; index += 1)
        if (needle.isEmpty || _cues[index].text.toLowerCase().contains(needle))
          index,
    ]);
  }

  void _searchChanged(String value) {
    setState(() {
      _query = value;
      _rebuildVisibleIndices();
    });
    _scheduleActiveScroll();
  }

  void _scheduleActiveScroll() {
    if (!_autoScroll || _activeIndex < 0) return;
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (!mounted || !_autoScroll) return;
      if (!_visibleIndices.contains(_activeIndex)) return;
      final BuildContext? itemContext = _itemKeys[_activeIndex].currentContext;
      if (itemContext == null) return;
      unawaited(
        Scrollable.ensureVisible(
          itemContext,
          alignment: 0.35,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
        ),
      );
    });
  }

  Future<void> _seek(TranscriptCue cue) async {
    try {
      await widget.onSeek(cue.start);
      if (!mounted) return;
      _position = cue.start;
      _updateActive(scroll: true);
    } on Object catch (error) {
      _showMessage('跳转失败：$error');
    }
  }

  Future<void> _showImportDialog() async {
    final TextEditingController controller = TextEditingController();
    final String? source = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('导入文稿'),
        content: SizedBox(
          width: 560,
          child: TextField(
            controller: controller,
            autofocus: true,
            minLines: 8,
            maxLines: 14,
            decoration: const InputDecoration(
              hintText: '粘贴 SRT、WebVTT 或 LRC 文本',
              alignLabelWithHint: true,
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: const Text('导入'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (source == null || !mounted) return;
    try {
      await widget.store.importText(
        bookId: widget.bookId,
        chapterId: widget.chapterId,
        source: source,
      );
      if (!mounted) return;
      _showMessage('文稿已导入');
    } on Object catch (error) {
      _showMessage('导入失败：$error');
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.chapterTitle.isEmpty ? '章节文稿' : widget.chapterTitle),
        actions: <Widget>[
          IconButton(
            tooltip: _autoScroll ? '暂停自动滚动' : '开启自动滚动',
            onPressed: _cues.isEmpty
                ? null
                : () {
                    setState(() => _autoScroll = !_autoScroll);
                    if (_autoScroll) _scheduleActiveScroll();
                  },
            icon: Icon(
              _autoScroll ? Icons.sync_rounded : Icons.sync_disabled_rounded,
            ),
          ),
          IconButton(
            tooltip: '导入文稿',
            onPressed: _showImportDialog,
            icon: const Icon(Icons.upload_file_rounded),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: TextField(
              controller: _searchController,
              onChanged: _searchChanged,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: '搜索当前章节文稿',
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: '清除搜索',
                        onPressed: () {
                          _searchController.clear();
                          _searchChanged('');
                        },
                        icon: const Icon(Icons.clear_rounded),
                      ),
              ),
            ),
          ),
          if (!_loading && _query.isNotEmpty && _cues.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '找到 ${_visibleIndices.length} 条，共 ${_cues.length} 条',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          Expanded(child: _buildBody(colors)),
        ],
      ),
    );
  }

  Widget _buildBody(ColorScheme colors) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text('文稿读取失败', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    if (_cues.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.lyrics_outlined, size: 48, color: colors.primary),
            const SizedBox(height: 12),
            const Text('当前章节还没有文稿'),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _showImportDialog,
              icon: const Icon(Icons.upload_file_rounded),
              label: const Text('导入 SRT / WebVTT / LRC'),
            ),
          ],
        ),
      );
    }
    if (_visibleIndices.isEmpty) {
      return const Center(child: Text('没有匹配的文稿'));
    }
    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      itemCount: _visibleIndices.length,
      itemBuilder: (BuildContext context, int visibleIndex) {
        final int index = _visibleIndices[visibleIndex];
        final TranscriptCue cue = _cues[index];
        final bool active = index == _activeIndex;
        final Color background = active
            ? colors.secondaryContainer
            : colors.surfaceContainerLow;
        final Color foreground = active
            ? colors.onSecondaryContainer
            : colors.onSurface;
        return Padding(
          key: _itemKeys[index],
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Material(
            color: background,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: Semantics(
              button: true,
              selected: active,
              child: InkWell(
                onTap: () => unawaited(_seek(cue)),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        _cueTime(cue),
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              color: active ? colors.primary : foreground,
                              fontWeight: active
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        cue.text,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: foreground,
                          fontSize:
                              (Theme.of(context)
                                      .textTheme
                                      .bodyLarge
                                      ?.fontSize ??
                                  16) *
                              widget.textScale,
                          fontWeight: active
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  static String _cueTime(TranscriptCue cue) {
    final String start = _formatTime(cue.start);
    if (cue.end == cue.start) return start;
    return '$start – ${_formatTime(cue.end)}';
  }

  static String _formatTime(Duration value) {
    final int hours = value.inHours;
    final int minutes = value.inMinutes % 60;
    final int seconds = value.inSeconds % 60;
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:'
          '${minutes.toString().padLeft(2, '0')}:'
          '${seconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }
}
