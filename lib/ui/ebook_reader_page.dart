import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../ebook/ebook_models.dart';
import '../ebook/ebook_store.dart';
import '../ebook/ebook_text.dart';
import '../ebook/tts_service.dart';

class EbookReaderPage extends StatefulWidget {
  const EbookReaderPage({
    required this.store,
    required this.tts,
    required this.book,
    super.key,
  });

  final EbookStore store;
  final TtsService tts;
  final EbookBook book;

  @override
  State<EbookReaderPage> createState() => _EbookReaderPageState();
}

class _EbookReaderPageState extends State<EbookReaderPage> {
  late EbookBook _book = widget.book;
  EbookDocument? _document;
  String? _error;
  bool _loading = true;
  bool _switching = false;
  int _chapterIndex = 0;
  double _fontSize = 18;
  final ScrollController _scrollController = ScrollController();
  int _lastScrolledSegment = -1;

  @override
  void initState() {
    super.initState();
    widget.tts.addListener(_onTtsChanged);
    widget.tts.onProgress = _onProgress;
    widget.tts.onFinished = _onFinished;
    widget.tts.onError = _onTtsError;
    unawaited(_loadBook());
  }

  Future<void> _loadBook() async {
    try {
      final EbookDocument document = await widget.store.openBook(_book);
      if (!mounted) return;
      setState(() {
        _document = document;
        _chapterIndex = _book.position.chapterIndex.clamp(
          0,
          math.max(0, document.chapters.length - 1),
        );
        _loading = false;
      });
      await _prepareChapter(
        initialSegment: _book.position.segmentIndex,
        characterOffset: _book.position.characterOffset,
      );
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '$error';
        });
      }
    }
  }

  Future<void> _prepareChapter({
    int initialSegment = 0,
    int characterOffset = 0,
  }) async {
    final EbookChapter? chapter = _currentChapter;
    if (chapter == null) return;
    final EbookSettings settings = _book.settings;
    final String text = EbookTextProcessor.clean(
      chapter.text,
      settings.cleanupPatterns,
    );
    await widget.tts.loadText(
      text,
      initialSegment: initialSegment,
      characterOffset: characterOffset,
      speechTransform: (String value) => EbookTextProcessor.pronunciation(
        value,
        settings.pronunciationReplacements,
      ),
    );
    await widget.tts.configure(
      speechRate: settings.speechRate,
      voiceName: settings.voiceName,
      voiceLocale: settings.voiceLocale,
    );
    _lastScrolledSegment = -1;
  }

  EbookChapter? get _currentChapter {
    final EbookDocument? document = _document;
    if (document == null || _chapterIndex >= document.chapters.length) {
      return null;
    }
    return document.chapters[_chapterIndex];
  }

  void _onTtsChanged() {
    if (!mounted) return;
    setState(() {});
    if (!widget.tts.isPlaying ||
        _lastScrolledSegment == widget.tts.currentSegmentIndex) {
      return;
    }
    _lastScrolledSegment = widget.tts.currentSegmentIndex;
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (!mounted || !_scrollController.hasClients) return;
      final ScrollPosition position = _scrollController.position;
      if (!position.hasContentDimensions) return;
      final int total = _currentChapter?.text.length ?? 1;
      final int offset = widget.tts.segments.isEmpty
          ? 0
          : widget.tts.segments[widget.tts.currentSegmentIndex].start;
      final double target =
          position.maxScrollExtent * offset / math.max(1, total);
      unawaited(
        _scrollController.animateTo(
          target.clamp(0.0, position.maxScrollExtent),
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        ),
      );
    });
  }

  void _onProgress(TtsPlaybackProgress progress) {
    if (_loading || _switching) return;
    unawaited(_savePosition(progress.characterOffset));
  }

  void _onFinished() {
    unawaited(_savePosition(_currentChapter?.text.length ?? 0));
  }

  void _onTtsError(String message) {
    if (mounted) _toast('朗读失败：$message');
  }

  Future<void> _savePosition(int characterOffset) async {
    _book = _book.copyWith(
      position: EbookPosition(
        chapterIndex: _chapterIndex,
        segmentIndex: widget.tts.currentSegmentIndex,
        characterOffset: characterOffset,
      ),
    );
    try {
      await widget.store.savePosition(_book.id, _book.position);
    } catch (_) {
      // 朗读不依赖进度写盘成功，下一次回调还会重试。
    }
  }

  Future<void> _goToChapter(int index) async {
    if (_switching || _document == null || index == _chapterIndex) return;
    if (index < 0 || index >= _document!.chapters.length) return;
    await _savePosition(
      widget.tts.segments.isEmpty
          ? 0
          : widget.tts.segments[widget.tts.currentSegmentIndex].start,
    );
    if (!mounted) return;
    _switching = true;
    await widget.tts.stop();
    setState(() => _chapterIndex = index);
    try {
      await _prepareChapter();
      await _savePosition(0);
      if (_scrollController.hasClients) _scrollController.jumpTo(0);
    } catch (error) {
      if (mounted) _toast('切换章节失败：$error');
    } finally {
      _switching = false;
    }
  }

  Future<void> _showToc() async {
    final EbookDocument? document = _document;
    if (document == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.7,
          child: Column(
            children: <Widget>[
              const ListTile(
                title: Text(
                  '目录',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.builder(
                  itemCount: document.chapters.length,
                  itemBuilder: (BuildContext context, int index) {
                    final EbookChapter chapter = document.chapters[index];
                    return ListTile(
                      selected: index == _chapterIndex,
                      title: Text(
                        chapter.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () {
                        Navigator.pop(context);
                        unawaited(_goToChapter(index));
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showSettings() async {
    final EbookSettings? settings = await showModalBottomSheet<EbookSettings>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext context) =>
          _ReaderSettingsSheet(settings: _book.settings),
    );
    if (settings == null || !mounted) return;
    _switching = true;
    await widget.tts.stop();
    try {
      await widget.store.updateSettings(_book.id, settings);
      _book =
          widget.store.bookById(_book.id) ?? _book.copyWith(settings: settings);
      await _prepareChapter();
    } catch (error) {
      if (mounted) _toast('保存设置失败：$error');
    } finally {
      _switching = false;
    }
  }

  Future<void> _togglePlay() async {
    try {
      if (widget.tts.isPlaying) {
        await widget.tts.pause();
      } else {
        await widget.tts.play();
      }
    } catch (error) {
      if (mounted) _toast('朗读失败：$error');
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    unawaited(
      _savePosition(
        widget.tts.segments.isEmpty
            ? 0
            : widget.tts.segments[widget.tts.currentSegmentIndex].start,
      ),
    );
    widget.tts.removeListener(_onTtsChanged);
    widget.tts.onProgress = null;
    widget.tts.onFinished = null;
    widget.tts.onError = null;
    unawaited(widget.tts.stop());
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final EbookChapter? chapter = _currentChapter;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _document?.title ?? _book.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: <Widget>[
          IconButton(
            tooltip: '目录',
            onPressed: chapter == null ? null : _showToc,
            icon: const Icon(Icons.format_list_bulleted_rounded),
          ),
          PopupMenuButton<double>(
            tooltip: '字号',
            icon: const Icon(Icons.text_fields_rounded),
            initialValue: _fontSize,
            onSelected: (double value) => setState(() => _fontSize = value),
            itemBuilder: (BuildContext context) =>
                const <PopupMenuEntry<double>>[
                  PopupMenuItem<double>(value: 14, child: Text('小号 14')),
                  PopupMenuItem<double>(value: 18, child: Text('标准 18')),
                  PopupMenuItem<double>(value: 22, child: Text('大号 22')),
                  PopupMenuItem<double>(value: 26, child: Text('特大 26')),
                  PopupMenuItem<double>(value: 30, child: Text('超大 30')),
                ],
          ),
          IconButton(
            tooltip: '朗读、净化与发音设置',
            onPressed: chapter == null ? null : _showSettings,
            icon: const Icon(Icons.tune_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _ErrorView(
              message: _error!,
              onRetry: () {
                setState(() {
                  _loading = true;
                  _error = null;
                });
                unawaited(_loadBook());
              },
            )
          : chapter == null
          ? const Center(child: Text('这本书没有可读章节'))
          : Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      chapter.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ),
                Expanded(
                  child: widget.tts.segments.isEmpty
                      ? const Center(child: Text('净化后没有可显示的正文'))
                      : ListView.builder(
                          controller: _scrollController,
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                          itemCount: widget.tts.segments.length,
                          itemBuilder: (BuildContext context, int index) {
                            final TtsSegment segment =
                                widget.tts.segments[index];
                            final bool current =
                                index == widget.tts.currentSegmentIndex;
                            return Container(
                              margin: const EdgeInsets.symmetric(vertical: 2),
                              decoration: BoxDecoration(
                                color: current
                                    ? Theme.of(context)
                                          .colorScheme
                                          .primaryContainer
                                    : null,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => unawaited(
                                  widget.tts.jumpTo(
                                    index,
                                    play: widget.tts.isPlaying,
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                  child: Text(
                                    segment.text,
                                    style: TextStyle(
                                      fontSize: _fontSize,
                                      height: 1.65,
                                      color: current
                                          ? Theme.of(context)
                                                .colorScheme
                                                .onPrimaryContainer
                                          : null,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
      bottomNavigationBar: chapter == null || _error != null
          ? null
          : _PlaybackControls(
              tts: widget.tts,
              chapterIndex: _chapterIndex,
              chapterCount: _document?.chapters.length ?? 0,
              onPlayPause: _togglePlay,
              onPreviousChapter: _chapterIndex > 0
                  ? () => unawaited(_goToChapter(_chapterIndex - 1))
                  : null,
              onNextChapter:
                  _document != null &&
                      _chapterIndex + 1 < _document!.chapters.length
                  ? () => unawaited(_goToChapter(_chapterIndex + 1))
                  : null,
            ),
    );
  }
}

class _PlaybackControls extends StatelessWidget {
  const _PlaybackControls({
    required this.tts,
    required this.chapterIndex,
    required this.chapterCount,
    required this.onPlayPause,
    this.onPreviousChapter,
    this.onNextChapter,
  });

  final TtsService tts;
  final int chapterIndex;
  final int chapterCount;
  final VoidCallback onPlayPause;
  final VoidCallback? onPreviousChapter;
  final VoidCallback? onNextChapter;

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              LinearProgressIndicator(value: tts.progress),
              const SizedBox(height: 4),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  IconButton(
                    tooltip: '上一章',
                    onPressed: onPreviousChapter,
                    icon: const Icon(Icons.skip_previous_rounded),
                  ),
                  IconButton(
                    tooltip: tts.isPlaying ? '暂停' : '播放',
                    iconSize: 32,
                    onPressed: tts.hasText ? onPlayPause : null,
                    icon: Icon(
                      tts.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                    ),
                  ),
                  IconButton(
                    tooltip: '停止',
                    onPressed: tts.hasText ? () => unawaited(tts.stop()) : null,
                    icon: const Icon(Icons.stop_rounded),
                  ),
                  IconButton(
                    tooltip: '下一段',
                    onPressed: tts.hasText ? () => unawaited(tts.next()) : null,
                    icon: const Icon(Icons.fast_forward_rounded),
                  ),
                  IconButton(
                    tooltip: '下一章',
                    onPressed: onNextChapter,
                    icon: const Icon(Icons.skip_next_rounded),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      '${(tts.progress * 100).round()}% · 第 ${chapterIndex + 1}/$chapterCount 章',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReaderSettingsSheet extends StatefulWidget {
  const _ReaderSettingsSheet({required this.settings});

  final EbookSettings settings;

  @override
  State<_ReaderSettingsSheet> createState() => _ReaderSettingsSheetState();
}

class _ReaderSettingsSheetState extends State<_ReaderSettingsSheet> {
  late double _rate = widget.settings.speechRate;
  late final TextEditingController _voiceName = TextEditingController(
    text: widget.settings.voiceName,
  );
  late final TextEditingController _voiceLocale = TextEditingController(
    text: widget.settings.voiceLocale,
  );
  late final TextEditingController _cleanup = TextEditingController(
    text: widget.settings.cleanupPatterns.join('\n'),
  );
  late final TextEditingController _pronunciation = TextEditingController(
    text: widget.settings.pronunciationReplacements.entries
        .map((MapEntry<String, String> entry) => '${entry.key}=>${entry.value}')
        .join('\n'),
  );
  String? _error;

  @override
  void dispose() {
    _voiceName.dispose();
    _voiceLocale.dispose();
    _cleanup.dispose();
    _pronunciation.dispose();
    super.dispose();
  }

  void _save() {
    try {
      final List<String> cleanup = _cleanup.text
          .split('\n')
          .map((String line) => line.trim())
          .where((String line) => line.isNotEmpty)
          .toList();
      EbookTextProcessor.validateCleanupRules(cleanup);
      final Map<String, String> replacements = <String, String>{};
      for (final String line in _pronunciation.text.split('\n')) {
        if (line.trim().isEmpty) continue;
        final int separator = line.indexOf('=>');
        if (separator <= 0) {
          throw FormatException('发音替换“$line”应写成 原文=>读法');
        }
        replacements[line.substring(0, separator)] = line.substring(
          separator + 2,
        );
      }
      Navigator.pop(
        context,
        EbookSettings(
          speechRate: _rate,
          voiceName: _voiceName.text.trim().isEmpty
              ? null
              : _voiceName.text.trim(),
          voiceLocale: _voiceLocale.text.trim().isEmpty
              ? null
              : _voiceLocale.text.trim(),
          cleanupPatterns: cleanup,
          pronunciationReplacements: replacements,
          chapterPattern: widget.settings.chapterPattern,
          encoding: widget.settings.encoding,
        ),
      );
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text('朗读与文本设置', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              Text('语速 ${_rate.toStringAsFixed(2)}'),
              Slider(
                value: _rate,
                min: 0.1,
                max: 2,
                divisions: 19,
                onChanged: (double value) => setState(() => _rate = value),
              ),
              TextField(
                controller: _voiceName,
                decoration: const InputDecoration(
                  labelText: '声音名称（可选）',
                  hintText: '系统 TTS 声音标识',
                ),
              ),
              TextField(
                controller: _voiceLocale,
                decoration: const InputDecoration(
                  labelText: '声音语言（可选）',
                  hintText: '例如 zh-CN',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _cleanup,
                minLines: 3,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: '净化正则（每行一条）',
                  hintText: r'例如：^\s*广告.*$',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _pronunciation,
                minLines: 3,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: '发音替换（每行 原文=>读法）',
                  hintText: '张三=>章三',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.save_rounded),
                label: const Text('保存并应用'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) =>
          SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: math.max(0.0, constraints.maxHeight - 48),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  const Icon(Icons.error_outline_rounded, size: 48),
                  const SizedBox(height: 12),
                  Text(message, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: onRetry, child: const Text('重试')),
                ],
              ),
            ),
          ),
    );
  }
}
