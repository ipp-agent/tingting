import 'dart:convert';
import 'dart:typed_data';

import 'package:xml/xml.dart';

import 'ebook_exception.dart';
import 'ebook_models.dart';

typedef EbookCharsetDecoder = String Function(Uint8List bytes, String encoding);

abstract final class EbookText {
  static const String defaultChapterPattern =
      r'^[ \t]*(?:第[0-9零〇一二两三四五六七八九十百千万]+[卷部篇章节回集](?:[ \t:：．.-]+[^\r\n]{0,60})?|(?:chapter|section)\s+[0-9ivxlcdm]+(?:[^\r\n]{0,60})?)[ \t]*$';

  static String decode(
    Uint8List bytes, {
    String? encoding,
    EbookCharsetDecoder? charsetDecoder,
  }) {
    final String requested = (encoding ?? '').trim().toLowerCase().replaceAll(
      '_',
      '-',
    );
    try {
      if (bytes.length >= 3 &&
          bytes[0] == 0xEF &&
          bytes[1] == 0xBB &&
          bytes[2] == 0xBF) {
        return utf8.decode(Uint8List.sublistView(bytes, 3));
      }
      if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
        return _decodeUtf16(bytes, 2, littleEndian: true);
      }
      if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
        return _decodeUtf16(bytes, 2, littleEndian: false);
      }
      if (requested == 'utf-16' ||
          requested == 'utf16' ||
          requested == 'utf-16le' ||
          requested == 'utf16le') {
        return _decodeUtf16(bytes, 0, littleEndian: true);
      }
      if (requested == 'utf-16be' || requested == 'utf16be') {
        return _decodeUtf16(bytes, 0, littleEndian: false);
      }
      if (requested.isEmpty && bytes.length >= 4) {
        final bool littleEndian = bytes[1] == 0 && bytes[3] == 0;
        final bool bigEndian = bytes[0] == 0 && bytes[2] == 0;
        if (littleEndian || bigEndian) {
          return _decodeUtf16(bytes, 0, littleEndian: littleEndian);
        }
      }
      if (requested.isEmpty || requested == 'utf-8' || requested == 'utf8') {
        return utf8.decode(bytes);
      }
      if (charsetDecoder == null) {
        throw const EbookParseException('该 TXT 字符集需要注入字符集解码器');
      }
      return charsetDecoder(bytes, requested);
    } on EbookParseException {
      rethrow;
    } on FormatException catch (error) {
      throw EbookParseException('TXT 字符编码无效：${error.message}');
    } catch (error) {
      throw EbookParseException('TXT 字符集解码失败：$error');
    }
  }

  static String _decodeUtf16(
    Uint8List bytes,
    int offset, {
    required bool littleEndian,
  }) {
    final int available = bytes.length - offset;
    final int units = available ~/ 2;
    final Uint16List codes = Uint16List(units);
    for (int index = 0; index < units; index += 1) {
      final int at = offset + index * 2;
      codes[index] = littleEndian
          ? bytes[at] | (bytes[at + 1] << 8)
          : (bytes[at] << 8) | bytes[at + 1];
    }
    return String.fromCharCodes(codes);
  }

  static List<EbookChapter> splitChapters(
    String input, {
    String? chapterPattern,
    int maxChapters = 10000,
  }) {
    final String text = input.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final RegExp expression;
    try {
      expression = RegExp(
        chapterPattern == null || chapterPattern.trim().isEmpty
            ? defaultChapterPattern
            : chapterPattern,
        multiLine: true,
        caseSensitive: false,
      );
    } on FormatException catch (error) {
      throw EbookParseException('分章正则无效：${error.message}');
    }
    final List<RegExpMatch> matches = expression
        .allMatches(text)
        .take(maxChapters)
        .toList(growable: false);
    if (matches.isEmpty) {
      return <EbookChapter>[
        EbookChapter(index: 0, title: '全文', text: text.trim()),
      ];
    }

    final List<EbookChapter> chapters = <EbookChapter>[];
    final String preamble = text.substring(0, matches.first.start).trim();
    if (preamble.isNotEmpty) {
      chapters.add(EbookChapter(index: 0, title: '前言', text: preamble));
    }
    for (int index = 0; index < matches.length; index += 1) {
      final RegExpMatch match = matches[index];
      final int end = index + 1 < matches.length
          ? matches[index + 1].start
          : text.length;
      chapters.add(
        EbookChapter(
          index: chapters.length,
          title: match.group(0)?.trim() ?? '第 ${chapters.length + 1} 章',
          text: text.substring(match.end, end).trim(),
        ),
      );
    }
    return chapters;
  }

  static String sanitizeXhtml(String source) {
    final String withoutDoctype = source.replaceAll(
      RegExp(r'<!DOCTYPE[^>]*(?:\[[\s\S]*?\]\s*)?>', caseSensitive: false),
      '',
    );
    final String normalized = withoutDoctype
        .replaceAll(RegExp(r'&nbsp;', caseSensitive: false), '&#160;')
        .replaceAll(RegExp(r'&copy;', caseSensitive: false), '&#169;')
        .replaceAll(RegExp(r'&hellip;', caseSensitive: false), '&#8230;');
    try {
      final XmlDocument document = XmlDocument.parse(normalized);
      final StringBuffer output = StringBuffer();
      _writeXmlText(document.rootElement, output);
      return normalizeExtractedText(output.toString());
    } on XmlException catch (error) {
      throw EbookParseException('XHTML 内容无效：${error.message}');
    }
  }

  static String sanitizeMobiHtml(String source) {
    String text = source
        .replaceAll(RegExp(r'<!--[\s\S]*?-->'), '')
        .replaceAll(
          RegExp(
            r'<(?:script|style|noscript)\b[^>]*>[\s\S]*?</(?:script|style|noscript)\s*>',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(
          RegExp(
            r'</?(?:br|p|div|section|article|h[1-6]|li|tr|blockquote|body|html)\b[^>]*>',
            caseSensitive: false,
          ),
          '\n',
        )
        .replaceAll(RegExp(r'<[^>]+>'), '');
    text = text.replaceAllMapped(
      RegExp(
        r'&(#x[0-9a-fA-F]+|#[0-9]+|amp|lt|gt|quot|apos|nbsp|copy|hellip|mdash|ndash);',
        caseSensitive: false,
      ),
      (Match match) {
        final String entity = match.group(1)!;
        const Map<String, String> named = <String, String>{
          'amp': '&',
          'lt': '<',
          'gt': '>',
          'quot': '"',
          'apos': "'",
          'nbsp': ' ',
          'copy': '©',
          'hellip': '…',
          'mdash': '—',
          'ndash': '–',
        };
        final String? replacement = named[entity.toLowerCase()];
        if (replacement != null) return replacement;
        final bool hexadecimal =
            entity.startsWith('#x') || entity.startsWith('#X');
        final int? code = int.tryParse(
          entity.substring(hexadecimal ? 2 : 1),
          radix: hexadecimal ? 16 : 10,
        );
        if (code == null ||
            code <= 0 ||
            code > 0x10FFFF ||
            code >= 0xD800 && code <= 0xDFFF) {
          return match.group(0)!;
        }
        return String.fromCharCode(code);
      },
    );
    return normalizeExtractedText(text);
  }

  static String? xhtmlHeading(String source) {
    try {
      final XmlDocument document = XmlDocument.parse(
        source.replaceAll(RegExp(r'&nbsp;', caseSensitive: false), '&#160;'),
      );
      for (final XmlElement element
          in document.descendants.whereType<XmlElement>()) {
        final String name = element.name.local.toLowerCase();
        if (name == 'h1' || name == 'h2' || name == 'h3' || name == 'title') {
          final String value = normalizeExtractedText(element.innerText);
          if (value.isNotEmpty) return value;
        }
      }
    } on XmlException {
      return null;
    }
    return null;
  }

  static void _writeXmlText(XmlNode node, StringBuffer output) {
    if (node is XmlText || node is XmlCDATA) {
      output.write(node.value);
      return;
    }
    if (node is! XmlElement) {
      for (final XmlNode child in node.children) {
        _writeXmlText(child, output);
      }
      return;
    }
    final String name = node.name.local.toLowerCase();
    if (name == 'script' || name == 'style' || name == 'noscript') return;
    const Set<String> blocks = <String>{
      'p',
      'div',
      'section',
      'article',
      'chapter',
      'h1',
      'h2',
      'h3',
      'h4',
      'h5',
      'h6',
      'li',
      'tr',
      'blockquote',
      'pre',
      'title',
    };
    final bool block = blocks.contains(name);
    if (block || name == 'br') output.write('\n');
    for (final XmlNode child in node.children) {
      _writeXmlText(child, output);
    }
    if (block) output.write('\n');
  }

  static String normalizeExtractedText(String input) {
    final List<String> lines = input
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n')
        .map(
          (String line) =>
              line.replaceAll(RegExp(r'[\t \u00a0\u3000]+'), ' ').trim(),
        )
        .toList(growable: false);
    final StringBuffer output = StringBuffer();
    bool blank = false;
    for (final String line in lines) {
      if (line.isEmpty) {
        if (!blank && output.isNotEmpty) output.write('\n');
        blank = true;
      } else {
        if (output.isNotEmpty && !blank) output.write('\n');
        output.write(line);
        blank = false;
      }
    }
    return output.toString().trim();
  }

  static String decodeWindows1252(List<int> bytes) {
    const Map<int, int> special = <int, int>{
      0x80: 0x20AC,
      0x82: 0x201A,
      0x83: 0x0192,
      0x84: 0x201E,
      0x85: 0x2026,
      0x86: 0x2020,
      0x87: 0x2021,
      0x88: 0x02C6,
      0x89: 0x2030,
      0x8A: 0x0160,
      0x8B: 0x2039,
      0x8C: 0x0152,
      0x8E: 0x017D,
      0x91: 0x2018,
      0x92: 0x2019,
      0x93: 0x201C,
      0x94: 0x201D,
      0x95: 0x2022,
      0x96: 0x2013,
      0x97: 0x2014,
      0x98: 0x02DC,
      0x99: 0x2122,
      0x9A: 0x0161,
      0x9B: 0x203A,
      0x9C: 0x0153,
      0x9E: 0x017E,
      0x9F: 0x0178,
    };
    return String.fromCharCodes(bytes.map((int byte) => special[byte] ?? byte));
  }
}

abstract final class EbookTextProcessor {
  static String clean(String text, List<String> patterns) {
    String result = text;
    for (final String pattern in patterns.take(100)) {
      result = result.replaceAll(_rule(pattern), '');
    }
    return result;
  }

  static String pronunciation(String text, Map<String, String> replacements) {
    String result = text;
    for (final MapEntry<String, String> entry in replacements.entries.take(
      1000,
    )) {
      if (entry.key.isEmpty) continue;
      result = result.replaceAll(entry.key, entry.value);
    }
    return result;
  }

  static void validateCleanupRules(Iterable<String> patterns) {
    for (final String pattern in patterns) {
      _rule(pattern);
    }
  }

  static RegExp _rule(String pattern) {
    if (pattern.length > 2000) {
      throw const FormatException('单条净化规则不能超过 2000 个字符');
    }
    return RegExp(pattern, multiLine: true);
  }
}
