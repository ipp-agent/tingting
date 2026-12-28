import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// 一条带时间范围的文稿。LRC 的最后一条或无时间正文允许 start == end。
@immutable
class TranscriptCue {
  const TranscriptCue({
    required this.start,
    required this.end,
    required this.text,
  });

  final Duration start;
  final Duration end;
  final String text;

  bool contains(Duration position) {
    if (position < start) return false;
    if (end == start) return position == start;
    return position < end;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'startMs': start.inMilliseconds,
    'endMs': end.inMilliseconds,
    'text': text,
  };

  factory TranscriptCue.fromJson(Map<String, dynamic> json) {
    final dynamic rawStart = json['startMs'];
    final dynamic rawEnd = json['endMs'];
    final dynamic rawText = json['text'];
    if (rawStart is! num || rawEnd is! num || rawText is! String) {
      throw const FormatException('文稿 cue 缺少 startMs、endMs 或 text');
    }
    if (!rawStart.isFinite || !rawEnd.isFinite) {
      throw const FormatException('文稿时间必须是有限数字');
    }
    final TranscriptCue cue = TranscriptCue(
      start: Duration(milliseconds: rawStart.round()),
      end: Duration(milliseconds: rawEnd.round()),
      text: rawText,
    );
    TranscriptParser.validate(cue);
    return cue;
  }

  @override
  bool operator ==(Object other) =>
      other is TranscriptCue &&
      other.start == start &&
      other.end == end &&
      other.text == text;

  @override
  int get hashCode => Object.hash(start, end, text);
}

/// SRT、WebVTT 和 LRC 的纯 Dart 解析器。
abstract final class TranscriptParser {
  static final RegExp _timedLine = RegExp(
    r'^\s*(?:(?<sh>\d+):)?(?<sm>\d{1,2}):(?<ss>\d{2})[.,](?<sms>\d{1,3})'
    r'\s*-->\s*(?:(?<eh>\d+):)?(?<em>\d{1,2}):(?<es>\d{2})[.,](?<ems>\d{1,3})'
    r'(?:\s+.*)?$',
  );
  static final RegExp _lrcTime = RegExp(
    r'\[(\d{1,4}):(\d{1,2})(?:[.,](\d{1,3}))?\]',
  );

  /// 自动识别格式；没有任何有效 cue 时抛出 [FormatException]。
  static List<TranscriptCue> parse(String source) {
    final String normalized = _normalizeNewlines(source);
    final String trimmed = normalized.trimLeft();
    if (trimmed.startsWith('WEBVTT')) return parseWebVtt(normalized);
    if (normalized.contains('-->')) return parseSrt(normalized);
    if (_lrcTime.hasMatch(normalized)) return parseLrc(normalized);
    throw const FormatException('无法识别文稿格式，仅支持 SRT、WebVTT 和 LRC');
  }

  static List<TranscriptCue> parseSrt(String source) =>
      _parseTimed(_normalizeNewlines(source));

  static List<TranscriptCue> parseWebVtt(String source) =>
      _parseTimed(_normalizeNewlines(source));

  static List<TranscriptCue> parseLrc(String source) {
    final List<TranscriptCue> cues = <TranscriptCue>[];
    for (final String line in _normalizeNewlines(source).split('\n')) {
      final List<RegExpMatch> matches = _lrcTime.allMatches(line).toList();
      if (matches.isEmpty) continue;
      final String text = line.substring(matches.last.end).trim();
      if (text.isEmpty) continue;
      for (final RegExpMatch match in matches) {
        final int? minutes = int.tryParse(match.group(1)!);
        final int? seconds = int.tryParse(match.group(2)!);
        if (minutes == null || seconds == null || seconds >= 60) continue;
        final int milliseconds = _fractionMilliseconds(match.group(3));
        final Duration start = Duration(
          minutes: minutes,
          seconds: seconds,
          milliseconds: milliseconds,
        );
        cues.add(TranscriptCue(start: start, end: start, text: text));
      }
    }
    cues.sort(_compareCues);
    final List<TranscriptCue> result = <TranscriptCue>[];
    for (var index = 0; index < cues.length; index += 1) {
      final TranscriptCue cue = cues[index];
      final Duration end = index + 1 < cues.length
          ? cues[index + 1].start
          : cue.start;
      result.add(
        TranscriptCue(
          start: cue.start,
          end: end.isNegative || end < cue.start ? cue.start : end,
          text: cue.text,
        ),
      );
    }
    if (result.isEmpty) {
      throw const FormatException('LRC 中没有有效歌词');
    }
    return List<TranscriptCue>.unmodifiable(result);
  }

  /// 排序但保留重叠 cue；不会擅自裁剪或合并时间范围。
  static List<TranscriptCue> normalize(Iterable<TranscriptCue> cues) {
    final List<TranscriptCue> result = List<TranscriptCue>.of(cues);
    for (final TranscriptCue cue in result) {
      validate(cue);
    }
    result.sort(_compareCues);
    return List<TranscriptCue>.unmodifiable(result);
  }

  static void validate(TranscriptCue cue) {
    if (cue.start.isNegative || cue.end.isNegative || cue.end < cue.start) {
      throw ArgumentError.value(cue, 'cue', '文稿时间必须非负且 end 不早于 start');
    }
  }

  static List<TranscriptCue> _parseTimed(String source) {
    final List<TranscriptCue> cues = <TranscriptCue>[];
    final List<String> blocks = source.split(RegExp(r'\n[ \t]*\n'));
    for (final String block in blocks) {
      final String trimmedBlock = block.trim();
      if (trimmedBlock.isEmpty ||
          trimmedBlock.startsWith('WEBVTT') ||
          trimmedBlock.startsWith('NOTE') ||
          trimmedBlock.startsWith('STYLE') ||
          trimmedBlock.startsWith('REGION')) {
        continue;
      }
      final List<String> lines = block.split('\n');
      var timingIndex = -1;
      RegExpMatch? timing;
      for (var index = 0; index < lines.length; index += 1) {
        timing = _timedLine.firstMatch(lines[index]);
        if (timing != null) {
          timingIndex = index;
          break;
        }
      }
      if (timing == null || timingIndex < 0) continue;
      final Duration? start = _durationFromMatch(timing, 's');
      final Duration? end = _durationFromMatch(timing, 'e');
      if (start == null || end == null || end < start) continue;
      final String text = lines.skip(timingIndex + 1).join('\n').trim();
      if (text.isEmpty) continue;
      cues.add(TranscriptCue(start: start, end: end, text: text));
    }
    if (cues.isEmpty) {
      throw const FormatException('字幕中没有有效 cue');
    }
    return normalize(cues);
  }

  static Duration? _durationFromMatch(RegExpMatch match, String prefix) {
    final String? hoursText = match.namedGroup('${prefix}h');
    final String? minutesText = match.namedGroup('${prefix}m');
    final String? secondsText = match.namedGroup('${prefix}s');
    final String? fractionText = match.namedGroup('${prefix}ms');
    if (minutesText == null || secondsText == null) return null;
    final int? hours = hoursText == null ? 0 : int.tryParse(hoursText);
    final int? minutes = int.tryParse(minutesText);
    final int? seconds = int.tryParse(secondsText);
    if (hours == null || minutes == null || seconds == null) return null;
    if (seconds >= 60 || minutes < 0 || (hoursText != null && minutes >= 60)) {
      return null;
    }
    return Duration(
      hours: hours,
      minutes: minutes,
      seconds: seconds,
      milliseconds: _fractionMilliseconds(fractionText),
    );
  }

  static int _fractionMilliseconds(String? value) {
    if (value == null || value.isEmpty) return 0;
    return int.parse(value.padRight(3, '0').substring(0, 3));
  }

  static int _compareCues(TranscriptCue a, TranscriptCue b) {
    final int byStart = a.start.compareTo(b.start);
    if (byStart != 0) return byStart;
    final int byEnd = a.end.compareTo(b.end);
    return byEnd != 0 ? byEnd : a.text.compareTo(b.text);
  }

  static String _normalizeNewlines(String source) {
    final String withoutBom = source.startsWith('\ufeff')
        ? source.substring(1)
        : source;
    return withoutBom.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  }
}

@immutable
class TranscriptSearchResult {
  const TranscriptSearchResult({
    required this.bookId,
    required this.chapterId,
    required this.cueIndex,
    required this.cue,
  });

  final String bookId;
  final String chapterId;
  final int cueIndex;
  final TranscriptCue cue;
}

class TranscriptSizeException implements Exception {
  const TranscriptSizeException(this.message);

  final String message;

  @override
  String toString() => 'TranscriptSizeException: $message';
}

/// 按书与章节保存文稿；不传 SharedPreferences 时仅在当前实例内保存。
class TranscriptStore extends ChangeNotifier {
  TranscriptStore([this._preferences])
    : maxCueBytes = defaultMaxCueBytes,
      maxTotalBytes = defaultMaxTotalBytes;

  TranscriptStore.withLimits(
    this._preferences, {
    required this.maxCueBytes,
    required this.maxTotalBytes,
  }) {
    if (maxCueBytes <= 0 || maxTotalBytes <= 0 || maxCueBytes > maxTotalBytes) {
      throw ArgumentError('文稿大小限制必须为正数，且单条限制不能超过总限制');
    }
  }

  static const int defaultMaxCueBytes = 32 * 1024;
  static const int defaultMaxTotalBytes = 4 * 1024 * 1024;
  static const String storagePrefix = 'transcript_v1:';

  final SharedPreferences? _preferences;
  final int maxCueBytes;
  final int maxTotalBytes;
  final Map<String, List<TranscriptCue>> _memory =
      <String, List<TranscriptCue>>{};

  Future<void> save({
    required String bookId,
    required String chapterId,
    required Iterable<TranscriptCue> cues,
  }) async {
    _validateIds(bookId, chapterId);
    final List<TranscriptCue> normalized = TranscriptParser.normalize(cues);
    _validateSize(normalized);
    final String key = _key(bookId, chapterId);
    final SharedPreferences? preferences = _preferences;
    if (preferences != null) {
      final bool written = await preferences.setString(
        key,
        _encode(bookId, chapterId, normalized),
      );
      if (!written) throw StateError('文稿保存失败');
    }
    _memory[key] = normalized;
    notifyListeners();
  }

  Future<List<TranscriptCue>?> load({
    required String bookId,
    required String chapterId,
  }) async {
    _validateIds(bookId, chapterId);
    final String key = _key(bookId, chapterId);
    final String? raw = _preferences?.getString(key);
    if (raw == null) return _memory[key];
    try {
      final List<TranscriptCue> cues = _decode(raw);
      _validateSize(cues);
      _memory[key] = cues;
      return cues;
    } on FormatException {
      return null;
    } on TranscriptSizeException {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  Future<void> delete({
    required String bookId,
    required String chapterId,
  }) async {
    _validateIds(bookId, chapterId);
    final String key = _key(bookId, chapterId);
    final SharedPreferences? preferences = _preferences;
    if (preferences != null) {
      final bool removed = await preferences.remove(key);
      if (!removed && preferences.containsKey(key)) {
        throw StateError('文稿删除失败');
      }
    }
    _memory.remove(key);
    notifyListeners();
  }

  Future<List<TranscriptCue>> importText({
    required String bookId,
    required String chapterId,
    required String source,
  }) async {
    if (utf8.encode(source).length > maxTotalBytes * 4 + 1024 * 1024) {
      throw const TranscriptSizeException('导入文本异常大，已拒绝解析');
    }
    final List<TranscriptCue> cues = TranscriptParser.parse(source);
    await save(bookId: bookId, chapterId: chapterId, cues: cues);
    return cues;
  }

  Future<String?> exportJson({
    required String bookId,
    required String chapterId,
  }) async {
    final List<TranscriptCue>? cues = await load(
      bookId: bookId,
      chapterId: chapterId,
    );
    if (cues == null) return null;
    return _encode(bookId, chapterId, cues);
  }

  /// 搜索一本书所有已保存章节，返回匹配到的 cue 及其原章节索引。
  Future<List<TranscriptSearchResult>> searchBook(
    String bookId,
    String keyword,
  ) async {
    if (bookId.isEmpty) throw ArgumentError.value(bookId, 'bookId', '不能为空');
    final String needle = keyword.trim().toLowerCase();
    if (needle.isEmpty) return const <TranscriptSearchResult>[];
    final List<_TranscriptLocation> locations = _locationsFor(bookId)
      ..sort(
        (_TranscriptLocation a, _TranscriptLocation b) =>
            a.chapterId.compareTo(b.chapterId),
      );
    final List<TranscriptSearchResult> results = <TranscriptSearchResult>[];
    for (final _TranscriptLocation location in locations) {
      final List<TranscriptCue>? cues = await load(
        bookId: location.bookId,
        chapterId: location.chapterId,
      );
      if (cues == null) continue;
      for (var index = 0; index < cues.length; index += 1) {
        final TranscriptCue cue = cues[index];
        if (!cue.text.toLowerCase().contains(needle)) continue;
        results.add(
          TranscriptSearchResult(
            bookId: bookId,
            chapterId: location.chapterId,
            cueIndex: index,
            cue: cue,
          ),
        );
      }
    }
    return List<TranscriptSearchResult>.unmodifiable(results);
  }

  void _validateSize(List<TranscriptCue> cues) {
    var totalBytes = 0;
    for (final TranscriptCue cue in cues) {
      final int bytes = utf8.encode(cue.text).length;
      if (bytes > maxCueBytes) {
        throw TranscriptSizeException('单条文稿超过 $maxCueBytes 字节限制');
      }
      totalBytes += bytes;
      if (totalBytes > maxTotalBytes) {
        throw TranscriptSizeException('文稿总文本超过 $maxTotalBytes 字节限制');
      }
    }
  }

  List<_TranscriptLocation> _locationsFor(String bookId) {
    final Map<String, _TranscriptLocation> result =
        <String, _TranscriptLocation>{};
    final Iterable<String> keys = <String>{
      ..._memory.keys,
      ...?_preferences?.getKeys(),
    };
    for (final String key in keys) {
      final _TranscriptLocation? location = _locationFromKey(key);
      if (location != null && location.bookId == bookId) result[key] = location;
    }
    return result.values.toList();
  }

  static String _encode(
    String bookId,
    String chapterId,
    List<TranscriptCue> cues,
  ) => jsonEncode(<String, dynamic>{
    'version': 1,
    'bookId': bookId,
    'chapterId': chapterId,
    'cues': cues.map((TranscriptCue cue) => cue.toJson()).toList(),
  });

  static List<TranscriptCue> _decode(String raw) {
    final dynamic decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('文稿 JSON 顶层必须是对象');
    }
    final dynamic rawCues = decoded['cues'];
    if (rawCues is! List<dynamic>) {
      throw const FormatException('文稿 JSON 缺少 cues');
    }
    return TranscriptParser.normalize(
      rawCues.map((dynamic value) {
        if (value is! Map<String, dynamic>) {
          throw const FormatException('文稿 cue 必须是对象');
        }
        return TranscriptCue.fromJson(value);
      }),
    );
  }

  static String _key(String bookId, String chapterId) =>
      '$storagePrefix${Uri.encodeComponent(bookId)}/${Uri.encodeComponent(chapterId)}';

  static _TranscriptLocation? _locationFromKey(String key) {
    if (!key.startsWith(storagePrefix)) return null;
    final String encoded = key.substring(storagePrefix.length);
    final int separator = encoded.indexOf('/');
    if (separator <= 0 || separator == encoded.length - 1) return null;
    try {
      return _TranscriptLocation(
        Uri.decodeComponent(encoded.substring(0, separator)),
        Uri.decodeComponent(encoded.substring(separator + 1)),
      );
    } on FormatException {
      return null;
    }
  }

  static void _validateIds(String bookId, String chapterId) {
    if (bookId.isEmpty) throw ArgumentError.value(bookId, 'bookId', '不能为空');
    if (chapterId.isEmpty) {
      throw ArgumentError.value(chapterId, 'chapterId', '不能为空');
    }
  }
}

class _TranscriptLocation {
  const _TranscriptLocation(this.bookId, this.chapterId);

  final String bookId;
  final String chapterId;
}

/// 直接读取 MP3 ID3v2 USLT/SYLT 与 FLAC Vorbis Comment，不依赖平台插件。
class AudioTranscriptReader {
  const AudioTranscriptReader._();

  /// 已存在的字幕始终优先；没有可用内嵌歌词时返回 null。
  static Future<List<TranscriptCue>?> readCues(
    String audioPath, {
    Iterable<TranscriptCue>? existingCues,
  }) async {
    if (existingCues != null) {
      final List<TranscriptCue> existing = TranscriptParser.normalize(
        existingCues,
      );
      if (existing.isNotEmpty) return existing;
    }
    final String? lyrics = await readLyrics(audioPath);
    if (lyrics == null || lyrics.trim().isEmpty) return null;
    try {
      return TranscriptParser.parse(lyrics);
    } on FormatException {
      // USLT/LYRICS 也可能只有无时间正文，保留真实文本而不虚构时间轴。
      final String text = lyrics.trim();
      return List<TranscriptCue>.unmodifiable(<TranscriptCue>[
        TranscriptCue(start: Duration.zero, end: Duration.zero, text: text),
      ]);
    }
  }

  static Future<String?> readLyrics(String audioPath) async {
    final File file = File(audioPath);
    RandomAccessFile? input;
    try {
      input = await file.open();
      final Uint8List signature = await input.read(10);
      if (signature.length >= 3 &&
          signature[0] == 0x49 &&
          signature[1] == 0x44 &&
          signature[2] == 0x33) {
        return await _readId3(input, signature);
      }
      await input.setPosition(0);
      final Uint8List flac = await input.read(4);
      if (_bytesEqual(flac, <int>[0x66, 0x4c, 0x61, 0x43])) {
        return await _readFlac(input);
      }
      return null;
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    } on RangeError {
      return null;
    } finally {
      await input?.close();
    }
  }

  static Future<String?> _readId3(
    RandomAccessFile input,
    Uint8List header,
  ) async {
    if (header.length < 10) return null;
    final int majorVersion = header[3];
    if (majorVersion != 3 && majorVersion != 4) return null;
    final int tagSize = _syncSafe(header, 6);
    if (tagSize <= 0) return null;
    Uint8List tag = await input.read(tagSize);
    if (tag.length != tagSize) return null;
    if ((header[5] & 0x80) != 0) tag = _removeUnsynchronisation(tag);
    var offset = 0;
    if ((header[5] & 0x40) != 0) {
      if (tag.length < 4) return null;
      final int extendedSize = majorVersion == 4
          ? _syncSafe(tag, 0)
          : _uint32(tag, 0) + 4;
      if (extendedSize < 4 || extendedSize > tag.length) return null;
      offset = extendedSize;
    }
    String? syltFallback;
    while (offset + 10 <= tag.length) {
      final String id = ascii.decode(
        tag.sublist(offset, offset + 4),
        allowInvalid: true,
      );
      if (id.replaceAll('\u0000', '').isEmpty ||
          !RegExp(r'^[A-Z0-9]{4}$').hasMatch(id)) {
        break;
      }
      final int size = majorVersion == 4
          ? _syncSafe(tag, offset + 4)
          : _uint32(tag, offset + 4);
      final int payloadStart = offset + 10;
      final int payloadEnd = payloadStart + size;
      if (size <= 0 || payloadEnd > tag.length) break;
      final int flags = _uint16(tag, offset + 8);
      // 压缩、加密或带额外数据长度指示的帧不能按普通文本帧直接解释。
      final bool unsupported = majorVersion == 4
          ? (flags & 0x000c) != 0 || (flags & 0x0001) != 0
          : (flags & 0x00c0) != 0;
      final Uint8List payload = Uint8List.sublistView(
        tag,
        payloadStart,
        payloadEnd,
      );
      if (!unsupported && id == 'USLT') {
        final String? text = _decodeUslt(payload);
        if (text != null && text.trim().isNotEmpty) return text;
      } else if (!unsupported && id == 'SYLT' && syltFallback == null) {
        syltFallback = _decodeSyltAsLrc(payload);
      }
      offset = payloadEnd;
    }
    return syltFallback;
  }

  static String? _decodeUslt(Uint8List payload) {
    if (payload.length < 5) return null;
    final int encoding = payload[0];
    if (encoding < 0 || encoding > 3) return null;
    final _TerminatedText descriptor = _readTerminatedText(
      payload,
      4,
      encoding,
    );
    return _decodeText(payload.sublist(descriptor.nextOffset), encoding).trim();
  }

  static String? _decodeSyltAsLrc(Uint8List payload) {
    if (payload.length < 7) return null;
    final int encoding = payload[0];
    final int timestampFormat = payload[4];
    if (encoding < 0 || encoding > 3 || timestampFormat != 2) return null;
    var offset = _readTerminatedText(payload, 6, encoding).nextOffset;
    final List<TranscriptCue> cues = <TranscriptCue>[];
    while (offset < payload.length) {
      final _TerminatedText item = _readTerminatedText(
        payload,
        offset,
        encoding,
      );
      offset = item.nextOffset;
      if (offset + 4 > payload.length) break;
      final int milliseconds = _uint32(payload, offset);
      offset += 4;
      if (item.text.trim().isEmpty) continue;
      final Duration start = Duration(milliseconds: milliseconds);
      cues.add(TranscriptCue(start: start, end: start, text: item.text.trim()));
    }
    if (cues.isEmpty) return null;
    cues.sort((TranscriptCue a, TranscriptCue b) => a.start.compareTo(b.start));
    final StringBuffer lrc = StringBuffer();
    for (var index = 0; index < cues.length; index += 1) {
      final TranscriptCue cue = cues[index];
      final int minutes = cue.start.inMinutes;
      final int seconds = cue.start.inSeconds % 60;
      final int hundredths = (cue.start.inMilliseconds % 1000) ~/ 10;
      lrc.write(
        '[${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}.'
        '${hundredths.toString().padLeft(2, '0')}]${cue.text}\n',
      );
    }
    return lrc.toString();
  }

  static _TerminatedText _readTerminatedText(
    Uint8List bytes,
    int offset,
    int encoding,
  ) {
    if (offset > bytes.length) throw const FormatException('文本偏移越界');
    final bool wide = encoding == 1 || encoding == 2;
    if (!wide) {
      var end = offset;
      while (end < bytes.length && bytes[end] != 0) {
        end += 1;
      }
      return _TerminatedText(
        _decodeText(bytes.sublist(offset, end), encoding),
        end < bytes.length ? end + 1 : end,
      );
    }
    var end = offset;
    while (end + 1 < bytes.length) {
      if (bytes[end] == 0 && bytes[end + 1] == 0) break;
      end += 2;
    }
    return _TerminatedText(
      _decodeText(bytes.sublist(offset, end), encoding),
      end + 1 < bytes.length ? end + 2 : bytes.length,
    );
  }

  static String _decodeText(Uint8List bytes, int encoding) {
    switch (encoding) {
      case 0:
        return latin1.decode(bytes);
      case 1:
        return _decodeUtf16(bytes);
      case 2:
        return _decodeUtf16(bytes, defaultBigEndian: true);
      case 3:
        return utf8.decode(bytes, allowMalformed: true);
      default:
        throw const FormatException('不支持的 ID3 文本编码');
    }
  }

  static String _decodeUtf16(Uint8List bytes, {bool defaultBigEndian = false}) {
    var offset = 0;
    var bigEndian = defaultBigEndian;
    if (bytes.length >= 2 && bytes[0] == 0xfe && bytes[1] == 0xff) {
      bigEndian = true;
      offset = 2;
    } else if (bytes.length >= 2 && bytes[0] == 0xff && bytes[1] == 0xfe) {
      offset = 2;
    }
    final List<int> units = <int>[];
    for (var index = offset; index + 1 < bytes.length; index += 2) {
      final int unit = bigEndian
          ? (bytes[index] << 8) | bytes[index + 1]
          : bytes[index] | (bytes[index + 1] << 8);
      if (unit != 0) units.add(unit);
    }
    return String.fromCharCodes(units);
  }

  static Future<String?> _readFlac(RandomAccessFile input) async {
    String? unsynced;
    while (true) {
      final Uint8List header = await input.read(4);
      if (header.length < 4) return unsynced;
      final bool isLast = (header[0] & 0x80) != 0;
      final int type = header[0] & 0x7f;
      final int length = (header[1] << 16) | (header[2] << 8) | header[3];
      if (length > 16 * 1024 * 1024) {
        throw const FormatException('FLAC 元数据块异常大');
      }
      final Uint8List data = await input.read(length);
      if (data.length != length) return unsynced;
      if (type == 4) {
        final _VorbisLyrics lyrics = _parseVorbisComments(data);
        if (lyrics.lyrics != null) return lyrics.lyrics;
        unsynced ??= lyrics.unsyncedLyrics;
      }
      if (isLast) return unsynced;
    }
  }

  static _VorbisLyrics _parseVorbisComments(Uint8List bytes) {
    var offset = 0;
    final int vendorLength = _uint32Le(bytes, offset);
    offset += 4 + vendorLength;
    if (offset + 4 > bytes.length) throw const FormatException('Vorbis 数据不完整');
    final int count = _uint32Le(bytes, offset);
    offset += 4;
    String? lyrics;
    String? unsynced;
    for (var index = 0; index < count; index += 1) {
      if (offset + 4 > bytes.length) break;
      final int length = _uint32Le(bytes, offset);
      offset += 4;
      if (length < 0 || offset + length > bytes.length) {
        throw const FormatException('Vorbis 评论长度无效');
      }
      final String comment = utf8.decode(
        bytes.sublist(offset, offset + length),
        allowMalformed: true,
      );
      offset += length;
      final int equals = comment.indexOf('=');
      if (equals <= 0) continue;
      final String key = comment.substring(0, equals).toUpperCase();
      final String value = comment.substring(equals + 1);
      if (value.trim().isEmpty) continue;
      if (key == 'LYRICS') {
        lyrics ??= value;
      } else if (key == 'UNSYNCEDLYRICS') {
        unsynced ??= value;
      }
    }
    return _VorbisLyrics(lyrics, unsynced);
  }

  static Uint8List _removeUnsynchronisation(Uint8List bytes) {
    final BytesBuilder builder = BytesBuilder(copy: false);
    for (var index = 0; index < bytes.length; index += 1) {
      builder.addByte(bytes[index]);
      if (bytes[index] == 0xff &&
          index + 2 < bytes.length &&
          bytes[index + 1] == 0x00 &&
          (bytes[index + 2] == 0x00 || bytes[index + 2] >= 0xe0)) {
        index += 1;
      }
    }
    return builder.takeBytes();
  }

  static int _syncSafe(Uint8List bytes, int offset) {
    if (offset + 4 > bytes.length) throw const FormatException('同步安全整数越界');
    if ((bytes[offset] & 0x80) != 0 ||
        (bytes[offset + 1] & 0x80) != 0 ||
        (bytes[offset + 2] & 0x80) != 0 ||
        (bytes[offset + 3] & 0x80) != 0) {
      throw const FormatException('同步安全整数无效');
    }
    return (bytes[offset] << 21) |
        (bytes[offset + 1] << 14) |
        (bytes[offset + 2] << 7) |
        bytes[offset + 3];
  }

  static int _uint16(Uint8List bytes, int offset) =>
      (bytes[offset] << 8) | bytes[offset + 1];

  static int _uint32(Uint8List bytes, int offset) =>
      (bytes[offset] << 24) |
      (bytes[offset + 1] << 16) |
      (bytes[offset + 2] << 8) |
      bytes[offset + 3];

  static int _uint32Le(Uint8List bytes, int offset) {
    if (offset + 4 > bytes.length) throw const FormatException('整数越界');
    return bytes[offset] |
        (bytes[offset + 1] << 8) |
        (bytes[offset + 2] << 16) |
        (bytes[offset + 3] << 24);
  }

  static bool _bytesEqual(Uint8List actual, List<int> expected) {
    if (actual.length != expected.length) return false;
    for (var index = 0; index < expected.length; index += 1) {
      if (actual[index] != expected[index]) return false;
    }
    return true;
  }
}

class _TerminatedText {
  const _TerminatedText(this.text, this.nextOffset);

  final String text;
  final int nextOffset;
}

class _VorbisLyrics {
  const _VorbisLyrics(this.lyrics, this.unsyncedLyrics);

  final String? lyrics;
  final String? unsyncedLyrics;
}

enum TranscriptionLanguage {
  auto(''),
  mandarin('zh'),
  cantonese('yue'),
  english('en'),
  japanese('ja');

  const TranscriptionLanguage(this.apiValue);

  final String apiValue;
}

@immutable
class TranscriptionConfig {
  const TranscriptionConfig({
    required this.endpoint,
    required this.apiKey,
    required this.model,
    this.language = TranscriptionLanguage.auto,
  });

  final String endpoint;
  final String apiKey;
  final String model;
  final TranscriptionLanguage language;

  void validate() {
    if (endpoint.trim().isEmpty ||
        apiKey.trim().isEmpty ||
        model.trim().isEmpty) {
      throw const TranscriptionException('未完整配置转写 endpoint、API Key 和模型');
    }
    final Uri? uri = Uri.tryParse(endpoint.trim());
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      throw const TranscriptionException('转写 endpoint 必须是有效的 HTTP(S) 地址');
    }
  }
}

class TranscriptionException implements Exception {
  const TranscriptionException(this.message);

  final String message;

  @override
  String toString() => 'TranscriptionException: $message';
}

/// OpenAI 兼容 audio/transcriptions 客户端；只上传真实存在的本地音频。
class TranscriptionService {
  TranscriptionService({this.config, http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;

  TranscriptionConfig? config;
  final http.Client _client;
  final bool _ownsClient;

  Future<List<TranscriptCue>> transcribe(
    String audioPath, {
    TranscriptionConfig? config,
  }) async {
    final TranscriptionConfig? effective = config ?? this.config;
    if (effective == null) {
      throw const TranscriptionException('尚未配置远程转写服务');
    }
    effective.validate();
    final Uri? audioUri = Uri.tryParse(audioPath);
    if (audioUri != null &&
        (audioUri.scheme == 'http' || audioUri.scheme == 'https')) {
      throw const TranscriptionException('远程音频尚未下载，请先缓存到本地再转写');
    }
    final File audio = File(audioPath);
    if (!await audio.exists()) {
      throw const TranscriptionException('本地音频文件不存在，无法上传转写');
    }

    final http.MultipartRequest request = http.MultipartRequest(
      'POST',
      Uri.parse(effective.endpoint.trim()),
    );
    request.headers['Authorization'] = 'Bearer ${effective.apiKey.trim()}';
    request.headers['Accept'] = 'application/json';
    request.fields['model'] = effective.model.trim();
    request.fields['response_format'] = 'verbose_json';
    if (effective.language != TranscriptionLanguage.auto) {
      request.fields['language'] = effective.language.apiValue;
    }
    request.files.add(await http.MultipartFile.fromPath('file', audio.path));

    final http.StreamedResponse streamed;
    try {
      streamed = await _client.send(request);
    } on Object catch (error) {
      throw TranscriptionException('转写请求失败：$error');
    }
    final http.Response response = await http.Response.fromStream(streamed);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final String detail = response.body.trim();
      throw TranscriptionException(
        '转写服务返回 HTTP ${response.statusCode}'
        '${detail.isEmpty ? '' : '：${_abbreviate(detail)}'}',
      );
    }
    return _parseResponse(response.body);
  }

  void close() {
    if (_ownsClient) _client.close();
  }

  static List<TranscriptCue> _parseResponse(String body) {
    final String trimmed = body.trim();
    if (trimmed.isEmpty) {
      throw const TranscriptionException('转写服务返回了空响应');
    }
    if (!trimmed.startsWith('{') && !trimmed.startsWith('[')) {
      return _plainText(trimmed);
    }
    final dynamic decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      throw const TranscriptionException('转写服务返回了无效 JSON');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const TranscriptionException('转写 JSON 顶层必须是对象');
    }
    final dynamic rawSegments = decoded['segments'];
    if (rawSegments is List<dynamic>) {
      final List<TranscriptCue> cues = <TranscriptCue>[];
      for (final dynamic raw in rawSegments) {
        if (raw is! Map<String, dynamic>) continue;
        final dynamic start = raw['start'];
        final dynamic end = raw['end'];
        final dynamic text = raw['text'];
        if (start is! num ||
            end is! num ||
            text is! String ||
            !start.isFinite ||
            !end.isFinite ||
            start < 0 ||
            end < start ||
            text.trim().isEmpty) {
          continue;
        }
        cues.add(
          TranscriptCue(
            start: Duration(milliseconds: (start * 1000).round()),
            end: Duration(milliseconds: (end * 1000).round()),
            text: text.trim(),
          ),
        );
      }
      if (cues.isNotEmpty) return TranscriptParser.normalize(cues);
    }
    final dynamic text = decoded['text'];
    if (text is String && text.trim().isNotEmpty) {
      return _plainText(text.trim());
    }
    throw const TranscriptionException('转写响应没有有效 segments 或 text');
  }

  static List<TranscriptCue> _plainText(String text) =>
      List<TranscriptCue>.unmodifiable(<TranscriptCue>[
        TranscriptCue(start: Duration.zero, end: Duration.zero, text: text),
      ]);

  static String _abbreviate(String value) =>
      value.length <= 500 ? value : '${value.substring(0, 500)}…';
}
