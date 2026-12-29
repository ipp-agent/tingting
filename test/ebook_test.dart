import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tingshu_app/ebook/ebook_exception.dart';
import 'package:tingshu_app/ebook/ebook_models.dart';
import 'package:tingshu_app/ebook/ebook_parser.dart';
import 'package:tingshu_app/ebook/ebook_store.dart';
import 'package:tingshu_app/ebook/ebook_text.dart';
import 'package:tingshu_app/ebook/mobi_parser.dart';
import 'package:tingshu_app/ebook/tts_service.dart';
import 'package:tingshu_app/ui/ebook_library_page.dart';

void main() {
  group('TXT', () {
    test('UTF-8 自动分章并保留前言', () {
      final EbookDocument document = EbookParser().parse(
        Uint8List.fromList(utf8.encode('简介\n第一章 开始\n甲\n第二章 继续\n乙')),
        'book.txt',
      );
      expect(document.title, 'book');
      expect(
        document.chapters.map((EbookChapter chapter) => chapter.title),
        <String>['前言', '第一章 开始', '第二章 继续'],
      );
      expect(document.chapters[1].text, '甲');
      expect(document.chapters[2].text, '乙');
    });

    test('UTF-16LE/BE BOM 与自定义分章', () {
      final String source = '## 上\n甲\n## 下\n乙';
      final List<int> units = source.codeUnits;
      final Uint8List little = Uint8List(2 + units.length * 2);
      little[0] = 0xFF;
      little[1] = 0xFE;
      final Uint8List big = Uint8List(2 + units.length * 2);
      big[0] = 0xFE;
      big[1] = 0xFF;
      for (int index = 0; index < units.length; index += 1) {
        little[2 + index * 2] = units[index] & 0xFF;
        little[3 + index * 2] = units[index] >> 8;
        big[2 + index * 2] = units[index] >> 8;
        big[3 + index * 2] = units[index] & 0xFF;
      }
      for (final Uint8List bytes in <Uint8List>[little, big]) {
        final EbookDocument document = EbookParser().parse(
          bytes,
          'utf16.txt',
          chapterPattern: r'^## .+$',
        );
        expect(document.chapters.length, 2);
        expect(document.chapters.last.text, '乙');
      }
    });

    test('可注入其他字符集解码器', () {
      String? requested;
      final EbookDocument document = EbookParser().parse(
        Uint8List.fromList(<int>[0xD5, 0xC5]),
        'legacy.txt',
        encoding: 'GB18030',
        charsetDecoder: (Uint8List bytes, String encoding) {
          requested = encoding;
          return '正文';
        },
      );
      expect(requested, 'gb18030');
      expect(document.text, '正文');
      expect(
        () => EbookParser().parse(
          Uint8List.fromList(<int>[0xD5, 0xC5]),
          'legacy.txt',
          encoding: 'gb18030',
        ),
        throwsA(isA<EbookParseException>()),
      );
    });

    test('净化和发音替换互不改写规则', () {
      const String source = '正文\n广告：点击\n第二行';
      final String cleaned = EbookTextProcessor.clean(source, <String>[
        r'^广告.*$',
      ]);
      expect(cleaned, '正文\n\n第二行');
      expect(
        EbookTextProcessor.pronunciation(cleaned, <String, String>{
          '正文': '证文',
          '第二': '第贰',
        }),
        '证文\n\n第贰行',
      );
    });

    test('畸形输入和大小限制给出可读异常', () {
      expect(
        () => EbookParser(maxInputBytes: 2).parse(Uint8List(3), 'a.txt'),
        throwsA(isA<EbookParseException>()),
      );
      expect(
        () => EbookParser().parse(Uint8List.fromList(<int>[0xFF]), 'bad.txt'),
        throwsA(isA<EbookParseException>()),
      );
      expect(
        () => EbookParser().parse(
          Uint8List.fromList(utf8.encode('x')),
          'bad.docx',
        ),
        throwsA(isA<EbookParseException>()),
      );
    });
  });

  group('EPUB', () {
    test('从 ZIP container、OPF、spine 与 NCX 提取正文和目录标题', () {
      final Uint8List bytes = _epubZip();
      final EbookDocument document = EbookParser().parse(bytes, 'sample.epub');
      expect(document.title, '测试书');
      expect(document.author, '作者甲');
      expect(document.chapters.length, 2);
      expect(document.chapters[0].title, '序章');
      expect(document.chapters[0].text, contains('第一行'));
      expect(document.chapters[0].text, isNot(contains('脚本')));
      expect(document.chapters[0].text, isNot(contains('<p>')));
      expect(document.chapters[1].title, '第二章');
    });

    test('损坏 ZIP 明确失败', () {
      expect(
        () => EbookParser().parse(
          Uint8List.fromList(ascii.encode('not zip')),
          'bad.epub',
        ),
        throwsA(isA<EbookParseException>()),
      );
    });
  });

  group('MOBI / PalmDOC', () {
    test('PalmDOC 字面量、回引用和压缩空格', () {
      final Uint8List compressed = Uint8List.fromList(<int>[
        3,
        0x61,
        0x62,
        0x63,
        0x80,
        0x1B,
        0xC1,
      ]);
      expect(
        ascii.decode(MobiParser.decompressPalmDoc(compressed)),
        'abcabcabc A',
      );
      expect(
        () =>
            MobiParser.decompressPalmDoc(Uint8List.fromList(<int>[0x80, 0x18])),
        throwsA(isA<EbookParseException>()),
      );
    });

    test('容错净化 MOBI 常见未闭合 HTML', () {
      final String text = EbookText.sanitizeMobiHtml(
        '<html><body><h1>第一章 开始</h1><p>甲&nbsp;乙<p>丙<br>丁<script>忽略</script></body></html>',
      );
      expect(text, contains('甲 乙'));
      expect(text, contains('丙\n丁'));
      expect(text, isNot(contains('忽略')));
      expect(text, isNot(contains('<p>')));
    });

    test('未加密 KF8 记录、EXTH 作者和正文可解析', () {
      final EbookDocument document = EbookParser().parse(
        _mobi(),
        'sample.azw3',
      );
      expect(document.format, EbookFormat.azw3);
      expect(document.title, '示例电子书');
      expect(document.author, '某个作者');
      expect(document.metadata['mobiVersion'], '8');
      expect(document.chapters.length, 2);
      expect(document.chapters.first.text, '正文。');
    });

    test('加密标志明确拒绝', () {
      expect(
        () => EbookParser().parse(_mobi(encrypted: true), 'locked.azw'),
        throwsA(
          isA<EbookParseException>().having(
            (EbookParseException error) => error.message,
            'message',
            contains('DRM'),
          ),
        ),
      );
    });
  });

  group('PDF', () {
    test('普通内容流提取 Tj、TJ 与转义字符串', () {
      const String content =
          r'BT /F1 12 Tf (A\(B\)) Tj [(Hello) -250 (World)] TJ ET';
      final EbookDocument document = EbookParser().parse(
        _pdf(content),
        'simple.pdf',
      );
      expect(document.text, contains('A(B)'));
      expect(document.text, contains('Hello World'));
    });

    test('FlateDecode 内容流', () {
      const String content = 'BT (Compressed PDF) Tj ET';
      final EbookDocument document = EbookParser().parse(
        _pdf(content, compress: true),
        'compressed.pdf',
      );
      expect(document.text, 'Compressed PDF');
    });

    test('扫描件、复杂字体和坏文件不会假装成功', () {
      expect(
        () => EbookParser().parse(_pdf('BT /F1 12 Tf ET'), 'scan.pdf'),
        throwsA(isA<EbookParseException>()),
      );
      expect(
        () => EbookParser().parse(
          _pdf('BT (x) Tj ET', extraDictionary: '/ToUnicode 9 0 R'),
          'font.pdf',
        ),
        throwsA(
          isA<EbookParseException>().having(
            (EbookParseException error) => error.message,
            'message',
            contains('字体映射'),
          ),
        ),
      );
      expect(
        () => EbookParser().parse(
          Uint8List.fromList(ascii.encode('plain')),
          'bad.pdf',
        ),
        throwsA(isA<EbookParseException>()),
      );
    });
  });

  group('EbookStore', () {
    late Directory temporary;

    setUp(() async {
      temporary = await Directory.systemTemp.createTemp('ebook-store-test');
    });

    tearDown(() async {
      if (await temporary.exists()) await temporary.delete(recursive: true);
    });

    test('导入复制、设置/位置序列化、重载和删除', () async {
      final File source = File('${temporary.path}/source.txt');
      await source.writeAsString('## 一\n甲\n## 二\n乙');
      final EbookStore store = EbookStore(directory: temporary);
      final EbookBook imported = await store.importFile(
        source.path,
        chapterPattern: r'^## .+$',
      );
      expect(await source.exists(), isTrue);
      expect(imported.path, isNot(source.path));
      expect(await File(imported.path).exists(), isTrue);
      const EbookSettings settings = EbookSettings(
        speechRate: 0.8,
        voiceName: 'voice-a',
        voiceLocale: 'zh-CN',
        cleanupPatterns: <String>['广告'],
        pronunciationReplacements: <String, String>{'甲': '假'},
        chapterPattern: r'^## .+$',
      );
      await store.updateSettings(imported.id, settings);
      await store.savePosition(
        imported.id,
        const EbookPosition(
          chapterIndex: 1,
          segmentIndex: 2,
          characterOffset: 9,
        ),
      );

      final EbookStore reloaded = EbookStore(directory: temporary);
      await reloaded.initialize();
      expect(reloaded.books, hasLength(1));
      final EbookBook restored = reloaded.books.single;
      expect(restored.title, 'source');
      expect(restored.position.segmentIndex, 2);
      expect(restored.settings.voiceName, 'voice-a');
      expect(restored.settings.pronunciationReplacements['甲'], '假');
      final EbookDocument opened = await reloaded.openBook(restored);
      expect(opened.chapters.length, 2);

      await reloaded.deleteBook(restored.id);
      expect(reloaded.books, isEmpty);
      expect(await File(imported.path).exists(), isFalse);
      expect(await source.exists(), isTrue);
    });
  });

  group('TtsService', () {
    test('按标点分段且不超过 utterance 限制', () {
      final String text =
          '${List<String>.filled(50, '甲').join()}。${List<String>.filled(80, '乙').join()}';
      final List<TtsSegment> segments = TtsService.segmentText(
        text,
        maxLength: 64,
      );
      expect(segments.length, greaterThan(1));
      expect(
        segments.every((TtsSegment segment) => segment.text.length <= 64),
        isTrue,
      );
      expect(segments.first.text.endsWith('。'), isTrue);
    });

    test('假引擎验证播放、自动下一段、结束与配置', () async {
      final _FakeTtsEngine engine = _FakeTtsEngine();
      final TtsService service = TtsService(engine: engine);
      addTearDown(service.dispose);
      int finished = 0;
      final List<int> positions = <int>[];
      service.onFinished = () => finished += 1;
      service.onProgress = (TtsPlaybackProgress progress) =>
          positions.add(progress.characterOffset);
      final String text = '${List<String>.filled(2999, '一').join()}。第二段';
      await service.loadText(text);
      await service.configure(
        speechRate: 0.7,
        voiceName: 'v',
        voiceLocale: 'zh-CN',
      );
      await service.play();
      expect(engine.spoken, hasLength(1));
      expect(engine.rate, 0.7);
      expect(engine.voiceName, 'v');
      engine.complete();
      expect(service.currentSegmentIndex, 1);
      expect(engine.spoken, hasLength(2));
      engine.complete();
      expect(finished, 1);
      expect(service.isPlaying, isFalse);
      expect(service.progress, 1);
      expect(positions, isNotEmpty);
    });

    test('暂停、点段跳转和停止保留可续播位置', () async {
      final _FakeTtsEngine engine = _FakeTtsEngine();
      final TtsService service = TtsService(engine: engine);
      addTearDown(service.dispose);
      final String text = '${List<String>.filled(2999, '一').join()}。第二段';
      await service.loadText(text);
      await service.play();
      await service.pause();
      expect(service.isPaused, isTrue);
      await service.jumpTo(1);
      expect(service.currentSegmentIndex, 1);
      await service.stop();
      expect(service.currentSegmentIndex, 1);
      expect(service.isPlaying, isFalse);
    });
  });

  testWidgets('书架预览构造不触平台且小屏无溢出', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final TtsService tts = TtsService(engine: _FakeTtsEngine());
    addTearDown(tts.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: EbookLibraryPage(store: EbookStore(), tts: tts),
      ),
    );
    expect(find.text('电子书书架'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Uint8List _epubZip() {
  final Archive archive = Archive();
  final Map<String, String> files = <String, String>{
    'mimetype': 'application/epub+zip',
    'META-INF/container.xml': '''<?xml version="1.0" encoding="UTF-8"?>
<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0">
<rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
</container>''',
    'OEBPS/content.opf': '''<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="id">
<metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>测试书</dc:title><dc:creator>作者甲</dc:creator><dc:language>zh-CN</dc:language></metadata>
<manifest><item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/><item id="c1" href="c1.xhtml" media-type="application/xhtml+xml"/><item id="c2" href="c2.xhtml" media-type="application/xhtml+xml"/></manifest>
<spine toc="ncx"><itemref idref="c1"/><itemref idref="c2"/></spine></package>''',
    'OEBPS/toc.ncx':
        '''<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/"><navMap>
<navPoint id="n1"><navLabel><text>序章</text></navLabel><content src="c1.xhtml"/></navPoint>
<navPoint id="n2"><navLabel><text>第二章</text></navLabel><content src="c2.xhtml#start"/></navPoint>
</navMap></ncx>''',
    'OEBPS/c1.xhtml':
        '''<html xmlns="http://www.w3.org/1999/xhtml"><head><title>第一章</title><style>p { color: red; }</style></head><body><h1>第一章</h1><p>第一行</p><p>第二行&nbsp;结束</p><script>脚本</script></body></html>''',
    'OEBPS/c2.xhtml':
        '''<html xmlns="http://www.w3.org/1999/xhtml"><body><h1 id="start">第二章</h1><div>后文</div></body></html>''',
  };
  files.forEach((String path, String source) {
    final Uint8List bytes = Uint8List.fromList(utf8.encode(source));
    archive.addFile(ArchiveFile(path, bytes.length, bytes));
  });
  return Uint8List.fromList(ZipEncoder().encode(archive)!);
}

Uint8List _mobi({bool encrypted = false}) {
  final Uint8List title = Uint8List.fromList(utf8.encode('示例电子书'));
  final Uint8List author = Uint8List.fromList(utf8.encode('某个作者'));
  final Uint8List text = Uint8List.fromList(
    utf8.encode('第一章 开始\n正文。\n第二章 继续\n结束。'),
  );
  const int mobiEnd = 16 + 232;
  final int exthLength = 12 + 8 + author.length;
  final int nameOffset = mobiEnd + exthLength;
  final Uint8List first = Uint8List(nameOffset + title.length);
  _setU16(first, 0, 2);
  _setU32(first, 4, text.length);
  _setU16(first, 8, 1);
  _setU16(first, 10, 4096);
  _setU16(first, 12, encrypted ? 1 : 0);
  first.setRange(16, 20, ascii.encode('MOBI'));
  _setU32(first, 20, 232);
  _setU32(first, 24, 2);
  _setU32(first, 28, 65001);
  _setU32(first, 36, 8);
  _setU32(first, 16 + 80, title.length);
  _setU32(first, 16 + 84, nameOffset);
  _setU32(first, 16 + 128, 0x40);
  first.setRange(mobiEnd, mobiEnd + 4, ascii.encode('EXTH'));
  _setU32(first, mobiEnd + 4, exthLength);
  _setU32(first, mobiEnd + 8, 1);
  _setU32(first, mobiEnd + 12, 100);
  _setU32(first, mobiEnd + 16, 8 + author.length);
  first.setRange(mobiEnd + 20, mobiEnd + 20 + author.length, author);
  first.setRange(nameOffset, nameOffset + title.length, title);
  final Uint8List body = _palmDocLiterals(text);
  const int dataStart = 78 + 2 * 8;
  final Uint8List bytes = Uint8List(dataStart + first.length + body.length);
  bytes.setRange(0, 9, ascii.encode('Test book'));
  _setU16(bytes, 76, 2);
  _setU32(bytes, 78, dataStart);
  _setU32(bytes, 86, dataStart + first.length);
  bytes.setRange(dataStart, dataStart + first.length, first);
  bytes.setRange(dataStart + first.length, bytes.length, body);
  return bytes;
}

Uint8List _palmDocLiterals(Uint8List source) {
  final BytesBuilder output = BytesBuilder();
  for (int start = 0; start < source.length; start += 8) {
    final int end = start + 8 < source.length ? start + 8 : source.length;
    output.addByte(end - start);
    output.add(Uint8List.sublistView(source, start, end));
  }
  return output.takeBytes();
}

Uint8List _pdf(
  String content, {
  bool compress = false,
  String extraDictionary = '',
}) {
  final Uint8List raw = Uint8List.fromList(latin1.encode(content));
  final Uint8List stream = compress
      ? Uint8List.fromList(ZLibEncoder().encode(raw))
      : raw;
  final String filter = compress ? ' /Filter /FlateDecode' : '';
  final BytesBuilder output = BytesBuilder();
  output.add(
    ascii.encode(
      '%PDF-1.4\n1 0 obj\n<< /Length ${stream.length}$filter $extraDictionary >>\nstream\n',
    ),
  );
  output.add(stream);
  output.add(
    ascii.encode('\nendstream\nendobj\ntrailer\n<< /Root 1 0 R >>\n%%EOF'),
  );
  return output.takeBytes();
}

void _setU16(Uint8List bytes, int offset, int value) {
  bytes[offset] = (value >> 8) & 0xFF;
  bytes[offset + 1] = value & 0xFF;
}

void _setU32(Uint8List bytes, int offset, int value) {
  bytes[offset] = (value >> 24) & 0xFF;
  bytes[offset + 1] = (value >> 16) & 0xFF;
  bytes[offset + 2] = (value >> 8) & 0xFF;
  bytes[offset + 3] = value & 0xFF;
}

class _FakeTtsEngine implements EbookTtsEngine {
  final List<String> spoken = <String>[];
  double? rate;
  String? voiceName;
  String? voiceLocale;
  void Function() _completion = () {};
  void Function(String message) _error = (String message) {};

  void complete() => _completion();

  void fail(String message) => _error(message);

  @override
  void setCompletionHandler(void Function() handler) => _completion = handler;

  @override
  void setErrorHandler(void Function(String message) handler) =>
      _error = handler;

  @override
  Future<void> prepare() async {}

  @override
  Future<void> speak(String text) async => spoken.add(text);

  @override
  Future<void> pause() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> setSpeechRate(double value) async => rate = value;

  @override
  Future<void> setVoice(String? name, String? locale) async {
    voiceName = name;
    voiceLocale = locale;
  }
}
