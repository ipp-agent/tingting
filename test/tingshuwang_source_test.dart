import 'package:flutter_test/flutter_test.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/sources/tingshuwang_source.dart';

/// 用真实站点（tingshuwang.cc）采样到的 HTML 片段验证解析。
void main() {
  group('TingshuwangSource.parseListing', () {
    const String listHtml = '''
<ul class="m-book-list">
  <li>
    <a href="/book/WoJiaNiangZiBuDuiJin/" class="full-link" title="我家娘子，不对劲"></a>
    <div class="cover">
      <a href="/book/WoJiaNiangZiBuDuiJin/">
        <img src="https://www.tingshuwang.cc/d/file/cover/yt/13947/13947.webp" alt="我家娘子，不对劲">
        <em>《我家娘子，不对劲》番外-后记（完结）</em>
      </a>
    </div>
    <div class="info">
      <span class="t"><h5><a href="/book/WoJiaNiangZiBuDuiJin/">我家娘子，不对劲</a><em class="finished">已完结</em></h5></span>
      <span class="f"><em class="author"><i class="iconfont icon-voice"></i><a href="/announcer/x/">安燃</a></em></span>
    </div>
  </li>
  <li>
    <a class="full-link" title="诡秘之主" href="/book/GuiBiZhiZhu/"></a>
    <div class="cover"><a href="/book/GuiBiZhiZhu/"><img src="/d/file/cover/yt/14207/14207.webp" alt="诡秘之主"></a></div>
  </li>
  <li><a href="/book/GuiBiZhiZhu/" class="full-link" title="诡秘之主（重复）"></a></li>
  <li><a href="/book/wanjie/" class="full-link" title="已完结"></a></li>
  <li><a href="/announcer/8082Audio/" class="full-link" title="8082Audio"></a></li>
</ul>
''';

    test('解析书名、封面并跳过分类与重复条目', () {
      final List<Book> books = TingshuwangSource.parseListing(
        listHtml,
        category: '玄幻武侠',
      );
      expect(books.length, 2);
      expect(books.first.rawId, 'WoJiaNiangZiBuDuiJin');
      expect(books.first.title, '我家娘子，不对劲');
      expect(
        books.first.coverUrl,
        'https://www.tingshuwang.cc/d/file/cover/yt/13947/13947.webp',
      );
      expect(books.first.sourceId, 'tingshuwang');
      expect(books.first.category, '玄幻武侠');
      expect(
        books.first.sourceUrl,
        'https://m.tingshuwang.cc/book/WoJiaNiangZiBuDuiJin/',
      );
      // 相对路径封面补全为绝对地址
      expect(
        books.last.coverUrl,
        'https://www.tingshuwang.cc/d/file/cover/yt/14207/14207.webp',
      );
    });

    test('空页面返回空列表', () {
      expect(TingshuwangSource.parseListing('', category: '玄幻武侠'), isEmpty);
    });
  });

  group('TingshuwangSource.parseChapters', () {
    const String detailHtml = '''
<ul class="chapter-list">
  <li><a href="/book/GuiBiZhiZhu/166147.html" target="_self" title="诡秘之主 诡秘之主第021-025集">诡秘之主第021-025集</a></li>
  <li><a href="/book/GuiBiZhiZhu/166140.html" target="_self" title="诡秘之主 诡秘之主第001-005集">诡秘之主第001-005集</a></li>
  <li><a href="/book/GuiBiZhiZhu/166550.html" target="_self" title="诡秘之主 诡秘之主第2052-2059集（番外）">诡秘之主第2052-2059集（番外）</a></li>
  <li><a href="/book/OtherBook/1.html">别的书</a></li>
</ul>
''';

    test('按章节 id 升序重排，并忽略其他书的链接', () {
      final List<Chapter> chapters = TingshuwangSource.parseChapters(
        detailHtml,
        slug: 'GuiBiZhiZhu',
      );
      expect(chapters.length, 3);
      expect(chapters.map((Chapter c) => c.id).toList(), <String>[
        '166140',
        '166147',
        '166550',
      ]);
      expect(chapters.first.title, '诡秘之主第001-005集');
      expect(
        chapters.first.url,
        'https://m.tingshuwang.cc/book/GuiBiZhiZhu/166140.html',
      );
    });
  });

  group('TingshuwangSource.extractAudioUrl', () {
    test('从 jplayer 配置里取 videourl', () {
      const String html = '''
<script>
  var player = new jPlayerPlaylist({
    videourl:'https://www.tingshuwang.cc/d/file/yt/14207/001-005.mp3',
    bookurl:'/book/GuiBiZhiZhu/',
  });
</script>
''';
      expect(
        TingshuwangSource.extractAudioUrl(html),
        'https://www.tingshuwang.cc/d/file/yt/14207/001-005.mp3',
      );
    });

    test('没有配置时兜底扫描 mp3 地址', () {
      const String html = '<audio src="//cdn.example.com/a/b.mp3"></audio>';
      expect(
        TingshuwangSource.extractAudioUrl(html),
        'https://cdn.example.com/a/b.mp3',
      );
    });

    test('没有音频时返回 null', () {
      expect(TingshuwangSource.extractAudioUrl('<div>暂无</div>'), isNull);
    });
  });

  group('TingshuwangSource.parseLink', () {
    test('详情页链接', () {
      final Book? book = TingshuwangSource.parseLink(
        'https://m.tingshuwang.cc/book/GuiBiZhiZhu/',
      );
      expect(book, isNotNull);
      expect(book!.rawId, 'GuiBiZhiZhu');
      expect(book.sourceUrl, 'https://m.tingshuwang.cc/book/GuiBiZhiZhu/');
    });

    test('单集链接按整本导入', () {
      final Book? book = TingshuwangSource.parseLink(
        'https://m.tingshuwang.cc/book/GuiBiZhiZhu/166140.html',
      );
      expect(book, isNotNull);
      expect(book!.rawId, 'GuiBiZhiZhu');
      expect(book.chapters, isEmpty);
    });

    test('分类链接与站外链接不导入', () {
      expect(
        TingshuwangSource.parseLink('https://m.tingshuwang.cc/book/wanjie/'),
        isNull,
      );
      expect(
        TingshuwangSource.parseLink('https://example.com/book/GuiBiZhiZhu/'),
        isNull,
      );
    });
  });
}
