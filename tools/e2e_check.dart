// ignore_for_file: avoid_print

import 'package:flutter_test/flutter_test.dart';
import 'package:tingshu_app/sources/kuwo_source.dart';
import 'package:tingshu_app/sources/librivox_source.dart';
import 'package:tingshu_app/sources/missevan_source.dart';
import 'package:tingshu_app/sources/netease_radio_source.dart';
import 'package:tingshu_app/sources/qtfm_source.dart';
import 'package:tingshu_app/sources/ximalaya_source.dart';

/// 端到端：真实调用公开接口。需要网络。
/// 用 `flutter test tools/e2e_check.dart` 单独运行。
void main() {
  test('喜马拉雅真实接口', () async {
    final xm = XimalayaSource();
    final books = await xm.search('三国');
    print('喜马拉雅搜索: ${books.length} 条');
    for (final b in books.take(2)) {
      print('  - ${b.title} | ${b.author} | tracks=${b.extra['trackCount']}');
    }
    if (books.isNotEmpty) {
      final detailed = await xm.detail(books.first);
      print('目录: ${detailed.chapters.length} 集');
      if (detailed.chapters.isNotEmpty) {
        print('  首集: ${detailed.chapters.first.title}');
      }
    }
    expect(books, isNotEmpty);
  }, timeout: const Timeout(Duration(seconds: 40)));

  test('酷我真实接口', () async {
    final kw = KuwoSource();
    final books = await kw.search('三国');
    print('酷我搜索: ${books.length} 条');
    for (final b in books.take(2)) {
      print('  - ${b.title}');
    }
    expect(books, isNotEmpty);
  }, timeout: const Timeout(Duration(seconds: 40)));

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

  test('网易云电台真实接口', () async {
    final ne = NeteaseRadioSource();
    final books = await ne.search('有声书');
    print('网易云电台搜索: ${books.length} 条');
    for (final b in books.take(2)) {
      print('  - ${b.title} | ${b.author}');
    }
    expect(books, isNotEmpty);
  }, timeout: const Timeout(Duration(seconds: 40)));
}
