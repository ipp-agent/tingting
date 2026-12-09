import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../models.dart';

class PlayerService extends ChangeNotifier {
  PlayerService() {
    _positionSub = _player.positionStream.listen((Duration value) {
      if (_previewMode) return;
      _position = value;
      notifyListeners();
    });
    _durationSub = _player.durationStream.listen((Duration? value) {
      if (_previewMode) return;
      _duration = value ?? Duration.zero;
      notifyListeners();
    });
    _stateSub = _player.playerStateStream.listen((PlayerState state) {
      if (_previewMode) return;
      _isPlaying = state.playing;
      if (state.processingState == ProcessingState.completed) {
        _isPlaying = false;
      }
      notifyListeners();
    });
  }

  final AudioPlayer _player = AudioPlayer();
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;
  StreamSubscription<PlayerState>? _stateSub;

  Book? _book;
  Chapter? _chapter;
  Playable? _playable;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _isPlaying = false;
  double _speed = 1.0;
  String? _error;
  Timer? _sleepTimer;
  DateTime? _sleepEndsAt;
  bool _previewMode = false;

  Book? get book => _book;
  Chapter? get chapter => _chapter;
  Playable? get playable => _playable;
  Duration get position => _position;
  Duration get duration => _duration;
  bool get isPlaying => _isPlaying;
  double get speed => _speed;
  String? get error => _error;
  bool get isExternal => _playable?.kind == PlayableKind.external;

  Future<bool> play(
    Book book,
    Chapter chapter,
    Playable playable, {
    Duration startAt = Duration.zero,
  }) async {
    await _player.stop();
    _book = book;
    _chapter = chapter;
    _playable = playable;
    _position = startAt;
    _duration = Duration.zero;
    _error = null;

    if (playable.kind == PlayableKind.external) {
      _isPlaying = false;
      notifyListeners();
      return false;
    }

    try {
      await _player.setUrl(
        playable.url,
        headers: playable.headers.isEmpty ? null : playable.headers,
      );
      await _player.setSpeed(_speed);
      if (startAt > Duration.zero) {
        await _player.seek(startAt);
      }
      await _player.play();
      return true;
    } catch (error) {
      _error = error.toString();
      _isPlaying = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> playPause() async {
    if (_playable == null || _playable!.kind == PlayableKind.external) return;
    if (_isPlaying) {
      await _player.pause();
    } else {
      await _player.play();
    }
  }

  Future<void> seek(Duration position) async {
    if (_playable == null || _playable!.kind == PlayableKind.external) return;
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
  }) {
    _previewMode = true;
    _book = book;
    _chapter = chapter;
    _playable = const Playable(kind: PlayableKind.audio, url: '');
    _position = position;
    _duration = duration;
    _isPlaying = playing;
    _error = null;
    notifyListeners();
  }

  Future<void> stop() async {
    await _player.stop();
    _isPlaying = false;
    _position = Duration.zero;
    notifyListeners();
  }

  Future<void> setSpeed(double value) async {
    _speed = value;
    await _player.setSpeed(value);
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
      if (remaining % 10 == 0) notifyListeners();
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
    final end = _sleepEndsAt;
    if (end == null) return '';
    final seconds = end.difference(DateTime.now()).inSeconds;
    if (seconds <= 0) return '即将停止';
    return '${seconds ~/ 60}分${seconds % 60}秒';
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _durationSub?.cancel();
    _stateSub?.cancel();
    _sleepTimer?.cancel();
    _player.dispose();
    super.dispose();
  }
}
