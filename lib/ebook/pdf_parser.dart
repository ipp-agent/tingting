import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'bounded_output.dart';
import 'ebook_exception.dart';
import 'ebook_models.dart';
import 'ebook_text.dart';

class PdfParser {
  PdfParser({this.maxStreamBytes = 16 * 1024 * 1024});

  final int maxStreamBytes;

  EbookDocument parse(
    Uint8List bytes, {
    String fallbackTitle = 'PDF',
    String? chapterPattern,
  }) {
    if (bytes.length < 8 || ascii.decode(bytes.take(5).toList()) != '%PDF-') {
      throw const EbookParseException('PDF 文件头无效');
    }
    final String input = latin1.decode(bytes);
    if (RegExp(r'/Encrypt\b').hasMatch(input)) {
      throw const EbookParseException('加密 PDF 不支持文本提取');
    }
    if (RegExp(
      r'/ToUnicode\b|/Subtype\s*/Type0\b|/Encoding\s*/Differences\b',
    ).hasMatch(input)) {
      throw const EbookParseException(
        '使用 Type0、Differences 或 ToUnicode 复杂字体映射的 PDF 暂不支持',
      );
    }

    final RegExp objectPattern = RegExp(r'\b\d+\s+\d+\s+obj\b');
    final List<RegExpMatch> objects = objectPattern
        .allMatches(input)
        .take(50000)
        .toList(growable: false);
    if (objects.isEmpty) {
      throw const EbookParseException('PDF 中没有可读取的经典间接对象');
    }
    final StringBuffer extracted = StringBuffer();
    bool foundTextOperator = false;
    bool skippedUnsupportedContent = false;
    for (final RegExpMatch object in objects) {
      final int objectEnd = input.indexOf('endobj', object.end);
      if (objectEnd < 0) continue;
      final String body = input.substring(object.end, objectEnd);
      final RegExpMatch? streamMarker = RegExp(
        r'\bstream(?:\r\n|\n|\r)',
      ).firstMatch(body);
      if (streamMarker == null) continue;
      final String dictionary = body.substring(0, streamMarker.start);
      if (RegExp(r'/Subtype\s*/Image\b').hasMatch(dictionary)) continue;
      final int dataStart = object.end + streamMarker.end;
      final RegExpMatch? lengthMatch = RegExp(
        r'/Length\s+(\d+)(?!\s+\d+\s+R)',
      ).firstMatch(dictionary);
      int? dataEnd;
      if (lengthMatch != null) {
        final int length = int.parse(lengthMatch.group(1)!);
        if (length >= 0 && dataStart + length <= objectEnd) {
          dataEnd = dataStart + length;
        }
      }
      if (dataEnd == null) {
        final int marker = input.indexOf('endstream', dataStart);
        if (marker < 0 || marker > objectEnd) continue;
        dataEnd = marker;
        if (dataEnd > dataStart && bytes[dataEnd - 1] == 0x0A) dataEnd -= 1;
        if (dataEnd > dataStart && bytes[dataEnd - 1] == 0x0D) dataEnd -= 1;
      }
      if (dataEnd < dataStart || dataEnd - dataStart > maxStreamBytes) {
        skippedUnsupportedContent = true;
        continue;
      }
      Uint8List data = Uint8List.sublistView(bytes, dataStart, dataEnd);
      final RegExpMatch? filterMatch = RegExp(
        r'/Filter\s*(\[[^\]]*\]|/[A-Za-z0-9]+)',
      ).firstMatch(dictionary);
      if (filterMatch != null) {
        final List<String> filters = RegExp(r'/([A-Za-z0-9]+)')
            .allMatches(filterMatch.group(1)!)
            .map((RegExpMatch match) => match.group(1)!)
            .toList(growable: false);
        if (filters.length != 1 || filters.single != 'FlateDecode') {
          skippedUnsupportedContent = true;
          continue;
        }
        if (RegExp(r'/Predictor\s+(?:[2-9]|1[0-9])\b').hasMatch(dictionary)) {
          skippedUnsupportedContent = true;
          continue;
        }
        try {
          data = _inflate(data);
        } on EbookParseException {
          skippedUnsupportedContent = true;
          continue;
        }
      }
      final String content = latin1.decode(data);
      if (!content.contains('Tj') && !content.contains('TJ')) continue;
      foundTextOperator = true;
      final String text = _extractContentText(content);
      if (text.isNotEmpty) {
        extracted.write('\n');
        extracted.write(text);
      }
    }

    final String text = EbookText.normalizeExtractedText(extracted.toString());
    if (text.isEmpty || text.contains('\u0000')) {
      if (!foundTextOperator) {
        throw EbookParseException(
          skippedUnsupportedContent
              ? 'PDF 内容流使用了暂不支持的压缩、预测器或结构，无法提取文本'
              : '未找到可复制文本；扫描件或仅含图像的 PDF 无法提取文字',
        );
      }
      throw const EbookParseException('PDF 文字为空或依赖暂不支持的字体映射');
    }
    return EbookDocument(
      title: fallbackTitle,
      author: '',
      format: EbookFormat.pdf,
      chapters: EbookText.splitChapters(text, chapterPattern: chapterPattern),
      metadata: const <String, String>{'extractor': 'simple-text'},
    );
  }

  Uint8List _inflate(Uint8List data) {
    if (data.length < 2) {
      throw const EbookParseException('FlateDecode 流被截断');
    }
    int start = 0;
    int end = data.length;
    final int header = (data[0] << 8) | data[1];
    final bool zlib = data[0] & 0x0F == 8 && header % 31 == 0;
    if (zlib) {
      if (data[1] & 0x20 != 0 || data.length < 6) {
        throw const EbookParseException('带预设字典的 FlateDecode 流不支持');
      }
      start = 2;
      end = data.length - 4;
    }
    final BoundedOutputStream output = BoundedOutputStream(maxStreamBytes);
    try {
      Inflate.stream(
        InputStream(data, start: start, length: end - start),
        output,
      );
    } on EbookParseException {
      rethrow;
    } catch (error) {
      throw EbookParseException('FlateDecode 解压失败：$error');
    }
    final Uint8List result = Uint8List.fromList(output.getBytes());
    if (zlib && result.isNotEmpty) {
      final int expected =
          (data[end] << 24) |
          (data[end + 1] << 16) |
          (data[end + 2] << 8) |
          data[end + 3];
      if (_adler32(result) != expected) {
        throw const EbookParseException('FlateDecode 流校验失败');
      }
    }
    return result;
  }

  static int _adler32(List<int> data) {
    int a = 1;
    int b = 0;
    for (final int byte in data) {
      a = (a + byte) % 65521;
      b = (b + a) % 65521;
    }
    return (b << 16) | a;
  }

  static String _extractContentText(String content) {
    final _PdfLexer lexer = _PdfLexer(content);
    final StringBuffer output = StringBuffer();
    final List<_PdfToken> operands = <_PdfToken>[];
    while (true) {
      final _PdfToken? token = lexer.next();
      if (token == null) break;
      if (token.type != _PdfTokenType.word) {
        operands.add(token);
        if (operands.length > 64) operands.removeAt(0);
        continue;
      }
      final String operator = token.value as String;
      if (operator == 'Tj' && operands.isNotEmpty) {
        _writeStringToken(operands.last, output);
      } else if (operator == 'TJ' && operands.isNotEmpty) {
        final _PdfToken array = operands.last;
        if (array.type == _PdfTokenType.array) {
          for (final _PdfToken item in array.value as List<_PdfToken>) {
            if (item.type == _PdfTokenType.number) {
              if ((item.value as double) <= -120) output.write(' ');
            } else {
              _writeStringToken(item, output);
            }
          }
        }
      } else if ((operator == "'" || operator == '"') && operands.isNotEmpty) {
        output.write('\n');
        _writeStringToken(operands.last, output);
      } else if (operator == 'Td' ||
          operator == 'TD' ||
          operator == 'T*' ||
          operator == 'ET') {
        output.write('\n');
      }
      operands.clear();
    }
    return output.toString();
  }

  static void _writeStringToken(_PdfToken token, StringBuffer output) {
    if (token.type != _PdfTokenType.string) return;
    final Uint8List bytes = token.value as Uint8List;
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      output.write(EbookText.decode(bytes));
    } else {
      output.write(EbookText.decodeWindows1252(bytes));
    }
  }
}

enum _PdfTokenType { string, array, number, word }

class _PdfToken {
  const _PdfToken(this.type, this.value);

  final _PdfTokenType type;
  final Object value;
}

class _PdfLexer {
  _PdfLexer(this.source);

  final String source;
  int position = 0;

  _PdfToken? next() {
    _skipSpaceAndComments();
    if (position >= source.length) return null;
    final int code = source.codeUnitAt(position);
    if (code == 0x28) return _readLiteralString();
    if (code == 0x3C && _peek(1) != 0x3C) return _readHexString();
    if (code == 0x5B) {
      position += 1;
      final List<_PdfToken> values = <_PdfToken>[];
      while (true) {
        _skipSpaceAndComments();
        if (position >= source.length) {
          throw const EbookParseException('PDF TJ 数组未闭合');
        }
        if (source.codeUnitAt(position) == 0x5D) {
          position += 1;
          break;
        }
        if (values.length >= 100000) {
          throw const EbookParseException('PDF TJ 数组过大');
        }
        final _PdfToken? value = next();
        if (value != null) values.add(value);
      }
      return _PdfToken(_PdfTokenType.array, values);
    }
    if (code == 0x5D) {
      position += 1;
      return const _PdfToken(_PdfTokenType.word, ']');
    }
    final int start = position;
    while (position < source.length &&
        !_isDelimiter(source.codeUnitAt(position))) {
      position += 1;
    }
    if (position == start) position += 1;
    final String word = source.substring(
      start,
      math.min(position, source.length),
    );
    if (word == "'" || word == '"') {
      return _PdfToken(_PdfTokenType.word, word);
    }
    final double? number = double.tryParse(word);
    if (number != null) return _PdfToken(_PdfTokenType.number, number);
    return _PdfToken(_PdfTokenType.word, word);
  }

  _PdfToken _readLiteralString() {
    position += 1;
    final BytesBuilder bytes = BytesBuilder(copy: false);
    int depth = 1;
    while (position < source.length) {
      int code = source.codeUnitAt(position++);
      if (code == 0x5C) {
        if (position >= source.length) break;
        code = source.codeUnitAt(position++);
        const Map<int, int> escapes = <int, int>{
          0x6E: 0x0A,
          0x72: 0x0D,
          0x74: 0x09,
          0x62: 0x08,
          0x66: 0x0C,
        };
        if (escapes.containsKey(code)) {
          bytes.addByte(escapes[code]!);
        } else if (code >= 0x30 && code <= 0x37) {
          int value = code - 0x30;
          int count = 1;
          while (count < 3 && position < source.length) {
            final int next = source.codeUnitAt(position);
            if (next < 0x30 || next > 0x37) break;
            value = value * 8 + next - 0x30;
            position += 1;
            count += 1;
          }
          bytes.addByte(value & 0xFF);
        } else if (code == 0x0D) {
          if (position < source.length && source.codeUnitAt(position) == 0x0A) {
            position += 1;
          }
        } else if (code != 0x0A) {
          bytes.addByte(code);
        }
        continue;
      }
      if (code == 0x28) {
        depth += 1;
        bytes.addByte(code);
      } else if (code == 0x29) {
        depth -= 1;
        if (depth == 0) {
          return _PdfToken(_PdfTokenType.string, bytes.takeBytes());
        }
        bytes.addByte(code);
      } else {
        bytes.addByte(code);
      }
      if (bytes.length > 1024 * 1024) {
        throw const EbookParseException('PDF 单个文本字符串过大');
      }
    }
    throw const EbookParseException('PDF 文本字符串未闭合');
  }

  _PdfToken _readHexString() {
    position += 1;
    final StringBuffer digits = StringBuffer();
    while (position < source.length) {
      final int code = source.codeUnitAt(position++);
      if (code == 0x3E) {
        final String value = digits.toString();
        if (value.length > 2 * 1024 * 1024) {
          throw const EbookParseException('PDF 十六进制文本字符串过大');
        }
        final String padded = value.length.isOdd ? '${value}0' : value;
        final Uint8List bytes = Uint8List(padded.length ~/ 2);
        for (int index = 0; index < bytes.length; index += 1) {
          bytes[index] = int.parse(
            padded.substring(index * 2, index * 2 + 2),
            radix: 16,
          );
        }
        return _PdfToken(_PdfTokenType.string, bytes);
      }
      if (!_isWhitespace(code)) {
        if (!RegExp(r'[0-9A-Fa-f]').hasMatch(String.fromCharCode(code))) {
          throw const EbookParseException('PDF 十六进制字符串包含无效字符');
        }
        digits.writeCharCode(code);
      }
    }
    throw const EbookParseException('PDF 十六进制字符串未闭合');
  }

  void _skipSpaceAndComments() {
    while (position < source.length) {
      final int code = source.codeUnitAt(position);
      if (_isWhitespace(code)) {
        position += 1;
      } else if (code == 0x25) {
        while (position < source.length) {
          final int comment = source.codeUnitAt(position++);
          if (comment == 0x0A || comment == 0x0D) break;
        }
      } else {
        break;
      }
    }
  }

  int _peek(int distance) {
    final int at = position + distance;
    return at < source.length ? source.codeUnitAt(at) : -1;
  }

  static bool _isWhitespace(int code) =>
      code == 0 ||
      code == 0x09 ||
      code == 0x0A ||
      code == 0x0C ||
      code == 0x0D ||
      code == 0x20;

  static bool _isDelimiter(int code) =>
      _isWhitespace(code) ||
      code == 0x28 ||
      code == 0x29 ||
      code == 0x5B ||
      code == 0x5D ||
      code == 0x3C ||
      code == 0x3E ||
      code == 0x25;
}
