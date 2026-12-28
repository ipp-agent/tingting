import 'dart:async';

import 'package:flutter/foundation.dart';

import '../sources/plugins/js_engine_adapter.dart';
import '../sources/plugins/js_plugin_source.dart';
import '../sources/plugins/shun_sources_v57_adapter.dart';
import '../sources/registry.dart';
import '../sources/source.dart';
import 'plugin_store.dart';

/// 将启用的 ZIP/JS 包和已知兼容包加载为内容源，并负责引擎生命周期。
class PluginSourceManager extends ChangeNotifier {
  PluginSourceManager({
    required this.store,
    required this.registry,
    required this.engineFactory,
  }) {
    store.addListener(_onStoreChanged);
  }

  final PluginStore store;
  final SourceRegistry registry;
  final JsEngineFactory engineFactory;

  final List<JsEngineAdapter> _engines = <JsEngineAdapter>[];
  final Map<String, String> _loadErrors = <String, String>{};
  int _generation = 0;
  String? _signature;
  bool _disposed = false;

  Map<String, String> get loadErrors =>
      Map<String, String>.unmodifiable(_loadErrors);

  Future<void> initialize() async {
    await store.ready;
    await reload();
  }

  void _onStoreChanged() {
    final String signature = _currentSignature();
    if (signature == _signature) return;
    _signature = signature;
    unawaited(reload());
  }

  String _currentSignature() {
    final List<String> values =
        store.plugins
            .where((PluginInstallation item) => item.enabled)
            .map(
              (PluginInstallation item) =>
                  '${item.id}:${item.updatedAt.millisecondsSinceEpoch}',
            )
            .toList()
          ..sort();
    return values.join('|');
  }

  Future<void> reload() async {
    if (_disposed) return;
    final int generation = ++_generation;
    _signature = _currentSignature();
    final List<ContentSource> sources = <ContentSource>[];
    final List<ContentSource> adaptedSources = <ContentSource>[];
    final List<JsEngineAdapter> engines = <JsEngineAdapter>[];
    final Map<String, String> errors = <String, String>{};

    for (final PluginInstallation installation in store.plugins) {
      if (!installation.enabled) continue;
      final List<ContentSource>? adapted = ShunSourcesV57Adapter.adapt(
        installation.package,
      );
      if (adapted != null) {
        adaptedSources.addAll(adapted);
        continue;
      }
      final JsEngineAdapter engine = engineFactory();
      try {
        final List<JsPluginSource> loaded = await JsPluginSource.load(
          installation.package,
          engine,
          host: store.hostFor(installation.id),
        );
        engines.add(engine);
        sources.addAll(loaded);
      } catch (error) {
        errors[installation.id] = '$error';
      }
    }

    if (_disposed || generation != _generation) {
      await Future.wait<void>(
        engines.map((JsEngineAdapter engine) => engine.dispose()),
      );
      return;
    }
    final List<JsEngineAdapter> previous = List<JsEngineAdapter>.of(_engines);
    _engines
      ..clear()
      ..addAll(engines);
    registry.replaceByPrefix('js_', sources);
    registry.replaceByPrefix('shun_', adaptedSources);
    _loadErrors
      ..clear()
      ..addAll(errors);
    await Future.wait<void>(
      previous.map((JsEngineAdapter engine) => engine.dispose()),
    );
    notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _generation += 1;
    store.removeListener(_onStoreChanged);
    registry.replaceByPrefix('js_', const <ContentSource>[]);
    registry.replaceByPrefix('shun_', const <ContentSource>[]);
    final List<JsEngineAdapter> engines = List<JsEngineAdapter>.of(_engines);
    _engines.clear();
    unawaited(
      Future.wait<void>(
        engines.map((JsEngineAdapter engine) => engine.dispose()),
      ),
    );
    super.dispose();
  }
}
