import 'dart:convert';

import '../models.dart';
import '../services/http_client.dart';
import '../services/text_utils.dart';
import 'source.dart';

/// 央视直播（tv.cctv.com/live）：每个频道是一本书，书里只有一集「直播」。
///
/// 只播央视网页播放器给出的纯音频 HLS 轨（取流接口 JSON 里的
/// `hls_url.hls6`），不下载视频画面。版权原因不让播时接口返回
/// `play == "0"`，此时把央视给的提示原样抛给用户。
class CctvSource extends ContentSource {
  CctvSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  final AppHttpClient _http;

  /// 央视直播页。
  static const String site = 'https://tv.cctv.com/live/';

  /// 网页播放器取流接口：返回一段脚本，`html5VideoData` 里包着 JSON。
  static const String liveApi = 'https://vdn.live.cntv.cn/api2/liveHtml5.do';

  /// 央视公开节目单接口，`serviceId=shiyi` 是网页版使用的固定值。
  static const String epgApi = 'https://api.cntv.cn/epg/epginfo3';

  /// 取流接口的频道参数格式（频道编号拼在后面，如 `pa://cctv_p2p_hdcctv1`）。
  static const String channelPrefix = 'pa://cctv_p2p_hd';

  /// 频道编号与名称，与央视直播页上的频道列表一致。
  static const List<(String, String)> channels = <(String, String)>[
    ('cctv1', 'CCTV-1 综合'),
    ('cctv2', 'CCTV-2 财经'),
    ('cctv3', 'CCTV-3 综艺'),
    ('cctv4', 'CCTV-4 中文国际（亚）'),
    ('cctveurope', 'CCTV-4 中文国际（欧）'),
    ('cctvamerica', 'CCTV-4 中文国际（美）'),
    ('cctv5', 'CCTV-5 体育'),
    ('cctv5plus', 'CCTV-5+ 体育赛事'),
    ('cctv6', 'CCTV-6 电影'),
    ('cctv7', 'CCTV-7 国防军事'),
    ('cctv8', 'CCTV-8 电视剧'),
    ('cctvjilu', 'CCTV-9 纪录'),
    ('cctv10', 'CCTV-10 科教'),
    ('cctv11', 'CCTV-11 戏曲'),
    ('cctv12', 'CCTV-12 社会与法'),
    ('cctv13', 'CCTV-13 新闻'),
    ('cctvchild', 'CCTV-14 少儿'),
    ('cctv15', 'CCTV-15 音乐'),
    ('cctv16', 'CCTV-16 奥林匹克'),
    ('cctv17', 'CCTV-17 农业农村'),
  ];

  @override
  String get id => 'cctv_live';

  @override
  String get name => '央视直播';

  @override
  double get rating => 4.5;

  @override
  String get description => '央视各频道的电视直播，只播声音（纯音频流）。部分时段因版权限制不能播放。';

  @override
  String get group => '电台直播';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => const <String>['央视频道'];

  /// 按频道编号取名称，编号不认识时抛异常而不是静默返回空书。
  static (String, String) channelOf(String code) {
    for (final (String channelCode, String channelName) in channels) {
      if (channelCode == code) return (channelCode, channelName);
    }
    throw Exception('没有这个央视频道：$code');
  }

  Chapter _liveChapter(String code) => Chapter(
    id: 'cctv-live:$code',
    title: '直播',
    url: 'cctv-live:$code',
    extra: <String, dynamic>{'live': true, 'channel': code},
  );

  Book _book(String code, {Map<String, dynamic>? entry}) {
    final (String channelCode, String channelName) = channelOf(code);
    final String now = '${entry?['isLive'] ?? ''}'.trim();
    return Book.create(
      sourceId: id,
      rawId: channelCode,
      title: channelName,
      author: '央视',
      coverUrl: '',
      description: now.isEmpty ? '电视直播（纯音频）' : '正在播：$now',
      sourceUrl: '$site$channelCode',
      category: '央视频道',
      chapters: <Chapter>[_liveChapter(channelCode)],
      extra: <String, dynamic>{'channel': channelCode},
    );
  }

  /// 频道编号：优先取书籍 extra，其次从章节 id 里解析。
  String _codeOf(Book book, Chapter? chapter) {
    final String fromExtra = '${book.extra['channel'] ?? ''}';
    if (fromExtra.isNotEmpty) return fromExtra;
    final String raw = '${chapter?.extra['channel'] ?? ''}';
    if (raw.isNotEmpty) return raw;
    final String url = chapter?.url ?? '';
    final Match? match = RegExp(r'^cctv-live:([a-z0-9]+)$').firstMatch(url);
    if (match != null) return match.group(1)!;
    throw Exception('无法识别的央视频道：${book.title}');
  }

  /// 当天日期（北京时间 `yyyyMMdd`），节目单按北京时间排。
  static String beijingDay(DateTime time) {
    final DateTime beijing = time.toUtc().add(const Duration(hours: 8));
    String two(int value) => value.toString().padLeft(2, '0');
    return '${beijing.year}${two(beijing.month)}${two(beijing.day)}';
  }

  /// 秒级时间戳转北京时间 `HH:mm`。
  static String beijingHm(int seconds) {
    if (seconds <= 0) return '';
    final DateTime beijing = DateTime.fromMillisecondsSinceEpoch(
      seconds * 1000,
      isUtc: true,
    ).add(const Duration(hours: 8));
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(beijing.hour)}:${two(beijing.minute)}';
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse('$value') ?? 0;
  }

  /// 节目单只是附加信息：取不到时返回 null，频道列表照常可用。
  Future<Map<String, dynamic>?> _guide(List<String> codes) async {
    if (codes.isEmpty) return null;
    final String day = beijingDay(DateTime.now());
    final Uri uri = Uri.parse(
      '$epgApi?serviceId=shiyi&d=$day&c=${codes.join(',')}',
    );
    final Map<String, dynamic> json;
    try {
      json = await _http.getJson(
        uri,
        extraHeaders: <String, String>{'Referer': site},
      );
    } catch (_) {
      return null;
    }
    return json;
  }

  static Map<String, dynamic>? _entry(
    Map<String, dynamic>? guide,
    String code,
  ) {
    final Object? item = guide?[code];
    return item is Map<String, dynamic> ? item : null;
  }

  String _describe(Map<String, dynamic>? entry) {
    if (entry == null) return '电视直播（纯音频）。节目单暂时取不到。';
    final StringBuffer buffer = StringBuffer();
    final String current = '${entry['isLive'] ?? ''}'.trim();
    if (current.isNotEmpty) buffer.writeln('正在播：$current');
    final Object? programs = entry['program'];
    if (programs is List && programs.isNotEmpty) {
      buffer.writeln('今天的节目（北京时间）：');
      final int now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      for (final dynamic item in programs) {
        if (item is! Map) continue;
        final int start = _asInt(item['st']);
        final int end = _asInt(item['et']);
        final bool on = start <= now && now < end;
        buffer.writeln(
          '${on ? '▶' : ' '} ${beijingHm(start)} ${item['t'] ?? ''}',
        );
      }
    }
    final String text = buffer.toString().trim();
    return text.isEmpty ? '电视直播（纯音频）。' : text;
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final List<String> codes = channels
        .map(((String, String) channel) => channel.$1)
        .toList();
    final Map<String, dynamic>? guide = await _guide(codes);
    return codes
        .map((String code) => _book(code, entry: _entry(guide, code)))
        .toList();
  }

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String query = keyword.replaceAll(RegExp(r'\s+'), '').toLowerCase();
    if (query.isEmpty) return <Book>[];
    // 央视只有固定频道，搜索就是在这份频道表里按名字 / 编号找。
    final List<String> codes = <String>[];
    for (final (String code, String name) in channels) {
      final String flat = name.replaceAll(RegExp(r'\s+'), '').toLowerCase();
      if (flat.contains(query) ||
          code.contains(query) ||
          flat.contains('cctv-$query')) {
        codes.add(code);
      }
    }
    if (codes.isEmpty || page > 1) return <Book>[];
    final Map<String, dynamic>? guide = await _guide(codes);
    return codes
        .map((String code) => _book(code, entry: _entry(guide, code)))
        .toList();
  }

  @override
  Future<Book> detail(Book book) async {
    final String code = _codeOf(book, null);
    final Map<String, dynamic>? guide = await _guide(<String>[code]);
    return book.copyWith(
      description: _describe(_entry(guide, code)),
      chapters: <Chapter>[_liveChapter(code)],
    );
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final String code = _codeOf(book, chapter);
    final Uri uri = Uri.parse(
      '$liveApi?channel=$channelPrefix$code&client=html5',
    );
    final String text = await _http.getText(
      uri,
      extraHeaders: <String, String>{'Referer': site},
    );
    final Map<String, dynamic> data = _payload(text);
    if ('${data['play'] ?? ''}' == '0') {
      final String tip = '${data['tip_msg'] ?? ''}'.trim();
      throw Exception(tip.isEmpty ? '央视这个时段暂不提供该频道的直播' : tip);
    }
    final Object? hls = data['hls_url'];
    final String stream = TextUtils.fixUrl(
      hls is Map ? '${hls['hls6'] ?? ''}' : '',
    );
    final Uri? parsed = Uri.tryParse(stream);
    if (parsed == null ||
        (parsed.scheme != 'http' && parsed.scheme != 'https')) {
      throw Exception('央视没有给出这个频道的音频流');
    }
    return Playable(
      kind: PlayableKind.audio,
      url: stream,
      live: true,
      headers: <String, String>{'X-Media-Type': 'hls', 'Referer': site},
      mimeType: 'application/vnd.apple.mpegurl',
    );
  }

  /// 取流接口返回 `var html5VideoData = '{...}';getHtml5VideoData(...)`，
  /// 也可能直接是 JSON，两种都接受。
  static Map<String, dynamic> _payload(String text) {
    final Match? match = RegExp(r"html5VideoData\s*=\s*'([\s\S]*?)';")
        .firstMatch(text);
    final String raw = (match?.group(1) ?? text)
        .replaceAll('\uFEFF', '')
        .trim();
    final dynamic decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      throw Exception('央视直播接口返回了无法识别的数据');
    }
    if (decoded is! Map<String, dynamic>) {
      throw Exception('央视直播接口返回了无法识别的数据');
    }
    return decoded;
  }
}
