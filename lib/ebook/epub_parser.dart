import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'bounded_output.dart';
import 'ebook_exception.dart';
import 'ebook_models.dart';
import 'ebook_text.dart';

class EpubParser {
  EpubParser({
    this.maxUncompressedBytes = 64 * 1024 * 1024,
    this.maxEntryBytes = 16 * 1024 * 1024,
  });

  final int maxUncompressedBytes;
  final int maxEntryBytes;

  EbookDocument parse(Uint8List bytes, {String fallbackTitle = 'EPUB'}) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (error) {
      throw EbookParseException('EPUB 不是有效的 ZIP 文件：$error');
    }
    if (archive.files.length > 4096) {
      throw const EbookParseException('EPUB 文件条目过多');
    }
    int declaredBytes = 0;
    for (final ArchiveFile file in archive.files) {
      if (file.size < 0) {
        throw const EbookParseException('EPUB 条目大小无效');
      }
      declaredBytes += file.size;
      if (declaredBytes > maxUncompressedBytes) {
        throw const EbookParseException('EPUB 解压后的总大小超过限制');
      }
    }

    final _EpubArchiveReader reader = _EpubArchiveReader(
      archive,
      maxEntryBytes,
      maxUncompressedBytes,
    );
    final String containerSource = reader.readText('META-INF/container.xml');
    final XmlDocument container = _parseXml(containerSource, 'container.xml');
    String? rootPath;
    for (final XmlElement element in _elements(container, 'rootfile')) {
      final String? path = element.getAttribute('full-path');
      if (path != null && path.isNotEmpty) {
        rootPath = _normalizePath(path);
        break;
      }
    }
    if (rootPath == null) {
      throw const EbookParseException('EPUB container.xml 未声明根 OPF 文件');
    }

    final XmlDocument opf = _parseXml(reader.readText(rootPath), '根 OPF');
    String title = '';
    String author = '';
    final Map<String, String> metadata = <String, String>{};
    for (final XmlElement element in opf.descendants.whereType<XmlElement>()) {
      final String name = element.name.local.toLowerCase();
      final String value = EbookText.normalizeExtractedText(element.innerText);
      if (value.isEmpty) continue;
      if (name == 'title' && title.isEmpty) title = value;
      if (name == 'creator' && author.isEmpty) author = value;
      if (name == 'language' || name == 'publisher' || name == 'identifier') {
        metadata.putIfAbsent(name, () => value);
      }
    }

    final Map<String, _ManifestItem> manifest = <String, _ManifestItem>{};
    String? navPath;
    String? ncxPath;
    for (final XmlElement element in _elements(opf, 'item')) {
      final String? id = element.getAttribute('id');
      final String? href = element.getAttribute('href');
      if (id == null || href == null) continue;
      final String path = _resolvePath(rootPath, href);
      final String mediaType = element.getAttribute('media-type') ?? '';
      final _ManifestItem item = _ManifestItem(path, mediaType);
      manifest[id] = item;
      final List<String> properties = (element.getAttribute('properties') ?? '')
          .split(RegExp(r'\s+'));
      if (properties.contains('nav')) navPath = path;
      if (mediaType == 'application/x-dtbncx+xml') ncxPath = path;
    }

    final Map<String, String> tocTitles = <String, String>{};
    if (ncxPath != null && reader.contains(ncxPath)) {
      _readNcxTitles(reader.readText(ncxPath), ncxPath, tocTitles);
    }
    if (navPath != null && reader.contains(navPath)) {
      _readNavTitles(reader.readText(navPath), navPath, tocTitles);
    }

    final List<EbookChapter> chapters = <EbookChapter>[];
    for (final XmlElement itemRef in _elements(opf, 'itemref')) {
      if (itemRef.getAttribute('linear') == 'no') continue;
      final String? idRef = itemRef.getAttribute('idref');
      final _ManifestItem? item = manifest[idRef];
      if (item == null) continue;
      if (!reader.contains(item.path)) {
        throw EbookParseException('EPUB spine 引用的文件不存在：${item.path}');
      }
      final String source = reader.readText(item.path);
      final String text = EbookText.sanitizeXhtml(source);
      if (text.isEmpty) continue;
      final String chapterTitle =
          tocTitles[item.path] ??
          EbookText.xhtmlHeading(source) ??
          '第 ${chapters.length + 1} 章';
      chapters.add(
        EbookChapter(index: chapters.length, title: chapterTitle, text: text),
      );
      if (chapters.length >= 10000) break;
    }
    if (chapters.isEmpty) {
      throw const EbookParseException('EPUB spine 中没有可提取的 XHTML 正文');
    }
    return EbookDocument(
      title: title.isEmpty ? fallbackTitle : title,
      author: author,
      format: EbookFormat.epub,
      chapters: chapters,
      metadata: metadata,
    );
  }

  static void _readNcxTitles(
    String source,
    String ncxPath,
    Map<String, String> output,
  ) {
    final XmlDocument ncx = _parseXml(source, 'NCX 目录');
    for (final XmlElement navPoint in _elements(ncx, 'navPoint')) {
      String? label;
      String? content;
      for (final XmlNode node in navPoint.children) {
        if (node is! XmlElement) continue;
        if (node.name.local.toLowerCase() == 'navlabel' && label == null) {
          for (final XmlElement text in _elements(node, 'text')) {
            label = EbookText.normalizeExtractedText(text.innerText);
            break;
          }
        }
        if (node.name.local.toLowerCase() == 'content') {
          content = node.getAttribute('src');
        }
      }
      if (label != null && label.isNotEmpty && content != null) {
        output.putIfAbsent(_resolvePath(ncxPath, content), () => label!);
      }
    }
  }

  static void _readNavTitles(
    String source,
    String navPath,
    Map<String, String> output,
  ) {
    final XmlDocument nav = _parseXml(source, 'EPUB3 导航');
    for (final XmlElement anchor in _elements(nav, 'a')) {
      final String? href = anchor.getAttribute('href');
      final String label = EbookText.normalizeExtractedText(anchor.innerText);
      if (href != null && label.isNotEmpty) {
        output.putIfAbsent(_resolvePath(navPath, href), () => label);
      }
    }
  }

  static XmlDocument _parseXml(String source, String description) {
    try {
      final String cleaned = source.replaceAll(
        RegExp(r'<!DOCTYPE[^>]*(?:\[[\s\S]*?\]\s*)?>', caseSensitive: false),
        '',
      );
      return XmlDocument.parse(cleaned);
    } on XmlException catch (error) {
      throw EbookParseException('$description XML 无效：${error.message}');
    }
  }

  static Iterable<XmlElement> _elements(XmlNode node, String localName) =>
      node.descendants.whereType<XmlElement>().where(
        (XmlElement element) =>
            element.name.local.toLowerCase() == localName.toLowerCase(),
      );
}

class _ManifestItem {
  const _ManifestItem(this.path, this.mediaType);

  final String path;
  final String mediaType;
}

class _EpubArchiveReader {
  _EpubArchiveReader(this.archive, this.maxEntryBytes, this.remainingBytes) {
    for (final ArchiveFile file in archive.files) {
      if (file.isFile) _files[_normalizePath(file.name)] = file;
    }
  }

  final Archive archive;
  final int maxEntryBytes;
  int remainingBytes;
  final Map<String, ArchiveFile> _files = <String, ArchiveFile>{};

  bool contains(String path) => _files.containsKey(_normalizePath(path));

  String readText(String path) {
    final Uint8List data = readBytes(path);
    try {
      return EbookText.decode(data);
    } on EbookParseException {
      throw EbookParseException('EPUB 条目 $path 不是有效 UTF-8/UTF-16 文本');
    }
  }

  Uint8List readBytes(String path) {
    final String normalized = _normalizePath(path);
    final ArchiveFile? file = _files[normalized];
    if (file == null) throw EbookParseException('EPUB 缺少条目：$normalized');
    final int limit = math.min(maxEntryBytes, remainingBytes);
    if (file.size > limit) {
      throw EbookParseException('EPUB 条目过大：$normalized');
    }
    final BoundedOutputStream output = BoundedOutputStream(limit);
    try {
      // ZipDecoder 的条目先包在 FileContent 中；clear 只清包装缓存，保留原始流，
      // 否则 decompress(output) 不会进入有大小上限的解压路径。
      file.clear();
      file.decompress(output);
    } on EbookParseException {
      rethrow;
    } catch (error) {
      throw EbookParseException('EPUB 条目 $normalized 解压失败：$error');
    }
    final Uint8List result = Uint8List.fromList(output.getBytes());
    if (result.length != file.size) {
      throw EbookParseException(
        'EPUB 条目 $normalized 的实际大小与目录不一致（${result.length}/${file.size}）',
      );
    }
    remainingBytes -= result.length;
    return result;
  }
}

String _resolvePath(String baseFile, String href) {
  String path = href.split('#').first.split('?').first;
  try {
    path = Uri.decodeFull(path);
  } on FormatException {
    throw const EbookParseException('EPUB 内部链接包含无效转义');
  }
  if (path.isEmpty) return _normalizePath(baseFile);
  final int slash = baseFile.lastIndexOf('/');
  final String base = slash < 0 ? '' : baseFile.substring(0, slash + 1);
  return _normalizePath(
    path.startsWith('/') ? path.substring(1) : '$base$path',
  );
}

String _normalizePath(String path) {
  final List<String> parts = <String>[];
  for (final String part in path.replaceAll('\\', '/').split('/')) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (parts.isEmpty) {
        throw const EbookParseException('EPUB 内部路径越过 ZIP 根目录');
      }
      parts.removeLast();
    } else {
      parts.add(part);
    }
  }
  return parts.join('/');
}
