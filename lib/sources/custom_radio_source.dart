import '../models.dart';
import '../services/radio_store.dart';
import 'source.dart';

class CustomRadioSource extends ContentSource {
  CustomRadioSource(this.store);

  final CustomRadioStore store;

  @override
  String get id => 'custom_radio';

  @override
  String get name => '我的电台';

  @override
  String get description => '播放自己添加的公开网络直播地址。';

  @override
  String get group => '电台直播';

  @override
  bool get isPersonalResource => true;

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories {
    final Set<String> groups = store.stations
        .map((RadioStation station) => station.category)
        .where((String category) => category.isNotEmpty)
        .toSet();
    return <String>['全部电台', ...groups];
  }

  List<Book> _books({String category = ''}) {
    final Iterable<RadioStation> stations =
        category.isEmpty || category == '全部电台'
        ? store.stations
        : store.stations.where(
            (RadioStation station) => station.category == category,
          );
    return stations.map((RadioStation station) {
      final Chapter live = Chapter(
        id: station.url,
        title: '直播',
        url: station.url,
        extra: const <String, dynamic>{'live': true},
      );
      return Book.create(
        sourceId: id,
        rawId: station.id,
        title: station.name,
        author: '网络直播',
        coverUrl: station.coverUrl,
        sourceUrl: station.url,
        category: station.category,
        chapters: <Chapter>[live],
        extra: const <String, dynamic>{'live': true},
      );
    }).toList();
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async =>
      _books(category: category);

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String query = keyword.trim().toLowerCase();
    if (query.isEmpty) return _books();
    return _books()
        .where(
          (Book book) =>
              book.title.toLowerCase().contains(query) ||
              book.category.toLowerCase().contains(query),
        )
        .toList();
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final String url = chapter.url ?? '';
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw Exception('电台直播地址无效');
    }
    return Playable(kind: PlayableKind.audio, url: url, live: true);
  }
}
