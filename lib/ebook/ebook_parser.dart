import 'dart:typed_data';

import 'ebook_exception.dart';
import 'ebook_models.dart';
import 'ebook_text.dart';
import 'epub_parser.dart';
import 'mobi_parser.dart';
import 'pdf_parser.dart';

class EbookParser {
  EbookParser({
    this.maxInputBytes = 128 * 1024 * 1024,
    this.maxOutputCharacters = 20 * 1024 * 1024,
    EpubParser? epubParser,
    MobiParser? mobiParser,
    PdfParser? pdfParser,
  }) : _epubParser = epubParser ?? EpubParser(),
       _mobiParser = mobiParser ?? MobiParser(),
       _pdfParser = pdfParser ?? PdfParser();

  final int maxInputBytes;
  final int maxOutputCharacters;
  final EpubParser _epubParser;
  final MobiParser _mobiParser;
  final PdfParser _pdfParser;

  EbookDocument parse(
    Uint8List bytes,
    String fileName, {
    String? title,
    String? chapterPattern,
    String? encoding,
    EbookCharsetDecoder? charsetDecoder,
  }) {
    if (bytes.isEmpty) throw const EbookParseException('文件为空');
    if (bytes.length > maxInputBytes) {
      throw EbookParseException('文件超过 $maxInputBytes 字节的安全限制');
    }
    final EbookFormat format;
    try {
      format = EbookFormatInfo.fromExtension(fileName);
    } on ArgumentError {
      throw const EbookParseException('仅支持 TXT、EPUB、PDF、MOBI、AZW、AZW3');
    }
    final String fallbackTitle = _fallbackTitle(fileName);
    final EbookDocument document = switch (format) {
      EbookFormat.txt => parseTxt(
        bytes,
        title: title ?? fallbackTitle,
        chapterPattern: chapterPattern,
        encoding: encoding,
        charsetDecoder: charsetDecoder,
      ),
      EbookFormat.epub => _epubParser.parse(
        bytes,
        fallbackTitle: title ?? fallbackTitle,
      ),
      EbookFormat.mobi ||
      EbookFormat.azw ||
      EbookFormat.azw3 => _mobiParser.parse(
        bytes,
        format,
        fallbackTitle: title ?? fallbackTitle,
        chapterPattern: chapterPattern,
      ),
      EbookFormat.pdf => _pdfParser.parse(
        bytes,
        fallbackTitle: title ?? fallbackTitle,
        chapterPattern: chapterPattern,
      ),
    };
    int characters = 0;
    for (final EbookChapter chapter in document.chapters) {
      characters += chapter.text.length + chapter.title.length;
      if (characters > maxOutputCharacters) {
        throw const EbookParseException('提取出的正文超过安全字符数限制');
      }
    }
    return document;
  }

  EbookDocument parseTxt(
    Uint8List bytes, {
    String title = 'TXT',
    String? chapterPattern,
    String? encoding,
    EbookCharsetDecoder? charsetDecoder,
  }) {
    final String text = EbookText.decode(
      bytes,
      encoding: encoding,
      charsetDecoder: charsetDecoder,
    );
    if (text.trim().isEmpty) throw const EbookParseException('TXT 没有正文');
    return EbookDocument(
      title: title,
      author: '',
      format: EbookFormat.txt,
      chapters: EbookText.splitChapters(text, chapterPattern: chapterPattern),
    );
  }

  static String _fallbackTitle(String fileName) {
    final String name = fileName.replaceAll('\\', '/').split('/').last;
    final int dot = name.lastIndexOf('.');
    final String title = dot <= 0 ? name : name.substring(0, dot);
    return title.trim().isEmpty ? '未命名电子书' : title.trim();
  }
}
