import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tingshu_app/services/wbi.dart';
import 'package:tingshu_app/sources/hongguo_source.dart';

void main() {
  test('红果分享链接解析出剧集与分集 ID', () {
    final ids = HongguoSource.parseLink(
      'https://hongguoduanju.com/player/123456789012345/987654321098765?x=1',
    );
    expect(ids.seriesId, '123456789012345');
    expect(ids.chapterId, '987654321098765');
  });

  test('红果 schemeParams 内嵌 JSON 也能解析', () {
    final scheme = Uri.encodeQueryComponent(
      jsonEncode(<String, String>{
        'video_id': '1111222233334444',
        'vid': '5555666677778888',
      }),
    );
    final ids = HongguoSource.parseLink(
      'https://novelquickapp.com/s/abc?schemeParams=$scheme',
    );
    expect(ids.seriesId, '1111222233334444');
    expect(ids.chapterId, '5555666677778888');
  });

  test('WBI 签名添加 wts 与 32 位 w_rid', () {
    final signer = WbiSigner(
      now: () => DateTime.fromMillisecondsSinceEpoch(1700000000000),
    );
    final signed = signer.signWithKeys(
      <String, dynamic>{'foo': 'bar', 'baz': 1919810},
      'abcdef0123456789abcdef0123456789',
      'fedcba9876543210fedcba9876543210',
    );
    expect(signed['wts'], '1700000000');
    expect(signed['w_rid'], hasLength(32));
  });
}
