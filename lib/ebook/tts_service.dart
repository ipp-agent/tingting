import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

class TtsSegment {
  const TtsSegment({
    required this.text,
    required this.start,
    required this.end,
  });

  final String text;
  final int start;
  final int end;
}

class TtsPlaybackProgress {
  const TtsPlaybackProgress({
    required this.segmentIndex,
    required this.totalSegments,
    required this.characterOffset,
  });

  final int segmentIndex;
  final int totalSegments;
  final int characterOffset;
}

abstract interface class EbookTtsEngine {
  void setCompletionHandler(void Function() handler);
  void setErrorHandler(void Function(String message) handler);
  Future<void> prepare();
  Future<void> speak(String text);
  Future<void> pause();
  Future<void> stop();
  Future<void> setSpeechRate(double rate);
  Future<void> setVoice(String? name, String? locale);
}

class FlutterTtsEngine implements EbookTtsEngine {
  final FlutterTts _tts = FlutterTts();

  @override
  void setCompletionHandler(void Function() handler) =>
      _tts.setCompletionHandler(handler);

  @override
  void setErrorHandler(void Function(String message) handler) =>
      _tts.setErrorHandler((dynamic message) => handler('$message'));

  @override
  Future<void> prepare() => _tts.awaitSpeakCompletion(true);

  @override
  Future<void> speak(String text) async => _tts.speak(text);

  @override
  Future<void> pause() async => _tts.pause();

  @override
  Future<void> stop() async => _tts.stop();

  @override
  Future<void> setSpeechRate(double rate) async => _tts.setSpeechRate(rate);

  @override
  Future<void> setVoice(String? name, String? locale) async {
    if ((name == null || name.isEmpty) && (locale == null || locale.isEmpty)) {
      return;
    }
    await _tts.setVoice(<String, String>{
      if (name != null && name.isNotEmpty) 'name': name,
      if (locale != null && locale.isNotEmpty) 'locale': locale,
    });
  }
}

class TtsService extends ChangeNotifier {
  TtsService({EbookTtsEngine? engine})
    : _engine = engine ?? FlutterTtsEngine() {
    _engine.setCompletionHandler(_handleCompletion);
    _engine.setErrorHandler(_handleError);
  }

  final EbookTtsEngine _engine;
  List<TtsSegment> _segments = const <TtsSegment>[];
  int _index = 0;
  bool _playing = false;
  bool _paused = false;
  bool _finished = false;
  bool _prepared = false;
  int _generation = 0;
  String Function(String text)? _speechTransform;

  void Function(TtsPlaybackProgress progress)? onProgress;
  VoidCallback? onFinished;
  void Function(String message)? onError;

  List<TtsSegment> get segments => _segments;
  int get currentSegmentIndex => _index;
  bool get isPlaying => _playing;
  bool get isPaused => _paused;
  bool get hasText => _segments.isNotEmpty;
  double get progress => _segments.isEmpty
      ? 0
      : ((_index + (_finished ? 1 : 0)) / _segments.length).clamp(0.0, 1.0);

  Future<void> loadText(
    String text, {
    int initialSegment = 0,
    int characterOffset = 0,
    String Function(String text)? speechTransform,
  }) async {
    if (text.length > 20 * 1024 * 1024) {
      throw ArgumentError.value(text.length, 'text', '朗读文本过大');
    }
    await stop();
    _speechTransform = speechTransform;
    _segments = segmentText(text);
    _finished = false;
    _index = initialSegment.clamp(0, math.max(0, _segments.length - 1));
    if (characterOffset > 0 && characterOffset < text.length) {
      for (int index = 0; index < _segments.length; index += 1) {
        if (characterOffset >= _segments[index].start &&
            characterOffset < _segments[index].end) {
          _index = index;
          break;
        }
      }
    }
    if (characterOffset >= text.length && text.isNotEmpty) _index = 0;
    _notifyProgress();
    notifyListeners();
  }

  Future<void> configure({
    double? speechRate,
    String? voiceName,
    String? voiceLocale,
  }) async {
    if (speechRate != null) {
      if (!speechRate.isFinite || speechRate < 0.1 || speechRate > 2.0) {
        throw ArgumentError.value(
          speechRate,
          'speechRate',
          '语速必须在 0.1 到 2.0 之间',
        );
      }
      await _engine.setSpeechRate(speechRate);
    }
    await _engine.setVoice(voiceName, voiceLocale);
  }

  Future<void> play() async {
    if (_segments.isEmpty || _playing) return;
    if (_finished) {
      _index = 0;
      _finished = false;
    }
    await _speakCurrent();
  }

  Future<void> pause() async {
    if (!_playing) return;
    _playing = false;
    _paused = true;
    _generation += 1;
    notifyListeners();
    await _engine.pause();
  }

  Future<void> stop() async {
    final bool shouldStop = _playing || _paused || _prepared;
    _playing = false;
    _paused = false;
    _generation += 1;
    notifyListeners();
    if (shouldStop) await _engine.stop();
  }

  Future<void> jumpTo(int index, {bool? play}) async {
    if (index < 0 || index >= _segments.length) return;
    final bool resume = play ?? _playing;
    await stop();
    _index = index;
    _finished = false;
    _notifyProgress();
    notifyListeners();
    if (resume) await _speakCurrent();
  }

  Future<void> next() async {
    if (_index + 1 >= _segments.length) {
      await stop();
      return;
    }
    await jumpTo(_index + 1);
  }

  Future<void> _speakCurrent() async {
    if (_segments.isEmpty) return;
    if (!_prepared) {
      await _engine.prepare();
      _prepared = true;
    }
    final int generation = ++_generation;
    _playing = true;
    _paused = false;
    _finished = false;
    _notifyProgress();
    notifyListeners();
    final TtsSegment segment = _segments[_index];
    final String spoken = (_speechTransform?.call(segment.text) ?? segment.text)
        .trim();
    if (spoken.isEmpty) {
      scheduleMicrotask(_handleCompletion);
      return;
    }
    try {
      await _engine.speak(spoken);
    } catch (error) {
      if (generation == _generation) _handleError('$error');
    }
  }

  void _handleCompletion() {
    if (!_playing) return;
    if (_index + 1 < _segments.length) {
      _index += 1;
      _notifyProgress();
      unawaited(_speakCurrent());
      return;
    }
    _playing = false;
    _paused = false;
    _finished = true;
    _generation += 1;
    _notifyProgress(offset: _segments.isEmpty ? 0 : _segments.last.end);
    notifyListeners();
    onFinished?.call();
  }

  void _handleError(String message) {
    _playing = false;
    _paused = false;
    _generation += 1;
    notifyListeners();
    onError?.call(message);
  }

  void _notifyProgress({int? offset}) {
    onProgress?.call(
      TtsPlaybackProgress(
        segmentIndex: _index,
        totalSegments: _segments.length,
        characterOffset:
            offset ?? (_segments.isEmpty ? 0 : _segments[_index].start),
      ),
    );
  }

  static List<TtsSegment> segmentText(String text, {int maxLength = 3000}) {
    if (maxLength < 32) {
      throw ArgumentError.value(maxLength, 'maxLength', '分段长度不能小于 32');
    }
    if (text.isEmpty) return const <TtsSegment>[];
    final List<TtsSegment> result = <TtsSegment>[];
    int start = 0;
    while (start < text.length) {
      int end = math.min(start + maxLength, text.length);
      if (end < text.length) {
        final int minimum = start + maxLength ~/ 2;
        end = _lastBreak(text, start, end, minimum, '。！？!?；;\n');
        if (end < 0) {
          end = _lastBreak(
            text,
            start,
            math.min(start + maxLength, text.length),
            minimum,
            '，,、：: \t',
          );
        }
        if (end < 0) end = start + maxLength;
      }
      final String value = text.substring(start, end);
      if (value.trim().isNotEmpty) {
        result.add(TtsSegment(text: value, start: start, end: end));
      }
      start = end;
      if (result.length > 100000) {
        throw ArgumentError.value(text.length, 'text', '朗读分段过多');
      }
    }
    return List<TtsSegment>.unmodifiable(result);
  }

  static int _lastBreak(
    String text,
    int start,
    int end,
    int minimum,
    String punctuation,
  ) {
    for (int index = end - 1; index >= minimum; index -= 1) {
      if (punctuation.contains(text[index])) return index + 1;
    }
    return -1;
  }

  @override
  void dispose() {
    // 释放阶段任何平台异常都不应逃逸到 Zone：测试环境没有 TTS 插件，
    // 真实设备也可能在退出时已断开引擎，因此这里只尽力停止。
    unawaited(_engine.stop().catchError((Object _) {}));
    super.dispose();
  }
}
