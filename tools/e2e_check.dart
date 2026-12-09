import 'package:flutter_test/flutter_test.dart';
import 'package:tingshu_app/sources/kuwo_source.dart';
import 'package:tingshu_app/sources/ximalaya_source.dart';

/// 端到端：真实调用公开接口。需要网络。
/// 用 `flutter test test/e2e_manual_test.dart` 单独运行。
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
}
