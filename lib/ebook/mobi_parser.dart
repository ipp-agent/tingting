import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'ebook_exception.dart';
import 'ebook_models.dart';
import 'ebook_text.dart';

class MobiParser {
  MobiParser({this.maxTextBytes = 64 * 1024 * 1024});

  final int maxTextBytes;

  EbookDocument parse(
    Uint8List bytes,
    EbookFormat format, {
    String fallbackTitle = 'MOBI',
    String? chapterPattern,
  }) {
    if (bytes.length < 78) {
      throw const EbookParseException('PalmDB 文件头不完整');
    }
    final int recordCount = _u16(bytes, 76);
    if (recordCount == 0 ||
        recordCount > 4096 ||
        78 + recordCount * 8 > bytes.length) {
      throw const EbookParseException('PalmDB 记录目录无效或记录过多');
    }
    final List<int> offsets = List<int>.generate(
      recordCount + 1,
      (int index) =>
          index < recordCount ? _u32(bytes, 78 + index * 8) : bytes.length,
      growable: false,
    );
    for (int index = 0; index < recordCount; index += 1) {
      if (offsets[index] < 78 + recordCount * 8 ||
          offsets[index] >= offsets[index + 1] ||
          offsets[index + 1] > bytes.length) {
        throw const EbookParseException('PalmDB 记录偏移无效');
      }
    }
    final Uint8List first = _record(bytes, offsets, 0);
    if (first.length < 16) {
      throw const EbookParseException('PalmDOC 头不完整');
    }
    final int compression = _u16(first, 0);
    if (compression == 17480) {
      throw const EbookParseException('HUFF/CDIC 压缩的 MOBI/KF8 暂不支持');
    }
    if (compression != 1 && compression != 2) {
      throw EbookParseException('不支持的 PalmDOC 压缩类型：$compression');
    }
    final int encryption = _u16(first, 12);
    if (encryption != 0) {
      throw const EbookParseException('加密或带 DRM 的 MOBI/AZW/AZW3 不支持');
    }
    final int declaredTextLength = _u32(first, 4);
    final int textRecordCount = _u16(first, 8);
    final int recordSize = _u16(first, 10);
    if (declaredTextLength <= 0 || declaredTextLength > maxTextBytes) {
      throw const EbookParseException('MOBI 声明的正文大小无效或超过限制');
    }
    if (textRecordCount == 0 || textRecordCount >= recordCount) {
      throw const EbookParseException('MOBI 正文记录数量无效');
    }
    if (recordSize <= 0 || recordSize > 1024 * 1024) {
      throw const EbookParseException('MOBI 单条正文记录大小无效');
    }

    String title = _palmName(bytes);
    String author = '';
    String encodingName = 'cp1252';
    int mobiVersion = 0;
    final Map<String, String> metadata = <String, String>{};
    int extraFlags = 0;
    if (first.length >= 24 && _ascii(first, 16, 4) == 'MOBI') {
      final int mobiHeaderLength = _u32(first, 20);
      if (mobiHeaderLength < 20 || 16 + mobiHeaderLength > first.length) {
        throw const EbookParseException('MOBI 头长度无效');
      }
      mobiVersion = _u32(first, 36);
      final int encoding = _u32(first, 28);
      if (encoding == 65001) {
        encodingName = 'utf-8';
      } else if (encoding != 1252 && encoding != 0) {
        throw EbookParseException('不支持的 MOBI 字符编码：$encoding');
      }
      if (mobiHeaderLength >= 88) {
        final int nameOffset = _u32(first, 16 + 84);
        final int nameLength = _u32(first, 16 + 80);
        if (nameLength > 0 && nameOffset + nameLength <= first.length) {
          final Uint8List nameBytes = Uint8List.sublistView(
            first,
            nameOffset,
            nameOffset + nameLength,
          );
          title = _decode(nameBytes, encodingName).trim();
        }
      }
      if (mobiHeaderLength >= 244) extraFlags = _u16(first, 16 + 242);
      final bool hasExth =
          mobiHeaderLength >= 132 && (_u32(first, 16 + 128) & 0x40) != 0;
      if (hasExth) {
        _readExth(
          first,
          16 + mobiHeaderLength,
          encodingName,
          metadata,
          (String value) => title = value,
          (String value) => author = value,
        );
      }
      metadata['mobiVersion'] = '$mobiVersion';
    }

    final BytesBuilder textBytes = BytesBuilder(copy: false);
    for (int index = 1; index <= textRecordCount; index += 1) {
      Uint8List record = _record(bytes, offsets, index);
      final int trailing = _trailingBytes(record, extraFlags);
      if (trailing > 0) {
        record = Uint8List.sublistView(record, 0, record.length - trailing);
      }
      final Uint8List decoded = compression == 2
          ? decompressPalmDoc(
              record,
              maxOutputBytes: math.min(
                recordSize + 1024,
                declaredTextLength - textBytes.length,
              ),
            )
          : record;
      final int remaining = declaredTextLength - textBytes.length;
      textBytes.add(
        decoded.length <= remaining
            ? decoded
            : Uint8List.sublistView(decoded, 0, remaining),
      );
      if (textBytes.length >= declaredTextLength) break;
    }
    if (textBytes.length < declaredTextLength) {
      throw const EbookParseException('MOBI 正文记录不完整');
    }
    final String rawText = _decode(textBytes.takeBytes(), encodingName);
    final String text =
        rawText.contains(
          RegExp(r'<\s*(?:html|body|p|div|h[1-6])\b', caseSensitive: false),
        )
        ? EbookText.sanitizeMobiHtml(rawText)
        : rawText;
    if (text.trim().isEmpty) {
      throw const EbookParseException('MOBI 中没有可提取的正文');
    }
    return EbookDocument(
      title: title.isEmpty ? fallbackTitle : title,
      author: author,
      format: format,
      chapters: EbookText.splitChapters(text, chapterPattern: chapterPattern),
      metadata: metadata,
    );
  }

  static Uint8List decompressPalmDoc(
    Uint8List data, {
    int maxOutputBytes = 1024 * 1024,
  }) {
    if (maxOutputBytes < 0) {
      throw ArgumentError.value(maxOutputBytes, 'maxOutputBytes');
    }
    Uint8List output = Uint8List(math.min(math.max(maxOutputBytes, 1), 4096));
    int produced = 0;
    void ensure(int count) {
      final int required = produced + count;
      if (count < 0 || required > maxOutputBytes) {
        throw const EbookParseException('PalmDOC 解压结果超过安全大小限制');
      }
      if (required <= output.length) return;
      final int capacity = math.max(
        required,
        math.min(maxOutputBytes, output.length * 2),
      );
      final Uint8List expanded = Uint8List(capacity);
      expanded.setRange(0, produced, output);
      output = expanded;
    }

    int index = 0;
    while (index < data.length) {
      final int byte = data[index++];
      if (byte == 0 || byte >= 0x09 && byte <= 0x7F) {
        ensure(1);
        output[produced++] = byte;
      } else if (byte >= 0x01 && byte <= 0x08) {
        if (index + byte > data.length) {
          throw const EbookParseException('PalmDOC 字面量序列被截断');
        }
        ensure(byte);
        output.setRange(produced, produced + byte, data, index);
        produced += byte;
        index += byte;
      } else if (byte >= 0x80 && byte <= 0xBF) {
        if (index >= data.length) {
          throw const EbookParseException('PalmDOC 回引用序列被截断');
        }
        final int pair = (byte << 8) | data[index++];
        final int distance = (pair >> 3) & 0x7FF;
        final int length = (pair & 0x07) + 3;
        if (distance <= 0 || distance > produced) {
          throw const EbookParseException('PalmDOC 回引用距离无效');
        }
        ensure(length);
        for (int copy = 0; copy < length; copy += 1) {
          output[produced] = output[produced - distance];
          produced += 1;
        }
      } else {
        ensure(2);
        output[produced++] = 0x20;
        output[produced++] = byte ^ 0x80;
      }
    }
    return Uint8List.sublistView(output, 0, produced);
  }

  static void _readExth(
    Uint8List record,
    int offset,
    String encoding,
    Map<String, String> metadata,
    void Function(String title) setTitle,
    void Function(String author) setAuthor,
  ) {
    if (offset + 12 > record.length || _ascii(record, offset, 4) != 'EXTH') {
      throw const EbookParseException('EXTH 元数据头不完整');
    }
    final int length = _u32(record, offset + 4);
    final int count = _u32(record, offset + 8);
    if (length < 12 || offset + length > record.length || count > 1000) {
      throw const EbookParseException('EXTH 元数据长度或数量无效');
    }
    int cursor = offset + 12;
    for (int index = 0; index < count; index += 1) {
      if (cursor + 8 > offset + length) {
        throw const EbookParseException('EXTH 记录被截断');
      }
      final int type = _u32(record, cursor);
      final int size = _u32(record, cursor + 4);
      if (size < 8 || cursor + size > offset + length) {
        throw const EbookParseException('EXTH 记录大小无效');
      }
      final String value = _decode(
        Uint8List.sublistView(record, cursor + 8, cursor + size),
        encoding,
      ).trim();
      if (value.isNotEmpty) {
        if (type == 100) setAuthor(value);
        if (type == 503) setTitle(value);
        const Map<int, String> names = <int, String>{
          101: 'publisher',
          103: 'description',
          104: 'isbn',
          105: 'subject',
          106: 'published',
          108: 'contributor',
          109: 'rights',
          110: 'subjectCode',
        };
        final String? name = names[type];
        if (name != null) metadata[name] = value;
      }
      cursor += size;
    }
  }

  static int _trailingBytes(Uint8List record, int flags) {
    int result = 0;
    if (flags & 0x01 != 0 && record.isNotEmpty) {
      result += (record.last & 0x03) + 1;
    }
    int shifted = flags >> 1;
    while (shifted != 0) {
      if (shifted & 1 != 0) {
        int value = 0;
        bool terminated = false;
        for (int index = 0; index < 4; index += 1) {
          final int at = record.length - result - 1 - index;
          if (at < 0) throw const EbookParseException('MOBI 记录尾部数据无效');
          final int byte = record[at];
          value = (value << 7) | (byte & 0x7F);
          if (byte & 0x80 != 0) {
            terminated = true;
            break;
          }
        }
        if (!terminated || value <= 0) {
          throw const EbookParseException('MOBI 记录尾部长度无效');
        }
        result += value;
      }
      shifted >>= 1;
    }
    if (result > record.length) {
      throw const EbookParseException('MOBI 记录尾部超过记录大小');
    }
    return result;
  }

  static String _palmName(Uint8List bytes) {
    int end = 0;
    while (end < 32 && bytes[end] != 0) {
      end += 1;
    }
    return latin1.decode(Uint8List.sublistView(bytes, 0, end)).trim();
  }

  static String _decode(List<int> bytes, String encoding) {
    try {
      return encoding == 'utf-8'
          ? utf8.decode(bytes, allowMalformed: true)
          : EbookText.decodeWindows1252(bytes);
    } catch (error) {
      throw EbookParseException('MOBI 文本解码失败：$error');
    }
  }

  static Uint8List _record(Uint8List bytes, List<int> offsets, int index) =>
      Uint8List.sublistView(bytes, offsets[index], offsets[index + 1]);

  static int _u16(List<int> bytes, int offset) =>
      (bytes[offset] << 8) | bytes[offset + 1];

  static int _u32(List<int> bytes, int offset) =>
      (bytes[offset] << 24) |
      (bytes[offset + 1] << 16) |
      (bytes[offset + 2] << 8) |
      bytes[offset + 3];

  static String _ascii(List<int> bytes, int offset, int length) =>
      ascii.decode(Uint8List.fromList(bytes.sublist(offset, offset + length)));
}
