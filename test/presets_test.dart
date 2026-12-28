import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tingshu_app/services/builtin_rules.dart';
import 'package:tingshu_app/sources/dynamic/dynamic_source.dart';
import 'package:tingshu_app/sources/dynamic/source_rule.dart';
import 'package:tingshu_app/sources/registry.dart';
import 'package:tingshu_app/sources/source.dart';

/// 仓库里的预设规则包必须都是合法规则：它们既随应用编译成内置源，
/// 也能用 raw 链接导入到「我的书源」。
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
      expect(rule, isNotNull, reason: '${file.path} 应能解析成规则');
      expect(rule!.validate(), isNull, reason: '${file.path} 校验失败');
    }
  });

  test('内置规则有 2 份、id 唯一，且 builtin_ 前缀不与已有源冲突', () {
    // 走 dart:io 直接读文件：内置规则的内容与仓库里的文件必须一致，
    // 资源清单（BuiltinRules.files）也据此校验。
    final List<SourceRule> rules = <SourceRule>[];
    for (final String path in BuiltinRules.files) {
      final File file = File(path);
      expect(file.existsSync(), isTrue, reason: '$path 应存在于仓库根');
      final SourceRule? rule = SourceRule.tryParse(file.readAsStringSync());
      expect(rule, isNotNull, reason: '$path 应能解析成规则');
      expect(rule!.validate(), isNull, reason: '$path 校验失败');
      rules.add(rule);
    }
    expect(rules.length, 2);

    final Set<String> ruleIds = rules.map((SourceRule rule) => rule.id).toSet();
    expect(ruleIds.length, rules.length, reason: '内置规则 id 不能重复');

    final Set<String> registeredIds = SourceRegistry().sources
        .map((ContentSource source) => source.id)
        .toSet();
    for (final SourceRule rule in rules) {
      final String id = DynamicSource(rule, idPrefix: 'builtin_').id;
      expect(id, 'builtin_${rule.id}');
      expect(id, startsWith('builtin_'));
      expect(registeredIds.contains(id), isFalse, reason: '$id 与内置实现的 id 冲突');
    }
  });
}
