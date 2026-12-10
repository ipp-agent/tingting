import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';
import '../services/app_controller.dart';
import '../services/library_store.dart';
import '../services/player_service.dart';
import '../services/settings_store.dart';
import '../sources/registry.dart';
import '../sources/source.dart';

/// 设计预览用的离线数据源。
///
/// 真实运行时数据全部来自用户配置的数据源；这里只是把「有内容时的样子」
/// 固定下来，让 `flutter run -t lib/demo/main.dart` 和界面截图都不依赖网络。
class DemoSource extends ContentSource {
  DemoSource({
    required this.id,
    required this.name,
    required this.description,
    this.supportsSearch = true,
    this.supportsCatalog = true,
    this.supportsImport = false,
    this.categories = const <String>[],
    this.books = const <Book>[],
    this.group = '在线内容',
  });

  @override
  final String id;

  @override
  final String name;

  @override
  final String description;

  @override
  final bool supportsSearch;

  @override
  final bool supportsCatalog;

  @override
  final bool supportsImport;

  @override
  final List<String> categories;

  @override
  final String group;

  final List<Book> books;

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    if (category.isEmpty) return books;
    return books.where((Book book) => book.category == category).toList();
  }

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String key = keyword.trim();
    if (key.isEmpty) return books;
    return books
        .where(
          (Book book) =>
              book.title.contains(key) ||
              book.author.contains(key) ||
              book.category.contains(key),
        )
        .toList();
  }

  @override
  Future<Book> detail(Book book) async => book;

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async =>
      Playable(kind: PlayableKind.external, url: book.sourceUrl);

  @override
  Future<Book?> importLink(String input) async => null;
}

Book _book({
  required String sourceId,
  required String rawId,
  required String title,
  required String author,
  required String category,
  required String description,
  required List<String> chapterTitles,
  Duration Function(int index)? durationOf,
  String sourceUrl = 'https://example.com/album',
}) {
  final List<Chapter> chapters = <Chapter>[];
  for (int i = 0; i < chapterTitles.length; i++) {
    chapters.add(
      Chapter(
        id: '$rawId-${i + 1}',
        title: chapterTitles[i],
        duration: durationOf == null
            ? Duration(minutes: 18 + (i * 7) % 16, seconds: (i * 13) % 60)
            : durationOf(i),
      ),
    );
  }
  return Book.create(
    sourceId: sourceId,
    rawId: rawId,
    title: title,
    author: author,
    coverUrl: '',
    description: description,
    sourceUrl: sourceUrl,
    category: category,
    chapters: chapters,
  );
}

List<String> _episodes(String prefix, int count) =>
    List<String>.generate(count, (int i) => '$prefix · 第 ${i + 1} 集');

/// 六个示例数据源，覆盖「发现 / 搜索 / 导入 / 只有目录」几种形态。
List<Book> _demoRadioStations() {
  const List<List<String>> stations = <List<String>>[
    <String>['中国之声', '新闻', '国家广播电台新闻频率'],
    <String>['音乐之声', '音乐', '流行音乐与榜单'],
    <String>['经济之声', '新闻', '财经资讯与评论'],
    <String>['北京交通广播', '交通', '路况播报与出行服务'],
    <String>['上海新闻广播', '新闻', '本地新闻与民生'],
    <String>['经典音乐广播', '音乐', '古典与轻音乐'],
  ];
  return <Book>[
    for (final List<String> item in stations)
      Book.create(
        sourceId: 'demo-radio',
        rawId: 'radio-${item[0]}',
        title: item[0],
        description: item[2],
        category: item[1],
        chapters: <Chapter>[
          Chapter(
            id: 'radio-${item[0]}:live',
            title: '正在直播',
            url: 'https://example.com/live/${item[1]}.mp3',
            extra: <String, dynamic>{
              'audio': 'https://example.com/live/${item[1]}.mp3',
              'live': true,
            },
          ),
        ],
        extra: <String, dynamic>{
          'live': true,
          'stream': 'https://example.com/live/${item[1]}.mp3',
        },
      ),
  ];
}

List<ContentSource> demoSources() {
  final List<Book> ximalaya = <Book>[
    _book(
      sourceId: 'demo-ximalaya',
      rawId: 'santi',
      title: '三体',
      author: '刘慈欣',
      category: '有声小说',
      description:
          '文化大革命如火如荼进行的同时，军方探寻外星文明的绝秘计划「红岸工程」'
          '取得了突破性进展。但在按下发射键的那一刻，历经劫难的叶文洁没有意识到，'
          '她彻底改变了人类的命运。四光年外，「三体文明」的舰队正加速驶向太阳系。',
      chapterTitles: <String>[
        '第 1 集 · 科学边界',
        '第 2 集 · 台球桌上的物理学',
        '第 3 集 · 射手与农场主',
        '第 4 集 · 三体、周文王、长夜',
        '第 5 集 · 红岸之三',
        '第 6 集 · 宇宙闪烁',
        '第 7 集 · 三体游戏',
        '第 8 集 · 大撕裂',
      ],
    ),
    _book(
      sourceId: 'demo-ximalaya',
      rawId: 'sanmao',
      title: '撒哈拉的故事',
      author: '三毛',
      category: '人文',
      description:
          '三毛以一支笔，把一个荒凉而浪漫的撒哈拉带到读者眼前。'
          '沙漠里的婚礼、邻居、骆驼与星空，都是她生活里最真实的段落。',
      chapterTitles: <String>[
        '第 1 集 · 沙漠中的饭店',
        '第 2 集 · 结婚记',
        '第 3 集 · 悬壶济世',
        '第 4 集 · 娃娃新娘',
        '第 5 集 · 荒山之夜',
        '第 6 集 · 白手成家',
      ],
    ),
    _book(
      sourceId: 'demo-ximalaya',
      rawId: 'holmes',
      title: '福尔摩斯探案全集',
      author: '柯南·道尔',
      category: '悬疑',
      description:
          '贝克街 221B 的煤气灯下，福尔摩斯与华生医生一起，'
          '从一枚烟灰、一双脚印里，还原出整个案件的真相。',
      chapterTitles: _episodes('血字的研究', 12),
    ),
  ];

  final List<Book> qtfm = <Book>[
    _book(
      sourceId: 'demo-qtfm',
      rawId: 'mingchao',
      title: '明朝那些事儿',
      author: '当年明月',
      category: '历史',
      description:
          '从朱元璋出生讲起，到崇祯自缢结束，把三百年的明朝历史'
          '写成一部好看的故事。权谋、战争、性格与命运，都在其中。',
      chapterTitles: _episodes('洪武大帝', 10),
      durationOf: (int i) =>
          Duration(minutes: 24 + i % 9, seconds: (i * 17) % 60),
    ),
    _book(
      sourceId: 'demo-qtfm',
      rawId: 'shuihu',
      title: '鲍鹏山新说水浒',
      author: '鲍鹏山',
      category: '评书',
      description:
          '不按「逼上梁山」的老套路讲，而是从每个人的处境出发，'
          '重新理解林冲、武松、宋江这些人物。',
      chapterTitles: _episodes('林冲', 8),
    ),
    _book(
      sourceId: 'demo-qtfm',
      rawId: 'ximalaya-history',
      title: '声音里的中国史',
      author: '拾音电台',
      category: '历史',
      description:
          '用声音把历史现场重新搭起来：市井、驿站、书院、战场，'
          '每一集讲一个具体的人和他所处的时代。',
      chapterTitles: _episodes('长安十二时辰', 9),
    ),
  ];

  final List<Book> missevan = <Book>[
    _book(
      sourceId: 'demo-missevan',
      rawId: 'guodegang',
      title: '郭德纲相声精选',
      author: '郭德纲 · 于谦',
      category: '相声',
      description:
          '德云社经典段子合集：报菜名、卖布头、论捧逗，'
          '一段一段听下来，是深夜里最好的解压方式。',
      chapterTitles: _episodes('报菜名', 10),
      durationOf: (int i) => Duration(minutes: 26 + i % 14, seconds: 30),
    ),
    _book(
      sourceId: 'demo-missevan',
      rawId: 'shenye',
      title: '深夜书房',
      author: '拾音电台',
      category: '播客',
      description: '每周一本书，一段安静的对谈。适合睡前、通勤，或者一个人吃饭的时候听。',
      chapterTitles: _episodes('夜晚的潜水艇', 7),
    ),
  ];

  final List<Book> kuwo = <Book>[
    _book(
      sourceId: 'demo-kuwo',
      rawId: 'honglou',
      title: '蒋勋细说红楼梦',
      author: '蒋勋',
      category: '人文',
      description:
          '从第一回到第八十回，一集一集慢慢讲。'
          '不只是讲情节，更讲青春、讲慈悲、讲那些被忽略的小人物。',
      chapterTitles: _episodes('甄士隐梦幻识通灵', 10),
      durationOf: (int i) => Duration(minutes: 42 + i % 11, seconds: 10),
    ),
    _book(
      sourceId: 'demo-kuwo',
      rawId: 'xiaowangzi',
      title: '小王子',
      author: '圣埃克苏佩里',
      category: '儿童',
      description:
          '一个来自 B612 星球的小王子，走过六颗星球，最后来到地球。'
          '关于驯养、责任与告别的故事。',
      chapterTitles: _episodes('一幅画', 6),
      durationOf: (int i) => Duration(minutes: 11 + i % 5, seconds: 20),
    ),
  ];

  final List<Book> radio = _demoRadioStations();

  return <ContentSource>[
    DemoSource(
      id: 'demo-radio',
      name: '电台直播',
      description: '新闻、音乐、交通广播的公开直播流，点开即听',
      categories: const <String>['新闻', '音乐', '交通'],
      group: '电台直播',
      books: radio,
    ),
    DemoSource(
      id: 'demo-ximalaya',
      name: '喜马拉雅',
      description: '公开搜索与专辑目录；付费内容跳官方页',
      supportsImport: true,
      categories: const <String>['有声小说', '悬疑', '人文', '相声', '历史'],
      group: '在线内容',
      books: ximalaya,
    ),
    DemoSource(
      id: 'demo-qtfm',
      name: '蜻蜓FM',
      description: '网页 SSR 目录；免费节目可直接播放',
      categories: const <String>['历史', '评书', '有声小说'],
      books: qtfm,
    ),
    DemoSource(
      id: 'demo-missevan',
      name: '猫耳FM',
      description: '广播剧与相声；免费音轨走公开 HLS',
      categories: const <String>['相声', '播客', '广播剧'],
      books: missevan,
    ),
    DemoSource(
      id: 'demo-kuwo',
      name: '酷我畅听',
      description: '有声书搜索；播放跳官方页',
      categories: const <String>['人文', '儿童', '有声小说'],
      books: kuwo,
    ),
    DemoSource(
      id: 'demo-xyz',
      name: '小宇宙播客',
      description: '读取公开 RSS；适合长播客',
      supportsCatalog: false,
      group: '播客与订阅',
    ),
    DemoSource(
      id: 'demo-webdav',
      name: 'WebDAV / NAS',
      description: '把私有目录当作书架',
      supportsSearch: false,
      supportsCatalog: false,
      group: '本地与网盘',
    ),
  ];
}

/// 首页 / 书架 / 播放器需要的初始状态：几本收藏 + 几条收听记录。
void seedDemoLibrary(LibraryStore library) {
  // 电台只有一个直播章节，不能用来播种「听到第几集」这类进度。
  final List<Book> all = <Book>[
    for (final ContentSource source in demoSources())
      if (source is DemoSource)
        ...source.books.where((Book book) => book.chapters.length >= 6),
  ];
  if (all.length < 4) return;

  library.toggleFavorite(all[0]);
  library.toggleFavorite(all[3]);
  library.toggleFavorite(all[6]);

  library.saveProgress(
    all[0],
    all[0].chapters[3],
    const Duration(minutes: 12, seconds: 34),
  );
  library.saveProgress(
    all[3],
    all[3].chapters[1],
    const Duration(minutes: 8, seconds: 12),
  );
  library.saveProgress(
    all[6],
    all[6].chapters[5],
    const Duration(minutes: 9, seconds: 5),
  );
}

/// 演示用的「正在听电台」状态。
void loadDemoRadioPlayback(AppController controller) {
  final DemoSource source = demoSources().cast<DemoSource>().firstWhere(
    (DemoSource item) => item.id == 'demo-radio',
  );
  final Book book = source.books.first;
  controller.player.loadPreviewState(
    book: book,
    chapter: book.chapters.first,
    playing: true,
    live: true,
  );
}

/// 组装一个完全离线的控制器。
Future<AppController> createDemoController({bool seed = true}) async {
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  final SettingsStore settings = SettingsStore(prefs);
  final LibraryStore library = LibraryStore(prefs);
  final PlayerService player = PlayerService();
  final SourceRegistry registry = SourceRegistry(sources: demoSources());
  // 演示模式把所有演示源标记为「已添加」，模拟用户挑好的状态。
  for (final ContentSource source in demoSources()) {
    await settings.setSourceEnabled(source.id, true);
  }
  registry.configure(settings.context);
  final AppController controller = AppController.preview(
    settings: settings,
    library: library,
    player: player,
    registry: registry,
  );
  if (seed) seedDemoLibrary(library);
  return controller;
}

/// 演示用的「正在播放」状态。
void loadDemoPlayback(AppController controller) {
  final DemoSource source = demoSources().cast<DemoSource>().firstWhere(
    (DemoSource item) => item.id == 'demo-ximalaya',
  );
  final Book book = source.books.first;
  final Chapter chapter = book.chapters[3];
  controller.player.loadPreviewState(
    book: book,
    chapter: chapter,
    position: const Duration(minutes: 12, seconds: 34),
    duration: chapter.duration ?? const Duration(minutes: 32),
    playing: true,
  );
}
