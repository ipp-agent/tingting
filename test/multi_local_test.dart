import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/local_folder_store.dart';
import 'package:tingshu_app/sources/multi_local_source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('多个本地根目录分别生成稳定ID并读取封面', () async {
    final Directory root = await Directory.systemTemp.createTemp(
      'multi_local_',
    );
    addTearDown(() => root.delete(recursive: true));
    for (final String account in <String>['one', 'two']) {
      final Directory book = await Directory(
        '${root.path}/$account/同名书',
      ).create(recursive: true);
      await File('${book.path}/第２集.mp3').writeAsBytes(<int>[2]);
      await File('${book.path}/第１０集.mp3').writeAsBytes(<int>[10]);
      await File('${book.path}/cover.jpg').writeAsBytes(<int>[1]);
    }
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final LocalFolderStore store = LocalFolderStore(prefs);
    for (final String account in <String>['one', 'two']) {
      final String? error = await store.save(
        LocalFolder(
          id: account,
          name: '目录$account',
          path: '${root.path}/$account',
        ),
      );
      expect(error, isNull);
    }

    final MultiLocalSource source = MultiLocalSource(store);
    final List<Book> books = await source.catalog();
    expect(books, hasLength(2));
    expect(books.map((Book book) => book.id).toSet(), hasLength(2));
    expect(
      books.every((Book book) => book.coverUrl.startsWith('file:')),
      isTrue,
    );
    expect(books.first.chapters.first.title, '第２集.mp3');

    final List<Book> filtered = await source.catalog(category: '目录two');
    expect(filtered.single.author, '目录two');
    final Playable playable = await source.resolve(
      books.first,
      books.first.chapters.first,
    );
    expect(playable.url, startsWith('file:'));
  });
}
