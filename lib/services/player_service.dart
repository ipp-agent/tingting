import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import '../models.dart';

/// 封装 just_audio 的播放状态。
///
/// 与界面交互的三点约定：
/// 1. 位置/状态通知做了节流（约 4Hz），避免高德纳式的整树重建；
/// 2. 每个音频源都带 [MediaItem] 标签，配合 `just_audio_background` 在
///    通知栏 / 锁屏显示标题与封面，并在退到后台后继续播放；
/// 3. 单曲播完会回调 [onCompleted]，由 AppController 决定是否自动下一集。
class PlayerService extends ChangeNotifier {
  PlayerService({double initialSpeed = 1.0, this.onCompleted})
    : _speed = initialSpeed {
    _positionSub = _player.positionStream.listen((Duration value) {
      if (_previewMode) return;
      _position = value;
      _notifyThrottled();
    });
    _durationSub = _player.durationStream.listen((Duration? value) {
      if (_previewMode) return;
      _duration = value ?? Duration.zero;
      _notifyThrottled();
    });
    _stateSub = _player.playerStateStream.listen(_handlePlayerState);
  }

  final AudioPlayer _player = AudioPlayer();
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;
  StreamSubscription<PlayerState>? _stateSub;

  /// 单曲自然播放结束时的回调（用于自动连播）。
  VoidCallback? onCompleted;

  Book? _book;
  Chapter? _chapter;
  Playable? _playable;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _isPlaying = false;
  bool _isBuffering = false;
  bool _completedHandled = false;
  double _speed;
  String? _error;
  Timer? _sleepTimer;
  DateTime? _sleepEndsAt;
  bool _previewMode = false;

  DateTime _lastNotifyAt = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _notifyTimer;

  Book? get book => _book;
  Chapter? get chapter => _chapter;
  Playable? get playable => _playable;
  Duration get position => _position;
  Duration get duration => _duration;
  bool get isPlaying => _isPlaying;
  bool get isBuffering => _isBuffering;
  double get speed => _speed;
  String? get error => _error;
  bool get isExternal => _playable?.kind == PlayableKind.external;

  /// 直播流：没有总时长、不能 seek，进度也不该写进历史。
  bool get isLive => _playable?.live ?? false;
  Duration? get sleepRemaining {
    final end = _sleepEndsAt;
    if (end == null) return null;
    final remaining = end.difference(DateTime.now());
    return remaining.isNegative ? Duration.zero : remaining;
  }

  Future<bool> play(
    Book book,
    Chapter chapter,
    Playable playable, {
    Duration startAt = Duration.zero,
  }) async {
    // 切集时先落盘上一集进度，避免退出应用丢掉最后几秒。
    _onCompletedCleanup();
    await _player.stop();
    _book = book;
    _chapter = chapter;
    _playable = playable;
    _position = startAt;
    _duration = chapter.duration ?? Duration.zero;
    _error = null;
    _isBuffering = false;
    _completedHandled = false;

    if (playable.kind == PlayableKind.external) {
      _isPlaying = false;
      notifyListeners();
      return false;
    }

    try {
      await _player.setAudioSource(
        AudioSource.uri(
          Uri.parse(playable.url),
          headers: playable.headers.isEmpty ? null : playable.headers,
          tag: _mediaItem(book, chapter),
        ),
      );
      await _player.setSpeed(_speed);
      if (!playable.live && startAt > Duration.zero) {
        await _player.seek(startAt);
      }
      await _player.play();
      return true;
    } catch (error) {
      _error = _describeError(error);
      _isPlaying = false;
      _isBuffering = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> playPause() async {
    if (_playable == null || _playable!.kind == PlayableKind.external) return;
    if (_isPlaying) {
      await _player.pause();
    } else {
      if (_completedHandled && _position > Duration.zero) {
        // 播完后再次点击播放：从头开始，而不是停在结尾。
        await _player.seek(Duration.zero);
        _completedHandled = false;
      }
      await _player.play();
    }
  }

  Future<void> pause() async {
    if (_playable == null || _playable!.kind == PlayableKind.external) return;
    await _player.pause();
  }

  Future<void> seek(Duration position) async {
    if (_playable == null || _playable!.kind == PlayableKind.external) return;
    _completedHandled = false;
    await _player.seek(position);
    _position = position;
    notifyListeners();
  }

  /// 设计预览用：把界面状态摆到一个真实播放中的样子，不接触音频引擎。
  /// 演示入口（`lib/demo/main.dart`）与界面截图都走这里。
  void loadPreviewState({
    required Book book,
    required Chapter chapter,
    Duration position = Duration.zero,
    Duration duration = Duration.zero,
    bool playing = false,
    bool live = false,
  }) {
    _previewMode = true;
    _book = book;
    _chapter = chapter;
    _playable = Playable(kind: PlayableKind.audio, url: '', live: live);
    _position = position;
    _duration = duration;
    _isPlaying = playing;
    _isBuffering = false;
    _error = null;
    notifyListeners();
  }

  Future<void> stop() async {
    _onCompletedCleanup();
    await _player.stop();
    _isPlaying = false;
    _isBuffering = false;
    _position = Duration.zero;
    notifyListeners();
  }

  /// 只更新界面和下次播放使用的倍速；没有音源时不碰音频引擎。
  Future<void> setSpeed(double value) async {
    // 0.5x–3.0x，超出范围的自定义值直接夹住。
    _speed = value.clamp(0.5, 3.0);
    if (!_previewMode &&
        _playable != null &&
        _playable!.kind != PlayableKind.external) {
      try {
        await _player.setSpeed(value);
      } catch (_) {
        // 引擎尚未准备好时忽略，下一次 play 会用 _speed 重新设置。
      }
    }
    notifyListeners();
  }

  void setSleepTimer(int minutes) {
    _sleepTimer?.cancel();
    if (minutes <= 0) {
      cancelSleepTimer();
      return;
    }
    final end = DateTime.now().add(Duration(minutes: minutes));
    _sleepEndsAt = end;
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (Timer timer) {
      final remaining = end.difference(DateTime.now()).inSeconds;
      if (remaining <= 0) {
        _player.pause();
        cancelSleepTimer();
        return;
      }
      notifyListeners();
    });
    notifyListeners();
  }

  void cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepEndsAt = null;
    notifyListeners();
  }

  String get sleepRemainingText {
    final Duration? remaining = sleepRemaining;
    if (remaining == null) return '';
    final int seconds = remaining.inSeconds;
    if (seconds <= 0) return '即将停止';
    return '${seconds ~/ 60}分${seconds % 60}秒';
  }

  /// 让界面展示一条错误（例如自动连播失败时的提示）。
  void reportError(String message) {
    _error = message;
    notifyListeners();
  }

  void _handlePlayerState(PlayerState state) {
    if (_previewMode) return;
    _isPlaying = state.playing;
    _isBuffering =
        state.processingState == ProcessingState.loading ||
        state.processingState == ProcessingState.buffering;
    final bool completed = state.processingState == ProcessingState.completed;
    if (completed) {
      _isPlaying = false;
      _isBuffering = false;
      if (!_completedHandled) {
        _completedHandled = true;
        notifyListeners();
        // 放到微任务里，避免在 just_audio 的回调栈里同步发起新的播放。
        scheduleMicrotask(() {
          onCompleted?.call();
        });
        return;
      }
    }
    notifyListeners();
  }

  void _notifyThrottled() {
    final DateTime now = DateTime.now();
    if (now.difference(_lastNotifyAt) >= const Duration(milliseconds: 250)) {
      _lastNotifyAt = now;
      notifyListeners();
      return;
    }
    if (_notifyTimer != null) return;
    _notifyTimer = Timer(const Duration(milliseconds: 250), () {
      _notifyTimer = null;
      if (_previewMode || isDisposed) return;
      _lastNotifyAt = DateTime.now();
      notifyListeners();
    });
  }

  bool isDisposed = false;

  void _onCompletedCleanup() {
    _completedHandled = false;
  }

  MediaItem _mediaItem(Book book, Chapter chapter) => MediaItem(
    id: '${book.id}:${chapter.id}',
    album: book.title,
    title: chapter.title,
    artist: book.author.isEmpty ? book.title : book.author,
    artUri: _artUri(book.coverUrl),
    duration: chapter.duration,
  );

  Uri? _artUri(String coverUrl) {
    if (coverUrl.isEmpty) return null;
    final Uri? uri = Uri.tryParse(coverUrl);
    if (uri == null || !uri.hasScheme) return null;
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    return uri;
  }

  String _describeError(Object error) {
    final String text = error.toString();
    if (text.contains('SocketException') ||
        text.contains('Connection closed') ||
        text.contains('Failed host lookup')) {
      return '网络连接失败，请检查网络后重试';
    }
    if (text.contains('404')) return '音频地址不存在（404），可能已下架';
    return text;
  }

  @override
  void dispose() {
    isDisposed = true;
    _positionSub?.cancel();
    _durationSub?.cancel();
    _stateSub?.cancel();
    _sleepTimer?.cancel();
    _notifyTimer?.cancel();
    _player.dispose();
    super.dispose();
  }
}
