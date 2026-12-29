import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import '../models.dart';

enum SleepTimerMode { off, minutes, chapterEnd, chapterCount }

enum AudioEffectStatus { unsupported, idle, applying, active, unavailable }

class AudioEffectPreset {
  const AudioEffectPreset({
    required this.id,
    required this.label,
    required this.gainsDb,
    required this.loudnessGainDb,
  });

  final String id;
  final String label;

  /// 对应 [referenceFrequenciesHz] 的增益，不是设备固定频段数量。
  final List<double> gainsDb;
  final double loudnessGainDb;

  static const List<double> referenceFrequenciesHz = <double>[
    60,
    230,
    910,
    3600,
    14000,
  ];
  static const AudioEffectPreset standard = AudioEffectPreset(
    id: 'standard',
    label: '标准',
    gainsDb: <double>[0, 0, 0, 0, 0],
    loudnessGainDb: 0,
  );
  static const AudioEffectPreset voice = AudioEffectPreset(
    id: 'voice',
    label: '人声',
    gainsDb: <double>[-3, -1, 3.5, 2, -1],
    loudnessGainDb: 0.5,
  );
  static const AudioEffectPreset bass = AudioEffectPreset(
    id: 'bass',
    label: '低音',
    gainsDb: <double>[5, 3, 0, -1, -1],
    loudnessGainDb: 0,
  );
  static const AudioEffectPreset treble = AudioEffectPreset(
    id: 'treble',
    label: '高音',
    gainsDb: <double>[-1, 0, 1, 3, 4],
    loudnessGainDb: 0,
  );
  static const AudioEffectPreset night = AudioEffectPreset(
    id: 'night',
    label: '夜间',
    gainsDb: <double>[-3, -1, 1, 0, -2],
    loudnessGainDb: 1.5,
  );
  static const List<AudioEffectPreset> values = <AudioEffectPreset>[
    standard,
    voice,
    bass,
    treble,
    night,
  ];

  bool get usesEqualizer => gainsDb.any((double gain) => gain != 0);
  bool get usesLoudnessEnhancer => loudnessGainDb != 0;
}

AudioEffectPreset audioEffectPresetFor(String? id) {
  for (final AudioEffectPreset preset in AudioEffectPreset.values) {
    if (preset.id == id) return preset;
  }
  return AudioEffectPreset.standard;
}

/// 在对数频率轴上线性插值，适配不同设备报告的实际中心频率。
double audioEffectGainAt(AudioEffectPreset preset, double frequencyHz) {
  final List<double> frequencies = AudioEffectPreset.referenceFrequenciesHz;
  if (frequencyHz <= frequencies.first) return preset.gainsDb.first;
  if (frequencyHz >= frequencies.last) return preset.gainsDb.last;
  for (int index = 1; index < frequencies.length; index++) {
    final double upper = frequencies[index];
    if (frequencyHz > upper) continue;
    final double lower = frequencies[index - 1];
    final double fraction =
        (math.log(frequencyHz) - math.log(lower)) /
        (math.log(upper) - math.log(lower));
    return preset.gainsDb[index - 1] +
        (preset.gainsDb[index] - preset.gainsDb[index - 1]) * fraction;
  }
  return preset.gainsDb.last;
}

class NotificationSemantics {
  const NotificationSemantics({
    required this.layout,
    required this.seekEnabled,
    required this.seekStepSeconds,
    required this.previousAction,
    required this.nextAction,
    required this.previousEnabled,
    required this.nextEnabled,
    required this.previousChapterEnabled,
    required this.nextChapterEnabled,
  });

  final String layout;
  final bool seekEnabled;
  final int seekStepSeconds;
  final String previousAction;
  final String nextAction;
  final bool previousEnabled;
  final bool nextEnabled;
  final bool previousChapterEnabled;
  final bool nextChapterEnabled;

  Map<String, dynamic> toExtras() => <String, dynamic>{
    'notificationLayout': layout,
    'notificationSeekEnabled': seekEnabled,
    'notificationSeekStepSeconds': seekStepSeconds,
    'notificationPreviousAction': previousAction,
    'notificationNextAction': nextAction,
    'notificationPreviousEnabled': previousEnabled,
    'notificationNextEnabled': nextEnabled,
    'notificationPreviousChapterEnabled': previousChapterEnabled,
    'notificationNextChapterEnabled': nextChapterEnabled,
  };
}

NotificationSemantics notificationSemanticsFor({
  required String layout,
  required bool live,
  required bool hasPreviousChapter,
  required bool hasNextChapter,
  required int seekStepSeconds,
}) {
  const Set<String> supported = <String>{'default', 'audiobook', 'chapter'};
  final String normalized = supported.contains(layout) ? layout : 'default';
  final bool audiobook = normalized == 'audiobook' && !live;
  return NotificationSemantics(
    layout: normalized,
    seekEnabled: !live,
    seekStepSeconds: seekStepSeconds.clamp(5, 120),
    previousAction: audiobook ? 'rewind' : 'previousChapter',
    nextAction: audiobook ? 'fastForward' : 'nextChapter',
    previousEnabled: !live && (audiobook || hasPreviousChapter),
    nextEnabled: !live && (audiobook || hasNextChapter),
    previousChapterEnabled: !live && hasPreviousChapter,
    nextChapterEnabled: !live && hasNextChapter,
  );
}

/// 封装 just_audio 的播放状态。
///
/// 与界面交互的三点约定：
/// 1. 位置/状态通知做了节流（约 4Hz），避免高德纳式的整树重建；
/// 2. 每个音频源都带 [MediaItem] 标签，配合 `just_audio_background` 在
///    通知栏 / 锁屏显示标题与封面，并在退到后台后继续播放；
/// 3. 单曲播完会回调 [onCompleted]，由 AppController 决定是否自动下一集。
class PlayerService extends ChangeNotifier {
  PlayerService({
    double initialSpeed = 1.0,
    String initialAudioEffect = 'standard',
    String initialNotificationLayout = 'default',
    int initialNotificationSeekStepSeconds = 10,
    this.onCompleted,
  }) : _speed = initialSpeed.clamp(0.5, 3.0),
       _audioEffectId = audioEffectPresetFor(initialAudioEffect).id,
       _notificationLayout =
           const <String>{
             'default',
             'audiobook',
             'chapter',
           }.contains(initialNotificationLayout)
           ? initialNotificationLayout
           : 'default',
       _notificationSeekStepSeconds = initialNotificationSeekStepSeconds.clamp(
         5,
         120,
       ) {
    _positionSub = _player.positionStream.listen((Duration value) {
      if (_previewMode) return;
      _position = value;
      _handlePlaybackBoundaries();
      _notifyThrottled();
    });
    _durationSub = _player.durationStream.listen((Duration? value) {
      if (_previewMode) return;
      _duration = value ?? Duration.zero;
      _handlePlaybackBoundaries();
      _notifyThrottled();
    });
    _stateSub = _player.playerStateStream.listen(_handlePlayerState);
  }

  final AndroidEqualizer _equalizer = AndroidEqualizer();
  final AndroidLoudnessEnhancer _loudnessEnhancer = AndroidLoudnessEnhancer();
  final bool _audioEffectsSupported =
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  late final AudioPlayer _player = AudioPlayer(
    audioPipeline: AudioPipeline(
      androidAudioEffects: _audioEffectsSupported
          ? <AndroidAudioEffect>[_loudnessEnhancer, _equalizer]
          : const <AndroidAudioEffect>[],
    ),
  );
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;
  StreamSubscription<PlayerState>? _stateSub;

  /// 单曲自然播放结束或进入片尾时的回调（用于自动连播）。
  VoidCallback? onCompleted;

  Book? _book;
  Chapter? _chapter;
  Playable? _playable;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _isPlaying = false;
  bool _isBuffering = false;
  bool _completedHandled = false;
  int _playbackId = 0;
  double _speed;
  double _volume = 1.0;
  bool _skipSilenceEnabled = false;
  int _skipIntroSeconds = 0;
  int _skipOutroSeconds = 0;
  String? _error;
  Timer? _sleepTimer;
  DateTime? _sleepEndsAt;
  SleepTimerMode _sleepMode = SleepTimerMode.off;
  int _sleepChaptersRemaining = 0;
  bool _sleepStopping = false;
  bool _sleepFading = false;
  bool _previewMode = false;
  String _audioEffectId;
  AudioEffectStatus _audioEffectStatus = AudioEffectStatus.idle;
  String _notificationLayout;
  int _notificationSeekStepSeconds;
  bool _audioSourceReady = false;
  int _audioEffectRevision = 0;
  bool _lockScreenCover = true;
  bool _sleepStopService = true;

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
  double get volume => _volume;
  bool get skipSilenceEnabled => _skipSilenceEnabled;
  int get skipIntroSeconds => _skipIntroSeconds;
  int get skipOutroSeconds => _skipOutroSeconds;
  String? get error => _error;
  bool get isExternal => _playable?.kind == PlayableKind.external;
  SleepTimerMode get sleepMode => _sleepMode;
  int get sleepChaptersRemaining => _sleepChaptersRemaining;
  String get audioEffect => _audioEffectId;
  AudioEffectPreset get audioEffectPreset =>
      audioEffectPresetFor(_audioEffectId);
  bool get audioEffectsSupported => _audioEffectsSupported;
  AudioEffectStatus get audioEffectStatus => _audioEffectsSupported
      ? _audioEffectStatus
      : AudioEffectStatus.unsupported;
  String get notificationLayout => _notificationLayout;

  String get audioEffectStatusText {
    if (isExternal) return '外部页面播放不经过应用音效，当前选择会保留';
    if (!_audioEffectsSupported) {
      return '当前平台不支持 Android 音效，已使用原声；选择会保留到 Android 设备';
    }
    final String label = audioEffectPreset.label;
    switch (_audioEffectStatus) {
      case AudioEffectStatus.unsupported:
        return '当前平台不支持音效，已使用原声';
      case AudioEffectStatus.idle:
        return '$label · 将在播放时应用';
      case AudioEffectStatus.applying:
        return '$label · 正在应用';
      case AudioEffectStatus.active:
        return audioEffectPreset.usesEqualizer ||
                audioEffectPreset.usesLoudnessEnhancer
            ? '$label · 已应用'
            : '标准 · 原声';
      case AudioEffectStatus.unavailable:
        return '$label 不可用，已安全回退原声，不影响播放';
    }
  }

  NotificationSemantics get notificationSemantics {
    final int index = _chapterIndex;
    return notificationSemanticsFor(
      layout: _notificationLayout,
      live: isLive,
      hasPreviousChapter: index > 0,
      hasNextChapter: index >= 0 && index < (_book?.chapters.length ?? 0) - 1,
      seekStepSeconds: _notificationSeekStepSeconds,
    );
  }

  MediaItem? get currentMediaItem {
    final Book? currentBook = _book;
    final Chapter? currentChapter = _chapter;
    if (currentBook == null || currentChapter == null) return null;
    return _mediaItem(currentBook, currentChapter);
  }

  int get _chapterIndex {
    final Book? currentBook = _book;
    final Chapter? currentChapter = _chapter;
    if (currentBook == null || currentChapter == null) return -1;
    return currentBook.chapters.indexWhere(
      (Chapter item) => item.id == currentChapter.id,
    );
  }

  /// 直播流：没有总时长、不能 seek，进度也不该写进历史。
  bool get isLive => _playable?.live ?? false;
  Duration? get sleepRemaining {
    if (_sleepMode != SleepTimerMode.minutes) return null;
    final DateTime? end = _sleepEndsAt;
    if (end == null) return null;
    final Duration remaining = end.difference(DateTime.now());
    return remaining.isNegative ? Duration.zero : remaining;
  }

  Future<bool> play(
    Book book,
    Chapter chapter,
    Playable playable, {
    Duration startAt = Duration.zero,
    double? speed,
    double? volume,
    bool? skipSilenceEnabled,
    int? skipIntroSeconds,
    int? skipOutroSeconds,
    String? audioEffect,
    String? notificationLayout,
    int? notificationSeekStepSeconds,
    Future<AudioSource> Function(Object? tag)? audioSourceBuilder,
  }) async {
    // 切集时先落盘上一集进度，避免退出应用丢掉最后几秒。
    _onCompletedCleanup();
    _previewMode = false;
    if (speed != null) _speed = speed.clamp(0.5, 3.0);
    if (volume != null) _volume = volume.clamp(0.0, 5.0);
    if (skipSilenceEnabled != null) {
      _skipSilenceEnabled = skipSilenceEnabled;
    }
    if (skipIntroSeconds != null) {
      _skipIntroSeconds = skipIntroSeconds < 0 ? 0 : skipIntroSeconds;
    }
    if (skipOutroSeconds != null) {
      _skipOutroSeconds = skipOutroSeconds < 0 ? 0 : skipOutroSeconds;
    }
    if (audioEffect != null) {
      _audioEffectId = audioEffectPresetFor(audioEffect).id;
      _audioEffectRevision += 1;
    }
    if (notificationLayout != null) {
      _notificationLayout =
          const <String>{
            'default',
            'audiobook',
            'chapter',
          }.contains(notificationLayout)
          ? notificationLayout
          : 'default';
    }
    if (notificationSeekStepSeconds != null) {
      _notificationSeekStepSeconds = notificationSeekStepSeconds.clamp(5, 120);
    }
    _sleepFading = false;
    _audioSourceReady = false;
    await _player.stop();
    _book = book;
    _chapter = chapter;
    _playable = playable;
    _duration = chapter.duration ?? Duration.zero;
    _position = _initialPosition(startAt);
    _error = null;
    _isBuffering = false;
    _completedHandled = false;

    if (playable.kind == PlayableKind.external) {
      _isPlaying = false;
      notifyListeners();
      return false;
    }

    await _prepareAudioEffects();
    try {
      final MediaItem tag = _mediaItem(book, chapter);
      final AudioSource audioSource = audioSourceBuilder != null
          ? await audioSourceBuilder(tag)
          : AudioSource.uri(
              Uri.parse(playable.url),
              headers: playable.headers.isEmpty ? null : playable.headers,
              tag: tag,
            );
      final Duration? actualDuration = await _player.setAudioSource(
        audioSource,
      );
      _audioSourceReady = true;
      await _applyAudioEffects();
      if (actualDuration != null) _duration = actualDuration;
      await _player.setSpeed(_speed);
      await _player.setVolume(_volume);
      await _player.setSkipSilenceEnabled(_skipSilenceEnabled);
      if (!playable.live && _position > Duration.zero) {
        await _player.seek(_position);
      }
      await _player.play();
      return true;
    } catch (error) {
      _audioSourceReady = false;
      _error = _describeError(error);
      _isPlaying = false;
      _isBuffering = false;
      notifyListeners();
      return false;
    }
  }

  Duration _initialPosition(Duration startAt) {
    if (isLive) return Duration.zero;
    Duration result = startAt;
    final Duration intro = Duration(seconds: _skipIntroSeconds);
    if (result < intro) result = intro;
    if (_duration > Duration.zero && result > _duration) result = _duration;
    return result;
  }

  Future<void> playPause() async {
    if (_playable == null || _playable!.kind == PlayableKind.external) return;
    if (_isPlaying) {
      await _player.pause();
    } else {
      if (_completedHandled && _position > Duration.zero) {
        // 播完后再次点击播放：从片头之后开始，而不是停在结尾。
        _onCompletedCleanup();
        _position = _initialPosition(Duration.zero);
        await _player.seek(_position);
      }
      await _player.play();
    }
  }

  Future<void> pause() async {
    if (_playable == null || _playable!.kind == PlayableKind.external) return;
    await _player.pause();
  }

  Future<void> seek(Duration position) async {
    if (_playable == null ||
        _playable!.kind == PlayableKind.external ||
        isLive) {
      return;
    }
    Duration next = position < Duration.zero ? Duration.zero : position;
    if (!isLive && _duration > Duration.zero && next > _duration) {
      next = _duration;
    }
    _onCompletedCleanup();
    await _player.seek(next);
    _position = next;
    notifyListeners();
  }

  Future<void> seekBy(Duration offset) => seek(_position + offset);

  Future<void> fastForward(int seconds) =>
      seekBy(Duration(seconds: seconds < 0 ? 0 : seconds));

  Future<void> rewind(int seconds) =>
      seekBy(Duration(seconds: seconds < 0 ? 0 : -seconds));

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
    _audioSourceReady = false;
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
    cancelSleepTimer();
    _audioSourceReady = false;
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
    if (_canControlEngine) {
      try {
        await _player.setSpeed(_speed);
      } catch (_) {
        // 引擎尚未准备好时忽略，下一次 play 会用 _speed 重新设置。
      }
    }
    notifyListeners();
  }

  Future<void> setVolume(double value) async {
    _volume = value.clamp(0.0, 5.0);
    if (_canControlEngine && !_sleepStopping) {
      await _applyVolume(_volume);
    }
    notifyListeners();
  }

  Future<void> setSkipSilenceEnabled(bool value) async {
    _skipSilenceEnabled = value;
    if (_canControlEngine) {
      try {
        await _player.setSkipSilenceEnabled(value);
      } catch (_) {
        // 某些平台不支持跳过静音，保留下次播放时使用的配置。
      }
    }
    notifyListeners();
  }

  Future<void> setAudioEffect(String value) async {
    final String normalized = audioEffectPresetFor(value).id;
    if (_audioEffectId == normalized) return;
    _audioEffectId = normalized;
    _audioEffectRevision += 1;
    _audioEffectStatus = AudioEffectStatus.idle;
    notifyListeners();
    if (!_audioEffectsSupported) return;
    if (_audioSourceReady && _canControlEngine) {
      await _applyAudioEffects();
    } else {
      await _prepareAudioEffects();
    }
    if (!isDisposed) notifyListeners();
  }

  void setNotificationLayout(String value, {int? seekStepSeconds}) {
    final String normalized =
        const <String>{'default', 'audiobook', 'chapter'}.contains(value)
        ? value
        : 'default';
    final int nextSeekStep = (seekStepSeconds ?? _notificationSeekStepSeconds)
        .clamp(5, 120);
    if (_notificationLayout == normalized &&
        _notificationSeekStepSeconds == nextSeekStep) {
      return;
    }
    _notificationLayout = normalized;
    _notificationSeekStepSeconds = nextSeekStep;
    // 当前 AudioSource 的 tag 不可变；新语义会在下一次加载/切集时写入通知元数据。
    notifyListeners();
  }

  Future<void> _prepareAudioEffects() async {
    if (!_audioEffectsSupported) return;
    final AudioEffectPreset preset = audioEffectPreset;
    final int revision = _audioEffectRevision;
    try {
      await _loudnessEnhancer.setTargetGain(preset.loudnessGainDb);
      await _loudnessEnhancer.setEnabled(preset.usesLoudnessEnhancer);
      await _equalizer.setEnabled(preset.usesEqualizer);
      if (revision == _audioEffectRevision && !_audioSourceReady) {
        _audioEffectStatus = AudioEffectStatus.idle;
      }
    } catch (_) {
      if (revision == _audioEffectRevision) {
        _audioEffectStatus = AudioEffectStatus.unavailable;
      }
      await _disableAudioEffects();
    }
  }

  Future<void> _applyAudioEffects() async {
    if (!_audioEffectsSupported || !_audioSourceReady) return;
    final AudioEffectPreset preset = audioEffectPreset;
    final int revision = _audioEffectRevision;
    _audioEffectStatus = AudioEffectStatus.applying;
    try {
      await _loudnessEnhancer.setTargetGain(preset.loudnessGainDb);
      if (preset.usesEqualizer) {
        final AndroidEqualizerParameters parameters = await _equalizer
            .parameters
            .timeout(const Duration(seconds: 3));
        for (final AndroidEqualizerBand band in parameters.bands) {
          if (revision != _audioEffectRevision || isDisposed) return;
          final double gain = audioEffectGainAt(preset, band.centerFrequency);
          await band.setGain(
            gain.clamp(parameters.minDecibels, parameters.maxDecibels),
          );
        }
      }
      if (revision != _audioEffectRevision || isDisposed) return;
      await _equalizer.setEnabled(preset.usesEqualizer);
      await _loudnessEnhancer.setEnabled(preset.usesLoudnessEnhancer);
      if (revision == _audioEffectRevision) {
        _audioEffectStatus = AudioEffectStatus.active;
      }
    } catch (_) {
      if (revision == _audioEffectRevision) {
        _audioEffectStatus = AudioEffectStatus.unavailable;
      }
      // 音效属于增强能力，任何设备差异都不得转换成播放失败。
      await _disableAudioEffects();
    }
  }

  Future<void> _disableAudioEffects() async {
    try {
      await _equalizer.setEnabled(false);
    } catch (_) {}
    try {
      await _loudnessEnhancer.setEnabled(false);
    } catch (_) {}
  }

  void setSkipTimes({int? introSeconds, int? outroSeconds}) {
    if (introSeconds != null) {
      _skipIntroSeconds = introSeconds < 0 ? 0 : introSeconds;
    }
    if (outroSeconds != null) {
      _skipOutroSeconds = outroSeconds < 0 ? 0 : outroSeconds;
    }
    notifyListeners();
  }

  bool get _canControlEngine =>
      !_previewMode &&
      _playable != null &&
      _playable!.kind != PlayableKind.external;

  void setSleepTimer(int minutes) {
    if (minutes <= 0) {
      cancelSleepTimer();
      return;
    }
    _clearSleepState();
    unawaited(_restoreVolume());
    _sleepMode = SleepTimerMode.minutes;
    _sleepEndsAt = DateTime.now().add(Duration(minutes: minutes));
    _sleepTimer = Timer.periodic(const Duration(milliseconds: 200), (
      Timer timer,
    ) {
      _tickMinuteSleepTimer();
    });
    notifyListeners();
  }

  void setSleepAfterCurrentChapter() {
    _clearSleepState();
    unawaited(_restoreVolume());
    _sleepMode = SleepTimerMode.chapterEnd;
    _sleepChaptersRemaining = 1;
    notifyListeners();
  }

  void setSleepAfterChapters(int count) {
    if (count <= 0) {
      cancelSleepTimer();
      return;
    }
    _clearSleepState();
    unawaited(_restoreVolume());
    _sleepMode = SleepTimerMode.chapterCount;
    _sleepChaptersRemaining = count;
    notifyListeners();
  }

  /// 返回 true 表示本次完成后应停止，不再进入下一集。
  bool handleChapterCompleted() {
    if (_sleepMode != SleepTimerMode.chapterEnd &&
        _sleepMode != SleepTimerMode.chapterCount) {
      return false;
    }
    if (_sleepChaptersRemaining <= 1) {
      unawaited(_stopForSleep());
      return true;
    }
    _sleepChaptersRemaining -= 1;
    unawaited(_restoreVolume());
    notifyListeners();
    return false;
  }

  void _tickMinuteSleepTimer() {
    if (_sleepMode != SleepTimerMode.minutes) return;
    final DateTime? end = _sleepEndsAt;
    if (end == null) return;
    final Duration remaining = end.difference(DateTime.now());
    if (remaining <= const Duration(seconds: 10)) {
      final double fraction = remaining.inMilliseconds / 10000;
      unawaited(_applySleepFade(fraction));
    }
    if (remaining <= Duration.zero) {
      unawaited(_stopForSleep());
      return;
    }
    notifyListeners();
  }

  void cancelSleepTimer() {
    _clearSleepState();
    unawaited(_restoreVolume());
    notifyListeners();
  }

  void _clearSleepState() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepEndsAt = null;
    _sleepMode = SleepTimerMode.off;
    _sleepChaptersRemaining = 0;
    _sleepFading = false;
  }

  Future<void> _stopForSleep() async {
    if (_sleepStopping) return;
    _sleepStopping = true;
    _sleepTimer?.cancel();
    _sleepTimer = null;
    try {
      if (_canControlEngine) {
        await _player.pause();
        if (_sleepStopService) await _player.stop();
      }
    } catch (_) {
      // 即使平台暂停失败，也要清理定时并尝试恢复音量。
    } finally {
      await _restoreVolume();
      _sleepEndsAt = null;
      _sleepMode = SleepTimerMode.off;
      _sleepChaptersRemaining = 0;
      _sleepStopping = false;
      _isPlaying = false;
      notifyListeners();
    }
  }

  Future<void> _applySleepFade(double fraction) async {
    if (!_canControlEngine || _sleepStopping) return;
    final double clamped = fraction.clamp(0.0, 1.0);
    _sleepFading = true;
    await _applyVolume(_volume * clamped);
  }

  Future<void> _restoreVolume() async {
    _sleepFading = false;
    if (_canControlEngine) await _applyVolume(_volume);
  }

  Future<void> _applyVolume(double value) async {
    try {
      await _player.setVolume(value);
    } catch (_) {
      // 引擎尚未准备好时忽略，下一次 play 会恢复基础音量。
    }
  }

  /// 锁屏 / 通知栏媒体卡片是否显示封面。
  bool get lockScreenCover => _lockScreenCover;

  void setLockScreenCover(bool value) {
    _lockScreenCover = value;
  }

  /// 定时关闭到点后是否停止播放服务（默认 true），false 表示只暂停。
  bool get sleepStopService => _sleepStopService;

  void setSleepStopService(bool value) {
    _sleepStopService = value;
  }

  String get sleepRemainingText {
    switch (_sleepMode) {
      case SleepTimerMode.off:
        return '';
      case SleepTimerMode.chapterEnd:
        return '当前集结束';
      case SleepTimerMode.chapterCount:
        return '剩余 $_sleepChaptersRemaining 集';
      case SleepTimerMode.minutes:
        final Duration? remaining = sleepRemaining;
        if (remaining == null) return '';
        final int seconds = remaining.inSeconds;
        if (seconds <= 0) return '即将停止';
        return '${seconds ~/ 60}分${seconds % 60}秒';
    }
  }

  /// 让界面展示一条错误（例如自动连播失败时的提示）。
  void reportError(String message) {
    _error = message;
    notifyListeners();
  }

  void _handlePlaybackBoundaries() {
    if (isLive || _playable?.kind == PlayableKind.external) return;
    final int durationMs = _duration.inMilliseconds;
    if (durationMs <= 0) return;
    final int outroMs = _skipOutroSeconds * 1000;
    final int endMs = durationMs > outroMs ? durationMs - outroMs : 1;
    final bool chapterSleepEnding =
        (_sleepMode == SleepTimerMode.chapterEnd ||
            _sleepMode == SleepTimerMode.chapterCount) &&
        _sleepChaptersRemaining == 1;
    if (_position.inMilliseconds >= endMs) {
      if (_position > Duration.zero) {
        if (chapterSleepEnding) unawaited(_applySleepFade(0));
        _completeOnce(pause: true);
      }
      return;
    }
    if (chapterSleepEnding) {
      final int fadeStartMs = endMs - 10000;
      if (_position.inMilliseconds >= fadeStartMs) {
        final int remainingMs = endMs - _position.inMilliseconds;
        unawaited(_applySleepFade(remainingMs / 10000));
      } else if (_sleepFading) {
        unawaited(_restoreVolume());
      }
    }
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
      _completeOnce();
      return;
    }
    notifyListeners();
  }

  void _completeOnce({bool pause = false}) {
    if (_completedHandled) return;
    _completedHandled = true;
    if (pause) {
      _isPlaying = false;
      if (_canControlEngine) unawaited(_player.pause());
    }
    notifyListeners();
    final int playbackId = _playbackId;
    // 放到微任务里，避免在 just_audio 的回调栈里同步发起新的播放。
    scheduleMicrotask(() {
      if (isDisposed || playbackId != _playbackId || !_completedHandled) {
        return;
      }
      onCompleted?.call();
    });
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
    _playbackId += 1;
  }

  MediaItem _mediaItem(Book book, Chapter chapter) => MediaItem(
    id: '${book.id}:${chapter.id}',
    album: book.title,
    title: chapter.title,
    artist: book.author.isEmpty ? book.title : book.author,
    artUri: _artUri(book.coverUrl),
    duration: chapter.duration,
    isLive: isLive,
    extras: notificationSemantics.toExtras(),
  );

  Uri? _artUri(String coverUrl) {
    if (!_lockScreenCover || coverUrl.isEmpty) return null;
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
