import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/services/library_store.dart';
import 'package:tingshu_app/services/text_utils.dart';

Book _book() => Book.create(
  sourceId: 'demo',
  rawId: 'book-1',
  title: '测试专辑',
  author: '某主播',
  description: '用于测试的假书',
  chapters: const <Chapter>[
    Chapter(id: 'c1', title: '第一集', duration: Duration(minutes: 10)),
    Chapter(id: 'c2', title: '第二集', duration: Duration(minutes: 12)),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TextUtils.extractUrl', () {
    test('从分享文案里抽出链接并去掉尾部标点', () {
      expect(
        TextUtils.extractUrl('分享给你 https://example.com/a?b=1&c=2）复制打开'),
        'https://example.com/a?b=1&c=2',
      );
      expect(
        TextUtils.extractUrl('open http://demo.local/x.mp3, enjoy'),
        'http://demo.local/x.mp3',
      );
    });

    test('没有链接或链接非法时返回 null', () {
      expect(TextUtils.extractUrl('没有链接的一段文字'), isNull);
      expect(TextUtils.extractUrl(''), isNull);
      expect(TextUtils.extractUrl('ftp://example.com/a'), isNull);
    });
  });

  group('TextUtils.naturalCompare', () {
    test('按数字大小而不是字典序排序', () {
      expect(TextUtils.naturalCompare('第2集', '第10集'), lessThan(0));
      expect(TextUtils.naturalCompare('第10集', '第2集'), greaterThan(0));
      expect(TextUtils.naturalCompare('EP02', 'EP02'), 0);
      expect(TextUtils.naturalCompare('a', 'b'), lessThan(0));
    });

    test('支持中文数字、全角数字与上中下分集', () {
      expect(TextUtils.naturalCompare('第二集', '第十集'), lessThan(0));
      expect(TextUtils.naturalCompare('第二十三集', '第一百零二集'), lessThan(0));
      expect(TextUtils.naturalCompare('第２集', '第１０集'), lessThan(0));
      expect(TextUtils.naturalCompare('二零二四 上', '二零二四 下'), lessThan(0));
      expect(TextUtils.naturalCompare('第12集 上.mp3', '第12集 中.MP3'), lessThan(0));
      expect(TextUtils.naturalCompare('第12集 中', '第12集 下'), lessThan(0));
    });
  });

  group('TextUtils.stripHtml', () {
    test('解码实体、去标签、合并空白', () {
      expect(TextUtils.stripHtml('<p>你好&nbsp;世界 &amp; 朋友</p>'), '你好 世界 & 朋友');
      expect(TextUtils.stripHtml('<b>  多   空格  </b>'), '多 空格');
    });

    test('只解码一次实体，避免二次解码', () {
      expect(TextUtils.stripHtml('&amp;lt;tag&amp;gt;'), '&lt;tag&gt;');
    });
  });

  group('AppHttpClient 字符集探测', () {
    test('从 Content-Type 取 charset', () {
      expect(
        AppHttpClient.charsetFromContentType('text/xml; charset=GBK'),
        'GBK',
      );
      expect(
        AppHttpClient.charsetFromContentType(
          'application/rss+xml;charset="gb2312"',
        ),
        'gb2312',
      );
      expect(AppHttpClient.charsetFromContentType('text/plain'), isNull);
      expect(AppHttpClient.charsetFromContentType(null), isNull);
    });

    test('从 XML / meta 声明里取 charset', () {
      expect(
        AppHttpClient.charsetFromMarkup(
          utf8.encode('<?xml version="1.0" encoding="gbk"?><rss/>'),
        ),
        'gbk',
      );
      expect(
        AppHttpClient.charsetFromMarkup(
          utf8.encode('<html><head><meta charset="GB2312"></head></html>'),
        ),
        'GB2312',
      );
      expect(AppHttpClient.charsetFromMarkup(utf8.encode('<rss/>')), isNull);
    });
  });

  group('LibraryStore 进度', () {
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      prefs = await SharedPreferences.getInstance();
    });

    test('写入内存后进度可读，章节信息随记录一起保存', () {
      final LibraryStore store = LibraryStore(prefs);
      final Book book = _book();
      store.saveProgress(book, book.chapters[0], const Duration(seconds: 30));

      final LibraryEntry entry = store.entryFor(book.id)!;
      expect(entry.chapterId, 'c1');
      expect(entry.chapterTitle, '第一集');
      expect(entry.chapterDuration, const Duration(minutes: 10));
      expect(entry.progress, closeTo(0.05, 1e-9));
      // 书本快照不保留章节目录，避免每次写进度都序列化整本书。
      expect(entry.book.chapters, isEmpty);
    });

    test('flush 后可以从 SharedPreferences 恢复', () async {
      final LibraryStore store = LibraryStore(prefs);
      final Book book = _book();
      store.saveProgress(book, book.chapters[1], const Duration(minutes: 2));
      store.flush();

      final LibraryStore reloaded = LibraryStore(prefs);
      final LibraryEntry entry = reloaded.entryFor(book.id)!;
      expect(entry.chapterId, 'c2');
      expect(entry.chapterTitle, '第二集');
      expect(entry.position, const Duration(minutes: 2));
    });

    test('兼容 1.0.x 旧格式（章节信息存在 book.chapters 里）', () async {
      final Book book = _book();
      SharedPreferences.setMockInitialValues(<String, Object>{
        'history_v1': jsonEncode(<String, dynamic>{
          book.id: <String, dynamic>{
            'book': book.toJson(),
            'chapterId': 'c2',
            'positionMs': const Duration(minutes: 1).inMilliseconds,
            'updatedAt': DateTime(2026, 1, 1).millisecondsSinceEpoch,
          },
        }),
      });
      prefs = await SharedPreferences.getInstance();

      final LibraryEntry entry = LibraryStore(prefs).entryFor(book.id)!;
      expect(entry.chapterTitle, '第二集');
      expect(entry.chapterDuration, const Duration(minutes: 12));
    });

    test('收藏切换会落盘', () async {
      final LibraryStore store = LibraryStore(prefs);
      final Book book = _book();
      store.toggleFavorite(book);
      expect(store.isFavorite(book.id), isTrue);

      final LibraryStore reloaded = LibraryStore(prefs);
      expect(reloaded.isFavorite(book.id), isTrue);
      reloaded.toggleFavorite(book);
      expect(reloaded.isFavorite(book.id), isFalse);
    });
  });
}
