import 'dart:convert';

import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import '../../models.dart';
import '../../services/http_client.dart';
import '../source.dart';

class ShunCctvNewsSource extends ContentSource {
  ShunCctvNewsSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  static const String _page = 'https://tv.cctv.com/lm/xwlb/index.shtml';
  static const String _listApi =
      'https://api.cntv.cn/NewVideo/getVideoListByColumn';
  static const String _topic = 'TOPC1451528971114112';
  static const String _logo =
      'https://p3.img.cctvpic.com/photoAlbum/page/performance/img/2019/5/29/1559095198581_853.jpg';
  static const String _referer = 'https://tv.cctv.com/lm/xwlb/index.shtml';
  final AppHttpClient _http;

  @override
  String get id => 'shun_cctv_news';

  @override
  String get name => '新闻联播';

  @override
  String get description => '央视《新闻联播》按日期、月份浏览与搜索；播放节目视频的声音流。';

  @override
  String get group => '听书';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => <String>[
    '最近',
    for (int year = DateTime.now().year; year >= 2009; year--) '$year',
  ];

  Uri _listUri({
    required int page,
    required int count,
    required String sort,
    required int mode,
    String? date,
  }) {
    final Map<String, String> parameters = <String, String>{
      'id': _topic,
      'serviceId': 'tvcctv',
      'n': '$count',
      'sort': sort,
      'mode': '$mode',
      'p': '$page',
    };
    if (date != null) parameters['d'] = date;
    return Uri.parse(_listApi).replace(queryParameters: parameters);
  }

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String query = keyword.trim();
    if (query.isEmpty) return <Book>[];
    final String? date = _date(query);
    if (date != null) {
      return page > 1
          ? <Book>[]
          : <Book>[_dayBook(date, isMonth: date.length == 6)];
    }
    final Uri uri = Uri.parse('https://search.cctv.com/m/if3g_search.php')
        .replace(
          queryParameters: <String, String>{
            'page': '${page < 1 ? 1 : page}',
            'qtext': '新闻联播 $query',
            'type': 'video',
            'sort': 'DATE',
            'pageSize': '20',
            'channel': '',
          },
        );
    final Map<String, dynamic> json = await _json(uri, _searchReferer);
    final Map<String, Book> byDay = <String, Book>{};
    for (final Map<String, dynamic> item in _list(json['list'])) {
      final String link = _string(item['PAGELINK']);
      final Match? match = RegExp(
        r'/(20\d{2})/(\d{2})/(\d{2})/VIDE',
      ).firstMatch(link);
      if (match == null) continue;
      final String day = '${match.group(1)}${match.group(2)}${match.group(3)}';
      final String title = _stripHtml(_string(item['DRETITLE']));
      final Book existing = byDay.putIfAbsent(
        day,
        () => Book.create(
          sourceId: id,
          rawId: day,
          title: _dayTitle(day),
          coverUrl: _string(item['IMAGELINK']).isEmpty
              ? _logo
              : _string(item['IMAGELINK']),
          description: '',
          sourceUrl: '$_page?d=$day',
        ),
      );
      if (title.isNotEmpty && !title.contains('《新闻联播》')) {
        byDay[day] = existing.copyWith(
          description: existing.description.isEmpty
              ? title
              : '${existing.description}\n$title',
        );
      }
    }
    return byDay.values.toList(growable: false);
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final String selected = category.trim().isEmpty ? '最近' : category.trim();
    final int targetPage = page < 1 ? 1 : page;
    if (selected == '最近') {
      final Map<String, dynamic> json = await _json(
        _listUri(page: targetPage, count: 40, sort: 'desc', mode: 0),
        _referer,
      );
      return _groupByDay(_list(_path(json, 'data.list')));
    }
    final int? year = int.tryParse(selected);
    if (year == null || year < 2009 || year > DateTime.now().year) {
      throw Exception('$name 不支持分类：$selected');
    }
    final int lastMonth = year == DateTime.now().year
        ? DateTime.now().month
        : 12;
    return <Book>[
      for (int month = lastMonth; month >= 1; month--)
        _dayBook('$year${_two(month)}', isMonth: true),
    ];
  }

  @override
  Future<Book> detail(Book book) async {
    final Match? match = RegExp(
      r'[?&]([dm])=(\d{6,8})',
    ).firstMatch(book.sourceUrl);
    final String day = match?.group(2) ?? book.rawId;
    final bool isMonth = match?.group(1) == 'm' || day.length == 6;
    final Map<String, dynamic> json = await _json(
      _listUri(
        page: 1,
        count: 100,
        sort: 'asc',
        mode: isMonth ? 0 : 2,
        date: day,
      ),
      _referer,
    );
    final List<Map<String, dynamic>> videos = _list(
      _path(json, 'data.list'),
    ).where(_playable).toList();
    final List<Chapter> chapters = <Chapter>[];
    String cover = _logo;
    String description = book.description;
    if (isMonth) {
      for (final MapEntry<String, Map<String, dynamic>> entry
          in _groupVideosByDay(videos).entries) {
        if (entry.key.startsWith(day)) {
          chapters.add(
            Chapter(
              id: _string(entry.value['guid']),
              title:
                  '${int.parse(entry.key.substring(4, 6))} 月 '
                  '${int.parse(entry.key.substring(6, 8))} 日',
              url: '$_page?guid=${_string(entry.value['guid'])}',
            ),
          );
        }
      }
    } else {
      final Map<String, Map<String, dynamic>> daily = _groupVideosByDay(videos);
      final Map<String, dynamic>? full = daily[day];
      if (full != null) {
        cover = _string(full['image']).isEmpty ? _logo : _string(full['image']);
        description = _string(full['brief']);
        chapters.add(
          Chapter(
            id: _string(full['guid']),
            title: '完整版',
            url: '$_page?guid=${_string(full['guid'])}',
          ),
        );
      }
      final Set<String> seen = <String>{};
      for (final Map<String, dynamic> video in videos) {
        final String guid = _string(video['guid']);
        final String title = _string(video['title']);
        if (_isFull(title) || guid.isEmpty || !seen.add(guid)) continue;
        chapters.add(
          Chapter(
            id: guid,
            title: title.replaceFirst(RegExp(r'^\[视频\]'), '').trim(),
            url: '$_page?guid=$guid',
          ),
        );
      }
    }
    if (chapters.isEmpty) throw Exception('$name 没有解析到节目');
    return book.copyWith(
      title: isMonth ? book.title : _dayTitle(day),
      coverUrl: cover,
      description: description,
      chapters: chapters,
    );
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final Uri chapterUri = Uri.parse(chapter.url ?? '');
    final String guid = chapterUri.queryParameters['guid'] ?? '';
    if (!RegExp(r'^[0-9a-fA-F]+$').hasMatch(guid)) {
      throw Exception('$name 节目编号无效');
    }
    final Uri uri = Uri.https(
      'vdn.apps.cntv.cn',
      '/api/getHttpVideoInfo.do',
      <String, String>{'pid': guid},
    );
    final Map<String, dynamic> json = await _json(uri, 'https://tv.cctv.com/');
    final String hls = _string(json['hls_url']);
    if (hls.isEmpty) {
      throw Exception('$name 没有提供播放地址：${_string(json['tip_msg'])}');
    }
    return Playable(
      kind: PlayableKind.stream,
      url: hls,
      mimeType: 'application/vnd.apple.mpegurl',
      headers: <String, String>{
        'Referer': 'https://tv.cctv.com/',
        'X-Media-Type': 'hls',
      },
    );
  }

  Book _dayBook(String date, {required bool isMonth}) => Book.create(
    sourceId: id,
    rawId: date,
    title: isMonth
        ? '新闻联播 ${date.substring(0, 4)} 年 ${int.parse(date.substring(4))} 月'
        : _dayTitle(date),
    coverUrl: _logo,
    description: isMonth ? '当月每天的《新闻联播》完整版。' : '',
    sourceUrl: '$_page?${isMonth ? 'm' : 'd'}=$date',
  );

  List<Book> _groupByDay(List<Map<String, dynamic>> videos) {
    return _groupVideosByDay(videos).entries
        .map((MapEntry<String, Map<String, dynamic>> entry) {
          final Map<String, dynamic> video = entry.value;
          final String day = entry.key;
          return Book.create(
            sourceId: id,
            rawId: day,
            title: _dayTitle(day),
            coverUrl: _string(video['image']).isEmpty
                ? _logo
                : _string(video['image']),
            description: _string(video['brief']),
            sourceUrl: '$_page?d=$day',
          );
        })
        .toList(growable: false);
  }

  Map<String, Map<String, dynamic>> _groupVideosByDay(
    List<Map<String, dynamic>> videos,
  ) {
    final Map<String, Map<String, dynamic>> result =
        <String, Map<String, dynamic>>{};
    for (final Map<String, dynamic> video in videos) {
      final String day = _videoDay(video);
      if (day.isEmpty || !_isFull(_string(video['title']))) continue;
      if (!result.containsKey(day) ||
          _isRerun(result[day]!) && !_isRerun(video)) {
        result[day] = video;
      }
    }
    return result;
  }

  Future<Map<String, dynamic>> _json(Uri uri, String referer) async {
    final http.Response response = await _http.get(
      uri,
      extraHeaders: <String, String>{'Referer': referer},
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}: ${uri.host}');
    }
    final dynamic decoded = jsonDecode(
      await _http.decodeBody(
        response.bodyBytes,
        contentType: response.headers['content-type'],
      ),
    );
    if (decoded is! Map<String, dynamic>) {
      throw Exception('$name 返回了无效 JSON');
    }
    return decoded;
  }

  static List<Map<String, dynamic>> _list(Object? value) {
    if (value is! List) return <Map<String, dynamic>>[];
    return value
        .whereType<Map<dynamic, dynamic>>()
        .map(_map)
        .toList(growable: false);
  }

  static Map<String, dynamic> _map(Object? value) {
    if (value is! Map<dynamic, dynamic>) return <String, dynamic>{};
    return value.map(
      (dynamic key, dynamic item) => MapEntry<String, dynamic>('$key', item),
    );
  }

  static dynamic _path(dynamic value, String path) {
    dynamic current = value;
    for (final String segment in path.split('.')) {
      if (current is Map<dynamic, dynamic>) {
        current = current[segment];
      } else {
        return null;
      }
    }
    return current;
  }

  static bool _playable(Map<String, dynamic> video) =>
      _string(video['guid']).isNotEmpty &&
      _string(video['length']) != '00:00:00';

  static bool _isFull(String title) =>
      title.isNotEmpty && !title.startsWith('[') && title.contains('新闻联播');

  static bool _isRerun(Map<String, dynamic> video) =>
      RegExp(r'21[:：]00').hasMatch(_string(video['title'])) ||
      RegExp(r' 21:').hasMatch(_string(video['time']));

  static String _videoDay(Map<String, dynamic> video) {
    final String title = _string(video['title']);
    final String time = _string(video['time']);
    final Match? match =
        RegExp(r'(20\d{2})-?(\d{2})-?(\d{2})').firstMatch(title) ??
        RegExp(r'(20\d{2})-(\d{2})-(\d{2})').firstMatch(time);
    return match == null
        ? ''
        : '${match.group(1)}${match.group(2)}${match.group(3)}';
  }

  static String? _date(String input) {
    final Match? match =
        RegExp(r'^(20\d{2})(\d{2})(\d{2})?$').firstMatch(input) ??
        RegExp(
          r'^(20\d{2})\s*[-/.年]\s*(\d{1,2})\s*(?:月\s*$|(?:[-/.月]\s*(\d{1,2})\s*日?)?$)',
        ).firstMatch(input);
    if (match == null) return null;
    final int month = int.tryParse(match.group(2) ?? '') ?? 0;
    final int day = int.tryParse(match.group(3) ?? '') ?? 0;
    if (month < 1 || month > 12 || day > 31) return null;
    return '${match.group(1)}${_two(month)}${day == 0 ? '' : _two(day)}';
  }

  static String _two(int value) => value < 10 ? '0$value' : '$value';

  static String _dayTitle(String day) =>
      '新闻联播 ${day.substring(0, 4)}-${day.substring(4, 6)}-${day.substring(6, 8)}';

  static String _string(Object? value) => value == null ? '' : '$value'.trim();

  static String _stripHtml(String value) =>
      html_parser.parseFragment(value).text?.trim() ?? '';

  static const String _searchReferer =
      'https://search.cctv.com/m/search.php?type=video';
}
