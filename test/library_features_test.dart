import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/library_store.dart';

Book _book({String rawId = 'book-1', String title = '测试专辑'}) => Book.create(
  sourceId: 'demo',
  rawId: rawId,
  title: title,
  author: '原作者',
  category: '原分类',
  chapters: const <Chapter>[
    Chapter(id: 'c1', title: '第一集', duration: Duration(minutes: 10)),
    Chapter(id: 'c2', title: '第二集', duration: Duration(minutes: 12)),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefs = await SharedPreferences.getInstance();
  });

  group('逐集进度', () {
    test('每集位置独立保存，最近收听仍指向最后播放的一集', () {
      final LibraryStore store = LibraryStore(prefs);
      final Book book = _book();
      store.saveProgress(book, book.chapters[0], const Duration(seconds: 90));
      store.saveProgress(book, book.chapters[1], const Duration(seconds: 150));
      store.saveProgress(book, book.chapters[0], const Duration(seconds: 120));
      store.flush();

      expect(store.entryFor(book.id)!.chapterId, 'c1');
      expect(store.positionFor(book.id, 'c1'), const Duration(seconds: 120));
      expect(store.positionFor(book.id, 'c2'), const Duration(seconds: 150));
      expect(store.positionFor(book.id, 'missing'), Duration.zero);
      expect(store.chapterProgress(book.id, 'c2')!.chapterTitle, '第二集');
      expect(
        store.chapterProgress(book.id, 'c2')!.progress,
        closeTo(150 / (12 * 60), 1e-9),
      );

      final LibraryStore reloaded = LibraryStore(prefs);
      expect(reloaded.entryFor(book.id)!.chapterId, 'c1');
      expect(reloaded.positionFor(book.id, 'c1'), const Duration(seconds: 120));
      expect(reloaded.positionFor(book.id, 'c2'), const Duration(seconds: 150));
      expect(reloaded.chapterProgress(book.id, 'c1')!.updatedAt, isNotNull);
    });

    test('删除单本和清空历史会同步清理逐集位置', () {
      final LibraryStore store = LibraryStore(prefs);
      final Book first = _book();
      final Book second = _book(rawId: 'book-2', title: '另一本书');
      store.saveProgress(first, first.chapters[0], const Duration(seconds: 20));
      store.saveProgress(
        second,
        second.chapters[1],
        const Duration(seconds: 30),
      );

      store.removeHistory(first.id);
      expect(store.entryFor(first.id), isNull);
      expect(store.chapterProgress(first.id, 'c1'), isNull);
      expect(store.positionFor(second.id, 'c2'), const Duration(seconds: 30));

      store.clearHistory();
      expect(store.history, isEmpty);
      expect(store.chapterProgress(second.id, 'c2'), isNull);

      final LibraryStore reloaded = LibraryStore(prefs);
      expect(reloaded.positionFor(first.id, 'c1'), Duration.zero);
      expect(reloaded.positionFor(second.id, 'c2'), Duration.zero);
    });

    test('旧版最近收听记录会迁移为可查询的逐集进度', () async {
      final Book book = _book();
      SharedPreferences.setMockInitialValues(<String, Object>{
        'history_v1': jsonEncode(<String, dynamic>{
          book.id: <String, dynamic>{
            'book': book.toJson(),
            'chapterId': 'c2',
            'positionMs': const Duration(seconds: 75).inMilliseconds,
            'updatedAt': DateTime(2026, 1, 1).millisecondsSinceEpoch,
          },
        }),
      });
      prefs = await SharedPreferences.getInstance();

      final LibraryStore store = LibraryStore(prefs);
      expect(store.positionFor(book.id, 'c2'), const Duration(seconds: 75));
      final ChapterProgress progress = store.chapterProgress(book.id, 'c2')!;
      expect(progress.chapterTitle, '第二集');
      expect(progress.chapterDuration, const Duration(minutes: 12));
      expect(store.positionFor(book.id, 'c1'), Duration.zero);
    });
  });

  group('书签', () {
    test('支持备注、全部及按书查询、持久化和删除', () {
      final LibraryStore store = LibraryStore(prefs);
      final Book first = _book();
      final Book second = _book(rawId: 'book-2', title: '另一本书');
      final Bookmark firstBookmark = store.addBookmark(
        first,
        first.chapters[0],
        const Duration(seconds: 42),
        note: '这里有一段伏笔',
      );
      final Bookmark secondBookmark = store.addBookmark(
        second,
        second.chapters[1],
        const Duration(minutes: 2),
        note: '稍后再听',
      );

      expect(firstBookmark.id, isNotEmpty);
      expect(firstBookmark.bookId, first.id);
      expect(firstBookmark.chapterId, 'c1');
      expect(firstBookmark.chapterTitle, '第一集');
      expect(firstBookmark.position, const Duration(seconds: 42));
      expect(firstBookmark.note, '这里有一段伏笔');
      expect(firstBookmark.createdAt, isNotNull);
      expect(store.bookmarks, hasLength(2));
      expect(store.bookmarksFor(first.id), hasLength(1));
      expect(store.bookmarksFor(first.id).single.id, firstBookmark.id);

      final LibraryStore reloaded = LibraryStore(prefs);
      expect(reloaded.bookmarks, hasLength(2));
      expect(reloaded.bookmarksFor(second.id).single.note, '稍后再听');
      reloaded.removeBookmark(firstBookmark.id);
      expect(reloaded.bookmarks.map((Bookmark item) => item.id), <String>[
        secondBookmark.id,
      ]);

      final LibraryStore afterDelete = LibraryStore(prefs);
      expect(afterDelete.bookmarks.single.id, secondBookmark.id);
      expect(afterDelete.bookmarksFor(first.id), isEmpty);
    });
  });

  group('书籍元数据', () {
    test('编辑后同步收藏与历史快照，并在重载后保留', () {
      final LibraryStore store = LibraryStore(prefs);
      final Book book = _book();
      store.toggleFavorite(book);
      store.saveProgress(book, book.chapters[0], const Duration(seconds: 30));

      final Book updated = store.updateBookMetadata(
        book,
        title: '新书名',
        author: '新作者',
        narrator: '新演播',
        category: '悬疑',
        completed: true,
        coverUrl: 'https://example.com/new-cover.jpg',
      );

      expect(updated.title, '新书名');
      expect(store.favorites.single.title, '新书名');
      expect(store.favorites.single.author, '新作者');
      expect(store.favorites.single.category, '悬疑');
      expect(store.favorites.single.coverUrl, contains('new-cover'));
      expect(store.favorites.single.extra['narrator'], '新演播');
      expect(store.favorites.single.extra['completed'], isTrue);
      expect(store.entryFor(book.id)!.book.title, '新书名');
      expect(store.entryFor(book.id)!.position, const Duration(seconds: 30));

      final LibraryStore reloaded = LibraryStore(prefs);
      expect(reloaded.favorites.single.extra['narrator'], '新演播');
      expect(reloaded.entryFor(book.id)!.book.category, '悬疑');
      expect(reloaded.entryFor(book.id)!.book.extra['completed'], isTrue);

      final Book sourceBook = book.copyWith(title: '书源原始标题');
      final Book resolved = reloaded.applyMetadata(sourceBook);
      expect(resolved.title, '新书名');
      expect(resolved.author, '新作者');
      expect(resolved.chapters, hasLength(2));
    });

    test('未收藏或未听过的小说也能保存并应用编辑快照', () {
      final LibraryStore store = LibraryStore(prefs);
      final Book book = _book();
      store.updateBookMetadata(book, category: '广播剧', completed: false);

      final LibraryStore reloaded = LibraryStore(prefs);
      final Book resolved = reloaded.applyMetadata(book);
      expect(resolved.category, '广播剧');
      expect(resolved.extra['completed'], isFalse);
      expect(reloaded.favorites, isEmpty);
      expect(reloaded.history, isEmpty);
    });
  });
}
