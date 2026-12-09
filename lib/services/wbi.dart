import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'http_client.dart';

/// B 站 WBI 签名。只调用公开接口，不做登录态破解。
class WbiSigner {
  WbiSigner({AppHttpClient? httpClient, DateTime Function()? now})
    : _http = httpClient ?? AppHttpClient(),
      _now = now ?? DateTime.now;

  final AppHttpClient _http;
  final DateTime Function() _now;

  static const List<int> mixinKeyEncTab = <int>[
    46,
    47,
    18,
    2,
    53,
    8,
    23,
    32,
    15,
    50,
    10,
    31,
    58,
    3,
    45,
    35,
    27,
    43,
    5,
    49,
    33,
    9,
    42,
    19,
    29,
    28,
    14,
    39,
    12,
    38,
    41,
    13,
    37,
    48,
    7,
    16,
    24,
    55,
    40,
    61,
    26,
    17,
    0,
    1,
    60,
    51,
    30,
    4,
    22,
    25,
    54,
    21,
    56,
    59,
    6,
    63,
    57,
    62,
    11,
    36,
    20,
    34,
    44,
    52,
  ];

  String? _imgKey;
  String? _subKey;
  DateTime? _fetchedAt;

  Future<void> _ensureKeys({bool force = false}) async {
    final fetched = _fetchedAt;
    if (!force &&
        _imgKey != null &&
        _subKey != null &&
        fetched != null &&
        _now().difference(fetched).inHours < 6) {
      return;
    }
    final json = await _http.getJson(
      Uri.https('api.bilibili.com', '/x/web-interface/nav'),
      extraHeaders: <String, String>{'Referer': 'https://www.bilibili.com/'},
    );
    final wbi = json['data']?['wbi_img'];
    if (wbi is! Map) {
      throw Exception('B 站未返回 WBI 密钥');
    }
    _imgKey = _keyFromUrl(wbi['img_url'] as String? ?? '');
    _subKey = _keyFromUrl(wbi['sub_url'] as String? ?? '');
    if (_imgKey!.isEmpty || _subKey!.isEmpty) {
      throw Exception('B 站 WBI 密钥格式异常');
    }
    _fetchedAt = _now();
  }

  String _keyFromUrl(String url) {
    final name = Uri.parse(url).pathSegments.isEmpty
        ? ''
        : Uri.parse(url).pathSegments.last;
    return name.contains('.') ? name.split('.').first : name;
  }

  String mixinKey(String raw) {
    final buffer = StringBuffer();
    for (final index in mixinKeyEncTab) {
      if (index < raw.length) buffer.write(raw[index]);
    }
    final value = buffer.toString();
    return value.length >= 32 ? value.substring(0, 32) : value;
  }

  static String cleanValue(String value) =>
      value.replaceAll(RegExp(r"[!'()*]"), '');

  static String encodeValue(String value) =>
      Uri.encodeQueryComponent(cleanValue(value)).replaceAll('%20', '+');

  Future<Map<String, String>> sign(Map<String, dynamic> params) async {
    await _ensureKeys();
    return signWithKeys(params, _imgKey!, _subKey!);
  }

  Map<String, String> signWithKeys(
    Map<String, dynamic> params,
    String imgKey,
    String subKey,
  ) {
    final signed = <String, String>{};
    params.forEach((String key, dynamic value) {
      signed[key] = value == null ? '' : '$value';
    });
    signed['wts'] = '${_now().millisecondsSinceEpoch ~/ 1000}';
    signed.remove('w_rid');

    final keys = signed.keys.toList()..sort();
    final query = keys
        .map((String key) => '${encodeValue(key)}=${encodeValue(signed[key]!)}')
        .join('&');
    final secret = mixinKey(imgKey + subKey);
    final digest = md5.convert(utf8.encode('$query$secret')).toString();
    signed['w_rid'] = digest;
    return signed;
  }

  Future<Uri> signedUri(
    String host,
    String path,
    Map<String, dynamic> params,
  ) async {
    final signed = await sign(params);
    final query = signed.entries
        .map(
          (MapEntry<String, String> e) =>
              '${encodeValue(e.key)}=${encodeValue(e.value)}',
        )
        .join('&');
    return Uri.parse('https://$host$path?$query');
  }
}
