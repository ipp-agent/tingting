import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/app_controller.dart';
import '../sources/source.dart';
import 'app_scope.dart';
import 'book_detail_page.dart';
import 'import_dialog.dart';
import 'search_page.dart';
import 'theme.dart';
import 'widgets.dart';

/// 单个书源的内容页。
///
/// 顶部是书源名，下面那条导航就是**这个书源自己的模块**（各数据源自己声明的
/// 分类），换书源就换一套模块，不会出现「本地书库」这种写死的入口。
class SourceBrowsePage extends StatefulWidget {
  const SourceBrowsePage({super.key, required this.sourceId});

  final String sourceId;

  @override
  State<SourceBrowsePage> createState() => _SourceBrowsePageState();
}

class _SourceBrowsePageState extends State<SourceBrowsePage> {
  String _module = '';
  List<Book> _books = <Book>[];
  bool _loading = false;
  String? _error;

  ContentSource? get _source => AppScope.of(context).sourceOf(widget.sourceId);

  List<String> get _modules {
    final ContentSource? source = _source;
    if (source == null) return const <String>[];
    return source.categories;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final ContentSource? source = _source;
    if (source == null || !source.supportsCatalog) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final SourceQueryResult result = await AppScope.of(context)
          .catalog(sourceId: source.id, category: _module);
      if (!mounted) return;
      setState(() {
        _books = result.books;
        _error = result.books.isEmpty && result.hasFailures
            ? '${source.name} 暂时不可用，稍后再试'
            : null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openBook(Book book) async {
    if (book.extra['live'] == true) {
      await _playLive(book);
      return;
    }
    final Book detailed = await AppScope.of(context).openBook(book);
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (BuildContext context) => BookDetailPage(book: detailed),
      ),
    );
  }

  /// 电台没有目录，点一下就直接开播，靠底部迷你播放器继续操作。
  Future<void> _playLive(Book book) async {
    final AppController app = AppScope.of(context);
    try {
      final Book detailed = await app.openBook(book);
      if (detailed.chapters.isEmpty) {
        throw Exception('这个电台暂时没有直播地址');
      }
      await app.play(detailed, detailed.chapters.first);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('播放失败：$error')));
    }
  }

  Future<void> _import() async {
    final String? input = await showImportDialog(context);
    if (input == null || input.isEmpty || !mounted) return;
    try {
      final Book? book = await AppScope.of(context).importLink(input);
      if (!mounted) return;
      if (book == null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('没有数据源能识别这个链接')));
        return;
      }
      await _openBook(book);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('导入失败：$error')));
    }
  }

  void _searchHere() {
    final ContentSource? source = _source;
    if (source == null) return;
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (BuildContext context) => SearchPage(
          initialSourceId: source.id,
          title: '在「${source.name}」里搜索',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ContentSource? source = _source;
    if (source == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('书源不可用')),
        body: const EmptyView(message: '这个书源已被移除，回到书源列表重新选择。'),
      );
    }
    final List<String> modules = _modules;
    final int selected = modules.isEmpty
        ? 0
        : (modules.contains(_module) ? modules.indexOf(_module) : 0);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(source.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(
              source.description,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: <Widget>[
          if (source.supportsSearch)
            IconButton(
              icon: const Icon(Icons.search_rounded),
              tooltip: '在这个书源里搜索',
              onPressed: _searchHere,
            ),
          if (source.supportsCatalog)
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              tooltip: '刷新',
              onPressed: _load,
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (modules.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 2),
              child: PillTabs(
                labels: modules,
                index: selected,
                onChanged: (int index) {
                  setState(() => _module = modules[index]);
                  _load();
                },
              ),
            ),
          Expanded(child: _body(source)),
        ],
      ),
    );
  }

  Widget _body(ContentSource source) {
    if (!source.supportsCatalog) {
      return EmptyView(
        icon: Icons.link_rounded,
        title: '这个书源只能按链接打开',
        message: '${source.name} 没有可浏览的模块，把它的分享链接粘进来就能导入。',
        actionLabel: '导入链接',
        onAction: _import,
      );
    }
    if (_loading && _books.isEmpty) {
      return LoadingView(message: '正在从 ${source.name} 取内容…');
    }
    if (_error != null) {
      return EmptyView(
        icon: Icons.cloud_off_rounded,
        title: '加载失败',
        message: '$_error',
        actionLabel: '重试',
        onAction: _load,
      );
    }
    if (_books.isEmpty) {
      return EmptyView(
        icon: Icons.library_music_outlined,
        title: _module.isEmpty ? '这个书源还没有内容' : '「$_module」还没有内容',
        message: '换一个模块看看，或者下拉刷新。',
        actionLabel: '刷新',
        onAction: _load,
      );
    }

    final double available =
        MediaQuery.of(context).size.width - AppTheme.gutter * 2;
    return RefreshIndicator(
      onRefresh: _load,
      child: GridView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppTheme.gutter,
          16,
          AppTheme.gutter,
          28,
        ),
        gridDelegate: BookGridMetrics.delegate(available),
        itemCount: _books.length,
        itemBuilder: (BuildContext context, int index) {
          final Book book = _books[index];
          return BookCard(
            book: book,
            live: book.extra['live'] == true,
            onTap: () => _openBook(book),
          );
        },
      ),
    );
  }
}
