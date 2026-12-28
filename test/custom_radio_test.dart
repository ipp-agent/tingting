import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/radio_store.dart';
import 'package:tingshu_app/sources/custom_radio_source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('自定义电台持久化并按分类生成直播书籍', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final CustomRadioStore store = CustomRadioStore(prefs);
    final RadioStation station = store.create(
      name: '测试电台',
      url: 'https://example.com/live.m3u8',
      category: '新闻',
    );
    expect(await store.save(station), isNull);

    final CustomRadioSource source = CustomRadioSource(store);
    final List<Book> books = await source.catalog(category: '新闻');
    expect(books, hasLength(1));
    expect(books.single.extra['live'], isTrue);
    expect(source.categories, contains('新闻'));
    final Playable playable = await source.resolve(
      books.single,
      books.single.chapters.single,
    );
    expect(playable.live, isTrue);

    final CustomRadioStore restored = CustomRadioStore(prefs);
    expect(restored.stations.single.name, '测试电台');
    await restored.delete(station.id);
    expect(restored.stations, isEmpty);
  });

  test('拒绝空名称和非网络地址', () async {
    final CustomRadioStore store = CustomRadioStore();
    expect(
      await store.save(store.create(name: '', url: 'https://example.com/live')),
      isNotNull,
    );
    expect(
      await store.save(store.create(name: '本地文件', url: 'file:///tmp/a.mp3')),
      isNotNull,
    );
  });
}
