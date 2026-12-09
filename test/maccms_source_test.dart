import 'package:flutter_test/flutter_test.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/sources/maccms_source.dart';

/// 用真实站点采样到的 HTML 片段验证 MacCMS 听书站解析。
void main() {
  group('MacCmsSource.parseListing', () {
    const String lisHtml = '''
<ul class="stui-vodlist clearfix">
  <li>
    <div class="stui-vodlist__box">
      <a class="stui-vodlist__thumb lazyload" href="/detail/112346.html" title="三体讲解">
        <img src="https://img.example.com/cover-a.jpg">
      </a>
      <h4 class="title"><a href="/detail/112346.html">三体讲解</a></h4>
    </div>
  </li>
  <li><a href="/detail/12102.html">第一黑料影后</a></li>
  <li><a href="/detail/12102.html">第一黑料影后（重复）</a></li>
  <li><a href="/play/12346-0-0.html">立即播放</a></li>
  <li><a href="/detail/19587.html">邪傲狂妃</a></li>
</ul>
''';

    test('解析标题、封面并按详情页去重', () {
      final List<Book> books = MacCmsSource.parseListing(
        lisHtml,
        site: tongdianhuaSite,
        category: '评书',
      );
      expect(books.length, 3);
      expect(books.first.rawId, '112346');
      expect(books.first.title, '三体讲解');
      expect(books.first.coverUrl, 'https://img.example.com/cover-a.jpg');
      expect(books.first.sourceId, 'tongdianhua');
      expect(books.first.category, '评书');
      expect(
        books.first.sourceUrl,
        'https://www.tongdianhua.com/detail/112346.html',
      );
      expect(books.last.rawId, '19587');
      expect(books.last.coverUrl, isEmpty);
    });

    test('tingvip 的 /ting/ 前缀同样可解析', () {
      const String html = '<a href="/ting/1119118.html">双生契（剧舞吧寻山多人剧）</a>';
      final List<Book> books = MacCmsSource.parseListing(
        html,
        site: tingvipSite,
        category: '言情',
      );
      expect(books.single.rawId, '1119118');
      expect(books.single.title, '双生契（剧舞吧寻山多人剧）');
    });

    test('qmtsw 的 /show/ 前缀同样可解析', () {
      const String html = '<a href="/show/21170.html">守拙归田园</a>';
      final List<Book> books = MacCmsSource.parseListing(
        html,
        site: qmtswSite,
        category: '玄幻',
      );
      expect(books.single.rawId, '21170');
    });

    test('空页面返回空列表', () {
      expect(
        MacCmsSource.parseListing('   ', site: tongdianhuaSite, category: ''),
        isEmpty,
      );
    });
  });

  group('MacCmsSource.parseChapters', () {
    const String detailHtml = '''
<div class="stui-content__playlist">
  <a href="/play/12346-0-1.html">黑暗战役</a>
  <a href="/play/12346-0-0.html">黑暗森林法则和威慑</a>
  <a href="/play/12346-0-0.html">立即播放</a>
  <a href="/play/12346-1-2.html">另一条线路</a>
  <a href="/play/12346-0-2.html">末日战役</a>
</div>
''';

    test('只取第一线路并按集数排序', () {
      final List<Chapter> chapters = MacCmsSource.parseChapters(
        detailHtml,
        site: tongdianhuaSite,
      );
      expect(chapters.length, 3);
      expect(chapters[0].id, '0');
      expect(chapters[0].title, '黑暗森林法则和威慑');
      expect(chapters[1].title, '黑暗战役');
      expect(chapters[2].title, '末日战役');
      expect(
        chapters[0].url,
        'https://www.tongdianhua.com/play/12346-0-0.html',
      );
    });

    test('播放页内嵌的 m4a 直链被提出来', () {
      const String playHtml = '''
<script src="/js/player/dmplayer/player/index.php?url=https://aod.cos.tx.xmcdn.com/storages/dfc9/x.m4a"></script>
''';
      expect(
        MacCmsSource.extractAudioUrl(playHtml),
        'https://aod.cos.tx.xmcdn.com/storages/dfc9/x.m4a',
      );
    });

    test('协议相对的音频地址补成 https', () {
      const String html = '<audio src="//cdn.example.com/a/book.mp3"></audio>';
      expect(
        MacCmsSource.extractAudioUrl(html),
        'https://cdn.example.com/a/book.mp3',
      );
    });

    test('没有音频时返回 null', () {
      expect(MacCmsSource.extractAudioUrl('<html>nothing</html>'), isNull);
    });
  });

  group('MacCmsSource.parseLink', () {
    test('详情页链接导入', () {
      final Book? book = MacCmsSource.parseLink(
        'https://www.tongdianhua.com/detail/112346.html',
        site: tongdianhuaSite,
      );
      expect(book, isNotNull);
      expect(book!.rawId, '112346');
      expect(book.sourceId, 'tongdianhua');
      expect(book.chapters, isEmpty);
    });

    test('播放页链接导入并带一集', () {
      final Book? book = MacCmsSource.parseLink(
        'https://www.tongdianhua.com/play/12346-0-0.html',
        site: tongdianhuaSite,
      );
      expect(book, isNotNull);
      expect(book!.rawId, '12346');
      expect(book.chapters.single.id, '0');
    });

    test('其他站点链接不认领', () {
      expect(
        MacCmsSource.parseLink(
          'https://example.com/detail/1.html',
          site: tongdianhuaSite,
        ),
        isNull,
      );
    });
  });

  group('MacCmsSource 元信息', () {
    test('三个站点均已注册且能力正确', () {
      final List<MacCmsSite> sites = <MacCmsSite>[
        tingvipSite,
        tongdianhuaSite,
        qmtswSite,
      ];
      expect(sites.map((MacCmsSite s) => s.id).toSet(), <String>{
        'tingvip',
        'tongdianhua',
        'qmtsw',
      });
      final MacCmsSource source = MacCmsSource(tongdianhuaSite);
      expect(source.supportsSearch, isTrue);
      expect(source.supportsCatalog, isTrue);
      expect(source.categories, contains('评书'));
      expect(MacCmsSource(tingvipSite).supportsSearch, isFalse);
      expect(MacCmsSource(qmtswSite).supportsSearch, isFalse);
    });
  });
}
