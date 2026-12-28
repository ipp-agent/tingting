import '../../models.dart';
import '../../services/http_client.dart';
import '../source.dart';
import 'shun_cctv_audio_source.dart';

class ShunBaijiajiangtanSource extends ContentSource {
  ShunBaijiajiangtanSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient(),
      _audioSource = ShunCctvAudioSource(httpClient: httpClient);

  static const String _site = 'https://tv.cctv.com';
  static const String _page = '$_site/lm/bjjt/index.shtml';
  static const String _topic = 'TOPC1451557052519584';
  static const String _api =
      'https://api.cntv.cn/NewVideo/getVideoListByColumn';
  static const int _firstYear = 2009;

  final AppHttpClient _http;
  final ShunCctvAudioSource _audioSource;

  @override
  String get id => 'shun_baijiajiangtan';

  @override
  String get name => '百家讲坛';

  @override
  String get description => 'CCTV-10 百家讲坛按年份浏览节目；每期单独列为一本，播放央视视频音轨。';

  @override
  String get group => '听书';

  @override
  bool get supportsSearch => false;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => true;

  @override
  List<String> get categories => List<String>.generate(
    DateTime.now().year - _firstYear + 1,
    (int index) => '${DateTime.now().year - index}',
  );

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final int year =
        int.tryParse(
          category.trim().isEmpty ? categories.first : category.trim(),
        ) ??
        -1;
    if (!categories.contains('$year')) {
      throw Exception('$name 不支持年份：$category');
    }
    final int targetPage = page < 1 ? 1 : page;
    final Uri uri = Uri.parse(_api).replace(
      queryParameters: <String, String>{
        'id': _topic,
        'n': '100',
        'sort': 'asc',
        'd': '$year',
        'mode': '0',
        'serviceId': 'tvcctv',
        'p': '$targetPage',
      },
    );
    final Map<String, dynamic> response = await _http.getJson(
      uri,
      extraHeaders: <String, String>{'Referer': _page},
    );
    final Map<String, dynamic> data = _map(response['data']);
    final List<Book> books = _list(data['list'])
        .map((Map<String, dynamic> item) => _book(item, year))
        .whereType<Book>()
        .toList()
        .reversed
        .toList();
    return books;
  }

  @override
  Future<Book?> importLink(String input) async {
    final Match? match = RegExp(r'[?&]guid=([0-9a-fA-F]+)').firstMatch(input);
    final String guid = match?.group(1) ?? input.trim();
    if (!RegExp(r'^[0-9a-fA-F]+$').hasMatch(guid)) return null;
    final int year = DateTime.now().year;
    return Book.create(
      sourceId: id,
      rawId: guid,
      title: '百家讲坛 $guid',
      sourceUrl: '$_page?guid=$guid',
      extra: <String, dynamic>{'guid': guid, 'year': year},
    );
  }

  @override
  Future<Book> detail(Book book) async {
    final String guid = _guid(book);
    final String title = book.title.isEmpty ? '百家讲坛节目' : book.title;
    return book.copyWith(
      chapters: <Chapter>[
        Chapter(id: guid, title: title, url: '$_page?guid=$guid'),
      ],
    );
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) =>
      _audioSource.resolve(book, chapter);

  Book? _book(Map<String, dynamic> item, int year) {
    final String guid = _text(item['guid']);
    final String title = _text(item['title']);
    if (guid.isEmpty || title.isEmpty || _minutes(item['length']) < 5) {
      return null;
    }
    if (title.startsWith('[')) return null;
    final String date = _text(item['time']);
    return Book.create(
      sourceId: id,
      rawId: guid,
      title: title.replaceAll(RegExp(r'\s+'), ' ').trim(),
      coverUrl: _text(item['image']),
      description: _text(item['brief'])
          .replaceAll(RegExp(r'^本期节目主要内容：'), '')
          .trim(),
      sourceUrl: '$_page?guid=$guid',
      category: '$year 年',
      extra: <String, dynamic>{'guid': guid, 'year': year, 'date': date},
    );
  }

  String _guid(Book book) {
    final String guid = _text(book.extra['guid']).isEmpty
        ? book.rawId
        : _text(book.extra['guid']);
    if (!RegExp(r'^[0-9a-fA-F]+$').hasMatch(guid)) {
      throw Exception('$name 节目编号无效');
    }
    return guid;
  }

  static int _minutes(dynamic value) {
    final Match? match = RegExp(r'^(\d+):(\d+):(\d+)$')
        .firstMatch(_text(value));
    if (match == null) return 0;
    return int.parse(match.group(1)!) * 60 + int.parse(match.group(2)!);
  }

  static String _text(dynamic value) => value?.toString().trim() ?? '';

  static Map<String, dynamic> _map(dynamic value) =>
      value is Map<dynamic, dynamic>
      ? Map<String, dynamic>.from(value)
      : <String, dynamic>{};

  static List<Map<String, dynamic>> _list(dynamic value) {
    if (value is! List) return <Map<String, dynamic>>[];
    return value.whereType<Map<dynamic, dynamic>>().map(_map).toList();
  }
}
