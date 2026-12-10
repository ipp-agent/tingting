// ignore_for_file: avoid_print

import 'package:flutter_test/flutter_test.dart';
import 'package:tingshu_app/sources/archive_source.dart';
import 'package:tingshu_app/sources/librivox_source.dart';
import 'package:tingshu_app/sources/missevan_source.dart';
import 'package:tingshu_app/sources/qtfm_source.dart';

/// 端到端：真实调用公开接口。需要网络。
/// 用 `flutter test tools/e2e_check.dart` 单独运行。
void main() {
  test('蜻蜓FM真实接口', () async {
    final qtfm = QtfmSource();
    final books = await qtfm.search('三国');
    print('蜻蜓FM搜索: ${books.length} 条');
    for (final b in books.take(2)) {
      print('  - ${b.title} | ${b.author}');
    }
    expect(books, isNotEmpty);
    final detailed = await qtfm.detail(books.first);
    print('  目录: ${detailed.chapters.length} 集');
    expect(detailed.chapters, isNotEmpty);
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('猫耳FM真实接口', () async {
    final ms = MissevanSource();
    final books = await ms.search('三国');
    print('猫耳FM搜索: ${books.length} 条');
    for (final b in books.take(2)) {
      print('  - ${b.title} | ${b.description.split('\n').first}');
    }
    expect(books, isNotEmpty);
    final detailed = await ms.detail(books.first);
    print('  目录: ${detailed.chapters.length} 集');
    expect(detailed.chapters, isNotEmpty);
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('LibriVox真实接口', () async {
    final lv = LibriVoxSource();
    final books = await lv.search('pride');
    print('LibriVox搜索: ${books.length} 本');
    for (final b in books.take(2)) {
      print('  - ${b.title} | ${b.author}');
    }
    expect(books, isNotEmpty);
    final detailed = await lv.detail(books.first);
    print('  分段: ${detailed.chapters.length} 段');
    expect(detailed.chapters, isNotEmpty);
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('Internet Archive 真实接口（部分网络到 archive.org 不通，跳过即可）', () async {
    final archive = ArchiveSource();
    final books = await archive.search('pride prejudice');
    print('Internet Archive 搜索: ${books.length} 本');
    for (final b in books.take(2)) {
      print('  - ${b.title} | ${b.author}');
    }
    if (books.isEmpty) return;
    final detailed = await archive.detail(books.first);
    print('  章节: ${detailed.chapters.length} 个 MP3');
    expect(detailed.chapters, isNotEmpty);
  }, timeout: const Timeout(Duration(seconds: 60)));
}
