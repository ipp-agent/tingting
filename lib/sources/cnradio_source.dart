import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../models.dart';
import '../services/http_client.dart';
import 'source.dart';

/// 云听（央广）全国广播电台：每个电台是一本书。
///
/// 第一集是「直播」（`live: true`，不能拖动、不记进度）；央广的全国频道
/// 还能回听最近几天已经播完的节目，那些是普通音频，可以拖动。
class CnRadioSource extends ContentSource {
  CnRadioSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  final AppHttpClient _http;

  /// 云听公开 H5 接口域名。
  static const String api = 'https://ytmsout.radio.cn';

  /// 云听网页版接口的公开签名密钥：参数按名字排序后与 timestamp、该密钥
  /// 拼在一起做 MD5（大写），作为 `sign` 请求头。这是网页 H5 里公开的值。
  static const String signKey = 'f0fc4c668392f9f9a447e48584c214ee';

  /// 地区列表（名称 → 省份代码），取自云听公开的省份接口；`央广` 是代码 0。
  static const Map<String, int> provinces = <String, int>{
    '央广': 0,
    '安徽': 340000,
    '北京': 110000,
    '重庆': 500000,
    '福建': 350000,
    '甘肃': 620000,
    '广东': 440000,
    '广西': 450000,
    '贵州': 520000,
    '海南': 460000,
    '河北': 130000,
    '河南': 410000,
    '黑龙江': 230000,
    '湖北': 420000,
    '湖南': 430000,
    '吉林': 220000,
    '江苏': 320000,
    '江西': 360000,
    '辽宁': 210000,
    '内蒙古': 150000,
    '宁夏': 640000,
    '青海': 630000,
    '山东': 370000,
    '山西': 140000,
    '陕西': 610000,
    '上海': 310000,
    '四川': 510000,
    '西藏': 540000,
    '新疆': 650000,
    '新疆兵团': 660000,
    '云南': 530000,
    '浙江': 330000,
  };

  /// 回听列出最近几天播完的节目。
  static const int replayDays = 7;

  List<Book>? _stationCache;
  Set<String>? _replayableIds;

  @override
  String get id => 'cnradio';

  @override
  String get name => '云听电台';

  @override
  double get rating => 4.0;

  @override
  String get description => '央广「云听」的广播电台直播：中国之声、经济之声和各省市电台，央广频道可回听最近 7 天节目。';

  @override
  String get group => '电台直播';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => provinces.keys.toList(growable: false);

  static int asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse('$value') ?? 0;
  }

  static String asText(Object? value) => value == null ? '' : '$value'.trim();

  /// 带签名的接口调用。参数按名字排序后拼上 timestamp 与公开密钥做 MD5。
  Future<Map<String, dynamic>> _request(
    String path,
    Map<String, String> params,
  ) async {
    final String timestamp = DateTime.now().millisecondsSinceEpoch.toString();
    final List<String> pairs = params.entries
        .map((MapEntry<String, String> entry) => '${entry.key}=${entry.value}')
        .toList();
    pairs.sort();
    final String signSource = <String>[
      ...pairs,
      'timestamp=$timestamp',
      'key=$signKey',
    ].join('&');
    final String sign = md5
        .convert(utf8.encode(signSource))
        .toString()
        .toUpperCase();
    final Uri uri = Uri.parse(
      '$api$path?${<String>[...pairs, 'timestamp=$timestamp'].join('&')}',
    );
    final Map<String, dynamic> json = await _http.getJson(
      uri,
      extraHeaders: <String, String>{
        'equipmentId': '0000',
        'platformCode': 'WEB',
        'timestamp': timestamp,
        'sign': sign,
        'Content-Type': 'application/json',
      },
    );
    final int code = asInt(json['code']);
    if (code != 0) {
      final String message = asText(json['message']);
      throw Exception('云听：${message.isEmpty ? '接口返回错误 $code' : message}');
    }
    return json;
  }

  Future<List<Map<dynamic, dynamic>>> _list(
    String path,
    Map<String, String> params,
    String label,
  ) async {
    final Map<String, dynamic> json = await _request(path, params);
    final Object? data = json['data'];
    if (data is! List) throw Exception('云听「$label」接口返回结构异常');
    return data.whereType<Map<dynamic, dynamic>>().toList();
  }

  Chapter _liveChapter(String contentId) => Chapter(
    id: '$contentId:live',
    title: '直播',
    url: 'cnradio-live:$contentId',
    extra: <String, dynamic>{'live': true},
  );

  Book _bookFromStation(Map<dynamic, dynamic> station, int provinceCode) {
    final String contentId = asText(station['contentId']);
    final String title = asText(station['title']);
    if (contentId.isEmpty || title.isEmpty) {
      throw Exception('云听返回的电台数据不完整');
    }
    return Book.create(
      sourceId: id,
      rawId: contentId,
      title: title,
      author: '广播电台',
      coverUrl: asText(station['image']),
      description: asText(station['subtitle']),
      sourceUrl: 'https://www.radio.cn/',
      category: _provinceName(provinceCode),
      chapters: <Chapter>[_liveChapter(contentId)],
      extra: <String, dynamic>{'provinceCode': provinceCode},
    );
  }

  static String _provinceName(int code) {
    for (final MapEntry<String, int> entry in provinces.entries) {
      if (entry.value == code) return entry.key;
    }
    return '广播';
  }

  /// 某个地区的电台列表。
  Future<List<Map<dynamic, dynamic>>> _stations(int provinceCode) {
    return _list('/web/appBroadcast/list', <String, String>{
      'categoryId': '0',
      'provinceCode': '$provinceCode',
    }, '电台列表');
  }

  /// 接口没有搜索：把各地区的电台都取一遍，在本地按名字找。
  Future<List<Book>> _allStations() async {
    final List<Book> cached = _stationCache ?? <Book>[];
    if (cached.isNotEmpty) return cached;
    final List<int> codes = provinces.values.toList();
    final List<Book> books = <Book>[];
    int failed = 0;
    const int batchSize = 6;
    for (int start = 0; start < codes.length; start += batchSize) {
      final int end = start + batchSize > codes.length
          ? codes.length
          : start + batchSize;
      final List<List<Book>?> results = await Future.wait(
        codes.sublist(start, end).map((int code) async {
          try {
            final List<Map<dynamic, dynamic>> stations = await _stations(code);
            return stations
                .map((Map<dynamic, dynamic> s) => _bookFromStation(s, code))
                .toList();
          } catch (_) {
            return null;
          }
        }),
      );
      for (final List<Book>? result in results) {
        if (result == null) {
          failed++;
          continue;
        }
        books.addAll(result);
      }
    }
    if (books.isEmpty) {
      throw Exception('云听电台目录取不到（$failed 个地区请求全部失败）');
    }
    _stationCache = books;
    return books;
  }

  /// 能回听的电台编号（央广的全国频道）。一次运行内只问一次。
  Future<Set<String>> _replayable() async {
    final Set<String>? cached = _replayableIds;
    if (cached != null) return cached;
    final List<Map<dynamic, dynamic>> list = await _list(
      '/web/appBroadcast/listenbackList',
      <String, String>{'provinceCode': ''},
      '可回听电台',
    );
    final Set<String> ids = list
        .map((Map<dynamic, dynamic> item) => asText(item['id']))
        .where((String value) => value.isNotEmpty)
        .toSet();
    _replayableIds = ids;
    return ids;
  }

  static String _dayString(DateTime time) {
    final DateTime beijing = time.toUtc().add(const Duration(hours: 8));
    String two(int value) => value.toString().padLeft(2, '0');
    return '${beijing.year}-${two(beijing.month)}-${two(beijing.day)}';
  }

  static String _titleOf(Map<dynamic, dynamic> program) {
    final int start = asInt(program['startTime']);
    if (start <= 0) return asText(program['programName']);
    // 节目时间按北京时间展示，不跟随设备时区。
    final DateTime time = DateTime.fromMillisecondsSinceEpoch(
      start,
      isUtc: true,
    ).add(const Duration(hours: 8));
    final String name = asText(program['programName']);
    return '${time.month}月${time.day}日 '
        '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')} $name';
  }

  /// 最近几天已播完的节目，新的一天在前，同一天按时间先后。
  Future<List<Chapter>> _replays(String contentId) async {
    final List<Chapter> chapters = <Chapter>[];
    final Set<String> seen = <String>{};
    final int now = DateTime.now().millisecondsSinceEpoch;
    for (int index = 0; index < replayDays; index++) {
      final DateTime day = DateTime.now().subtract(Duration(days: index));
      final String date = _dayString(day);
      final List<Map<dynamic, dynamic>> list = await _list(
        '/web/appProgram/listByDate',
        <String, String>{'broadcastId': contentId, 'date': date},
        '回听节目',
      );
      final List<Map<dynamic, dynamic>> playable =
          list.where((Map<dynamic, dynamic> program) {
            final String url = asText(program['playUrlHigh']).isEmpty
                ? asText(program['playUrlLow'])
                : asText(program['playUrlHigh']);
            return url.isNotEmpty &&
                asInt(program['enableStatus']) != 0 &&
                asInt(program['endTime']) <= now;
          }).toList()..sort(
            (Map<dynamic, dynamic> a, Map<dynamic, dynamic> b) =>
                asInt(a['startTime']).compareTo(asInt(b['startTime'])),
          );
      for (final Map<dynamic, dynamic> program in playable) {
        final String url = asText(program['playUrlHigh']).isEmpty
            ? asText(program['playUrlLow'])
            : asText(program['playUrlHigh']);
        final String chapterId = asText(program['id']);
        if (chapterId.isEmpty || !seen.add(chapterId)) continue;
        final int start = asInt(program['startTime']);
        final int end = asInt(program['endTime']);
        chapters.add(
          Chapter(
            id: chapterId,
            title: _titleOf(program),
            url: url,
            duration: end > start ? Duration(milliseconds: end - start) : null,
            extra: <String, dynamic>{
              'live': false,
              'broadcastDate': date,
              'startTime': start,
            },
          ),
        );
      }
    }
    return chapters;
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final String name = category.trim();
    final int? code = name.isEmpty ? provinces['央广'] : provinces[name];
    if (code == null) throw Exception('云听没有这个地区：$name');
    final List<Map<dynamic, dynamic>> stations = await _stations(code);
    return stations
        .map((Map<dynamic, dynamic> s) => _bookFromStation(s, code))
        .toList();
  }

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final List<String> words = keyword
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((String word) => word.isNotEmpty)
        .toList();
    if (words.isEmpty || page > 1) return <Book>[];
    final List<Book> all = await _allStations();
    return all
        .where((Book book) {
          final String title = book.title.toLowerCase();
          return words.every((String word) => title.contains(word));
        })
        .take(60)
        .toList();
  }

  @override
  Future<Book> detail(Book book) async {
    final List<Chapter> chapters = <Chapter>[_liveChapter(book.rawId)];
    String description = book.description;
    try {
      final Set<String> replayable = await _replayable();
      if (replayable.contains(book.rawId)) {
        chapters.addAll(await _replays(book.rawId));
      }
    } catch (_) {
      // 回听是附加能力：取不到时直播照常可听，只在简介里说明。
      description = '$description\n（最近的回听节目暂时取不到）'.trim();
    }
    return book.copyWith(chapters: chapters, description: description);
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final bool live = chapter.extra['live'] == true;
    if (!live) {
      final Uri? uri = Uri.tryParse(chapter.url ?? '');
      if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
        throw Exception('这条回听节目没有可播放的地址');
      }
      return Playable(kind: PlayableKind.audio, url: uri.toString());
    }
    // 直播地址带时效，每次播放都到电台所在地区现取。
    final int provinceCode = asInt(book.extra['provinceCode']);
    final List<Map<dynamic, dynamic>> stations = await _stations(provinceCode);
    Map<dynamic, dynamic>? found;
    for (final Map<dynamic, dynamic> station in stations) {
      if (asText(station['contentId']) == book.rawId) {
        found = station;
        break;
      }
    }
    if (found == null) throw Exception('云听里已经找不到这个电台：${book.title}');
    for (final String key in <String>[
      'mp3PlayUrlHigh',
      'playUrlMulti',
      'mp3PlayUrlLow',
      'playUrlLow',
    ]) {
      final String url = asText(found[key]);
      if (url.startsWith('http')) {
        return Playable(kind: PlayableKind.audio, url: url, live: true);
      }
    }
    throw Exception('这个电台暂时没有直播信号');
  }
}
