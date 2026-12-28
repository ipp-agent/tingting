import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class RadioStation {
  const RadioStation({
    required this.id,
    required this.name,
    required this.url,
    this.category = '我的电台',
    this.coverUrl = '',
  });

  final String id;
  final String name;
  final String url;
  final String category;
  final String coverUrl;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'url': url,
    'category': category,
    'coverUrl': coverUrl,
  };

  factory RadioStation.fromJson(Map<String, dynamic> json) => RadioStation(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    url: json['url'] as String? ?? '',
    category: json['category'] as String? ?? '我的电台',
    coverUrl: json['coverUrl'] as String? ?? '',
  );

  String? validate() {
    if (name.trim().isEmpty) return '请填写电台名称';
    final Uri? uri = Uri.tryParse(url.trim());
    if (uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      return '直播地址必须是有效的 http/https URL';
    }
    return null;
  }
}

class CustomRadioStore extends ChangeNotifier {
  CustomRadioStore([this._prefs]) {
    _load();
  }

  static const String _key = 'custom_radio_stations_v1';
  final SharedPreferences? _prefs;
  List<RadioStation> _stations = <RadioStation>[];

  List<RadioStation> get stations => List<RadioStation>.unmodifiable(_stations);

  void _load() {
    final String raw = _prefs?.getString(_key) ?? '';
    if (raw.isEmpty) return;
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! List) return;
      _stations = <RadioStation>[
        for (final dynamic item in decoded)
          if (item is Map)
            RadioStation.fromJson(Map<String, dynamic>.from(item)),
      ].where((RadioStation station) => station.validate() == null).toList();
    } catch (_) {
      _stations = <RadioStation>[];
    }
  }

  Future<String?> save(RadioStation station) async {
    final String? error = station.validate();
    if (error != null) return error;
    final int index = _stations.indexWhere(
      (RadioStation item) => item.id == station.id,
    );
    if (index >= 0) {
      _stations[index] = station;
    } else {
      _stations = <RadioStation>[..._stations, station];
    }
    await _persist();
    notifyListeners();
    return null;
  }

  Future<void> delete(String id) async {
    _stations = _stations
        .where((RadioStation station) => station.id != id)
        .toList();
    await _persist();
    notifyListeners();
  }

  RadioStation create({
    required String name,
    required String url,
    String category = '我的电台',
    String coverUrl = '',
  }) => RadioStation(
    id: DateTime.now().microsecondsSinceEpoch.toRadixString(16),
    name: name.trim(),
    url: url.trim(),
    category: category.trim().isEmpty ? '我的电台' : category.trim(),
    coverUrl: coverUrl.trim(),
  );

  Future<void> _persist() async {
    await _prefs?.setString(
      _key,
      jsonEncode(_stations.map((RadioStation item) => item.toJson()).toList()),
    );
  }
}
