import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tingshu_app/sources/plugins/plugin_package.dart';
import 'package:tingshu_app/sources/plugins/shun_sources_v57_adapter.dart';

PluginPackage _package({
  String name = 'ShunSources',
  String version = '5.7',
  bool includeXimalaya = true,
  bool includeYtysxs = true,
}) {
  final List<PluginScript> scripts = <PluginScript>[
    const PluginScript(
      path: 'api.js',
      code: "registerSource({id: 'c893546d95f84db194046bd8de5dbcbb'}, "
          "{id: 'f5b0d8e27a3c4169b4e2c70d9a61f8b3'}, "
          "{id: '6e2f9a8c41b74d0e9c35a7d1f08b6e42'}, "
          "{id: 'c98a21452583434da5cfef8be16b71d6'}, "
          "{id: 'ab0a5474cd6a40e3ba65045addad390a'}, "
          "{id: '502efedf0613460a9967d9e86ce2b24c'}, "
          "{id: 'a6d1c3f08b2e4759b8e0f4a27c915d36'}, "
          "{id: 'b3a8f6d1c27e4f95a0d4e8b6c19f3a57'}, "
          "{id: 'e8c2a5d47f1b4936b0d7a3c9e6f41b05'}, "
          "{id: '4a3ed84e5cf841609ed4d7f790fc7fbf'}, "
          "{id: '9d3c7a15e8b24f60a1c5d79e3b04f862'}, "
          "{id: '7c4e1b9d5a2f48e3b6d0a9c3e5f17d28'});",
    ),
    if (includeXimalaya)
      const PluginScript(
        path: 'ximalaya.js',
        code: "registerSource({id: '6e2b9c4d8a1f4d37b5c0e73a9f1d2b64'});",
      ),
    const PluginScript(
      path: 'cctv.js',
      code: "registerSource({id: '5b2e9c7a41d84f0e9a3c6d18e7f2b045'});",
    ),
    const PluginScript(
      path: 'cms.js',
      code: "registerSource({id: 'd87f1316fa2e41a299074e2b0c086a17'}, "
          "{id: 'c3c5bdc9145c4200a38e9a3558861e98'}, "
          "{id: 'f04408546017411c890d4d72325a67ec'}, "
          "{id: '63a4f98615394edea416ba5fd15b569d'}, "
          "{id: 'c1bf15e52e0841a1bc621a0a18bdeaea'}, "
          "{id: '488676f5ccf8455aa7770cbd197fd500'});",
    ),
    const PluginScript(
      path: 'podcast.js',
      code: "registerSource({id: '24d2503a8b32407fab5ca4a348666e15'});",
    ),
    const PluginScript(
      path: 'radio.js',
      code: "registerSource({id: 'c5a8e1f27b3d4c90a6e4d82f1b7c3e59'}, "
          "{id: '564dc6f02740417b99ec2876d5463a71'});",
    ),
    const PluginScript(
      path: 'tingtingfm.js',
      code: "registerSource({id: '704f356ff05c47b9a872f50d3216e8a5'});",
    ),
    if (includeYtysxs)
      const PluginScript(
        path: 'ytysxs.js',
        code: "registerSource({id: '83a7db674cf84d38b4a75806a4eb86d2'});",
      ),
      const PluginScript(
        path: 'zblog.js',
        code: "registerSource({id: 'a20ead64890d4b1b8fd2a6e5d7b21d43'});",
      ),
      const PluginScript(
        path: 'sites.js',
        code: "registerSource({id: 'accbef4f823c4cc9ae76ba24688c67f6'}, "
            "{id: '405d26b44ad24b25a450ede64bac682f'}, "
            "{id: 'f2b9d4a61c7e48f3a5d08e3b7c1a9d54'}, "
            "{id: 'c9e4f7a20b6d4183a7f5d02e8b3c6a19'}, "
            "{id: '966475a6c66a47408449a6cfa7696fb0'});",
      ),
  ];
  return PluginPackage(
    manifest: PluginManifest(
      name: name,
      version: version,
      scripts: scripts.map((PluginScript script) => script.path).toList(),
    ),
    scripts: scripts,
    archiveBytes: Uint8List(0),
    hasManifest: true,
  );
}

void main() {
  test('ShunSources 5.7 映射为三十一个适配源', () {
    final sources = ShunSourcesV57Adapter.adapt(_package())!;

    expect(sources.map((source) => source.id), <String>[
      'shun_bilibili',
      'shun_ximalaya',
      'shun_tingzhongguo',
      'shun_lrts',
      'shun_netease_podcast',
      'shun_baijiajiangtan',
      'shun_shuyin_fm',
      'shun_bookan',
      'shun_yuntu',
      'shun_cctv_live',
      'shun_cctv_audio',
      'shun_xinli_fm',
      'shun_nianyin',
      'shun_youting',
      'shun_leting8',
      'shun_ting78',
      'shun_jiongzei',
      'shun_22ting',
      'shun_pingshu5',
      'shun_tingshuwang',
      'shun_diantaiwang',
      'shun_vbus',
      'shun_apple_podcast',
      'shun_cloud_radio',
      'shun_global_radio',
      'shun_tingtingfm',
      'shun_ytysxs',
      'shun_psmp3',
      'shun_kuwo',
      'shun_cctv_news',
      'shun_tingyou',
    ]);
    expect(sources[0].loginCookieKeys, contains('SESSDATA'));
    expect(sources[1].loginCookieKeys, contains('1&_token'));
    expect(sources[1].signatureHeader, 'xm-sign');
    expect(sources[2].name, '听中国');
    expect(sources[3].name, '懒人听书');
    expect(sources[4].name, '网易云播客');
    expect(sources[5].name, '百家讲坛');
    expect(sources[6].name, '书音FM');
    expect(sources[7].name, '博看有声');
    expect(sources[8].name, '云图有声');
    expect(sources[9].name, '央视直播');
    expect(sources[10].name, '央视听音');
    expect(sources[11].name, '心理FM');
    expect(sources[12].name, '念音网');
    expect(sources[13].name, '有听网');
    expect(sources[14].name, '乐听吧');
    expect(sources[15].name, '米听书');
    expect(sources[16].name, '囧贼听书网');
    expect(sources[17].name, '一夜幻听');
    expect(sources[18].name, '单田芳评书网');
    expect(sources[19].name, '听书网');
    expect(sources[20].name, '电台网');
    expect(sources[21].name, '声音巴士');
    expect(sources[22].name, 'Apple博客');
    expect(sources[23].name, '云听');
    expect(sources[24].name, '全球电台');
    expect(sources[25].name, '听听FM');
    expect(sources[26].name, '悦听有声书');
    expect(sources[27].name, '评书随身听');
    expect(sources[28].name, '酷我畅听');
    expect(sources[29].name, '新闻联播');
    expect(sources[30].name, '听友听书');
  });

  test('其他包、版本或缺少适配源脚本时不套用此适配器', () {
    expect(ShunSourcesV57Adapter.adapt(_package(name: 'Other')), isNull);
    expect(ShunSourcesV57Adapter.adapt(_package(version: '5.6')), isNull);
    expect(
      ShunSourcesV57Adapter.adapt(_package(includeXimalaya: false)),
      isNull,
    );
    expect(
      ShunSourcesV57Adapter.adapt(_package(includeYtysxs: false)),
      isNull,
    );
  });
}
