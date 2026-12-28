import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../sources/dynamic/source_rule.dart';

/// 随应用编译的内置 JSON 规则源。
///
/// `presets/` 里的这几份规则同时充当「可导入的示例」和「内置内容源」：
/// 资源在 `pubspec.yaml` 的 `assets:` 里声明，启动时读出来注册成
/// `builtin_` 前缀的 [DynamicSource]，但**默认不启用**，仍由用户在源仓库里勾选。
class BuiltinRules {
  const BuiltinRules._();

  /// 参与内置源的文件名清单：以后增删内置规则只改这里。
  ///
  /// `pubspec.yaml` 里声明的是整个 `presets/` 目录，新增文件不用再改 pubspec。
  static const List<String> files = <String>[
    'presets/radio-browser.json',
    'presets/internet-archive.json',
    'presets/librivox.json',
  ];

  /// 逐份读取并校验，单份出错只跳过它，不影响启动。
  static Future<List<SourceRule>> load() async {
    final List<SourceRule> rules = <SourceRule>[];
    for (final String path in files) {
      try {
        final String text = await rootBundle.loadString(path);
        final SourceRule? rule = SourceRule.tryParse(text);
        if (rule == null) {
          debugPrint('内置规则 $path 不是合法 JSON 规则，已跳过');
          continue;
        }
        final String? error = rule.validate();
        if (error != null) {
          debugPrint('内置规则 $path 校验失败（$error），已跳过');
          continue;
        }
        rules.add(rule);
      } catch (error) {
        debugPrint('内置规则 $path 读取失败：$error');
      }
    }
    return List<SourceRule>.unmodifiable(rules);
  }
}
