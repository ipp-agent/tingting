import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/audio_cache.dart';
import 'package:tingshu_app/ui/cache_page.dart';

void main() {
  late Directory temp;
  late HttpServer server;
  late String baseUrl;

  final List<int> payload = List<int>.generate(64 * 1024, (int i) => i % 251);

  setUpAll(() async {
    // flutter_test 默认把 HttpClient 换成假实现，这里要打真实的本机端口。
    HttpOverrides.global = null;
    temp = await Directory.systemTemp.createTemp('tingshu_cache_test_');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://127.0.0.1:${server.port}';
    server.listen((HttpRequest request) async {
      request.response.headers.contentType = ContentType('audio', 'mpeg');
      request.response.contentLength = payload.length;
      request.response.add(payload);
      await request.response.close();
    });
  });

  tearDownAll(() async {
    await server.close(force: true);
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  Future<AudioCache> newCache() async {
    final Directory dir = await Directory.systemTemp.createTemp(
      'tingshu_cache_case_',
    );
    addTearDown(() async {
      if (dir.existsSync()) await dir.delete(recursive: true);
    });
    return AudioCache.create(root: dir);
  }

  final Book book = Book.create(
    sourceId: 'demo',
    rawId: 'b1',
    title: '测试书',
    coverUrl: 'https://example.com/c.jpg',
  );
  final Chapter chapter = const Chapter(id: 'c1', title: '第 1 集');

  test('缓存一集后能读到本地文件', () async {
    final AudioCache cache = await newCache();
    expect(cache.isEmpty, isTrue);

    double last = 0;
    final bool ok = await cache.save(
      book,
      chapter,
      Playable(kind: PlayableKind.audio, url: '$baseUrl/a.mp3'),
      onProgress: (double value) => last = value,
    );

    expect(ok, isTrue);
    expect(last, 1.0);
    expect(cache.has(book.id, chapter.id), isTrue);
    final String? path = cache.pathOf(book.id, chapter.id);
    expect(path, isNotNull);
    expect(File(path!).lengthSync(), payload.length);
    expect(cache.totalBytes, payload.length);

    final List<CachedBook> books = cache.books;
    expect(books, hasLength(1));
    expect(books.single.title, '测试书');
    expect(books.single.chapters.single.title, '第 1 集');
  });

  test('重复缓存直接返回，不会重复下载', () async {
    final AudioCache cache = await newCache();
    await cache.save(
      book,
      chapter,
      Playable(kind: PlayableKind.audio, url: '$baseUrl/a.mp3'),
    );
    final bool again = await cache.save(
      book,
      chapter,
      Playable(kind: PlayableKind.audio, url: '$baseUrl/a.mp3'),
    );
    expect(again, isTrue);
    expect(cache.books.single.chapters, hasLength(1));
  });

  test('直播与 HLS 不缓存', () async {
    final AudioCache cache = await newCache();
    expect(
      await cache.save(
        book,
        const Chapter(id: 'live', title: '直播'),
        const Playable(
          kind: PlayableKind.audio,
          url: 'https://example.com/live.mp3',
          live: true,
        ),
      ),
      isFalse,
    );
    expect(
      await cache.save(
        book,
        const Chapter(id: 'hls', title: '切片'),
        const Playable(
          kind: PlayableKind.audio,
          url: 'https://example.com/list.m3u8',
        ),
      ),
      isFalse,
    );
    expect(cache.isEmpty, isTrue);
  });

  test('删除与清空会同时删掉文件', () async {
    final AudioCache cache = await newCache();
    await cache.save(
      book,
      chapter,
      Playable(kind: PlayableKind.audio, url: '$baseUrl/a.mp3'),
    );
    final String path = cache.pathOf(book.id, chapter.id)!;

    await cache.removeChapter(book.id, chapter.id);
    expect(cache.has(book.id, chapter.id), isFalse);
    expect(File(path).existsSync(), isFalse);

    await cache.save(
      book,
      chapter,
      Playable(kind: PlayableKind.audio, url: '$baseUrl/a.mp3'),
    );
    await cache.clear();
    expect(cache.isEmpty, isTrue);
    expect(File(path).existsSync(), isFalse);
  });

  test('索引能持久化并在新实例里恢复', () async {
    final Directory dir = await Directory.systemTemp.createTemp(
      'tingshu_cache_persist_',
    );
    addTearDown(() async {
      if (dir.existsSync()) await dir.delete(recursive: true);
    });
    final AudioCache cache = await AudioCache.create(root: dir);
    await cache.save(
      book,
      chapter,
      Playable(kind: PlayableKind.audio, url: '$baseUrl/a.mp3'),
    );
    final AudioCache reopened = await AudioCache.create(root: dir);
    expect(reopened.has(book.id, chapter.id), isTrue);
    expect(reopened.books.single.title, '测试书');
  });

  test('体积格式化', () {
    expect(formatBytes(0), '0 B');
    expect(formatBytes(512), '512 B');
    expect(formatBytes(1536), '1.5 KB');
    expect(formatBytes(5 * 1024 * 1024), '5.0 MB');
  });
}
