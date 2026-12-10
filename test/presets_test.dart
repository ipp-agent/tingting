import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tingshu_app/sources/dynamic/source_rule.dart';

/// 仓库里的预设规则包必须都是合法规则：源仓库页会直接拉取并添加。
void main() {
  test('presets/ 下每份规则都能解析并通过校验', () {
    final Directory dir = Directory('presets');
    expect(dir.existsSync(), isTrue, reason: 'presets/ 目录应存在于仓库根');
    final List<File> files = dir
        .listSync()
        .whereType<File>()
        .where((File file) => file.path.endsWith('.json'))
        .toList();
    expect(files, isNotEmpty);

    for (final File file in files) {
      final SourceRule? rule = SourceRule.tryParse(file.readAsStringSync());
      // index.json 是目录元数据，不是规则。
      if (file.path.endsWith('index.json')) {
        expect(rule, isNull, reason: '${file.path} 应为目录元数据而非规则');
        continue;
      }
      expect(rule, isNotNull, reason: '${file.path} 应能解析成规则');
      expect(rule!.validate(), isNull, reason: '${file.path} 校验失败');
    }
  });
}
