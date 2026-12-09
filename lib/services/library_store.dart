import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';

class LibraryEntry {
  final Book book;
  final String chapterId;
  final Duration position;
  final DateTime updatedAt;

  const LibraryEntry({
    required this.book,
    required this.chapterId,
    required this.position,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'book': book.toJson(),
        'chapterId': chapterId,
        'positionMs': position.inMilliseconds,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
      };

  factory LibraryEntry.fromJson(Map<String, dynamic> json) => LibraryEntry(
        book: Book.fromJson(json['book'] as Map<String, dynamic>),
        chapterId: json['chapterId'] as String? ?? '',
        position: Duration(milliseconds: json['positionMs'] as int? ?? 0),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          json['updatedAt'] as int? ?? 0,
        ),
      );
}

class LibraryStore extends ChangeNotifier {
  LibraryStore(this._prefs) {
    _load();
  }

  final SharedPreferences _prefs;
  static const String _kFavorites = 'favorites_v1';
  static const String _kHistory = 'history_v1';

  List<Book> _favorites = <Book>[];
  Map<String, LibraryEntry> _history = <String, LibraryEntry>{};

  List<Book> get favorites => List<Book>.unmodifiable(_favorites);

  List<LibraryEntry> get history {
    final items = _history.values.toList()
      ..sort((LibraryEntry a, LibraryEntry b) =>
          b.updatedAt.compareTo(a.updatedAt));
    return List<LibraryEntry>.unmodifiable(items);
  }

  void _load() {
    _favorites = Book.decodeList(_prefs.getString(_kFavorites) ?? '');
    final raw = _prefs.getString(_kHistory) ?? '';
    _history = <String, LibraryEntry>{};
    if (raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map;
        decoded.forEach((dynamic key, dynamic value) {
          final entry = LibraryEntry.fromJson(value as Map<String, dynamic>);
          _history['$key'] = entry;
        });
      } catch (_) {
        _history = <String, LibraryEntry>{};
      }
    }
  }

  bool isFavorite(String bookId) =>
      _favorites.any((Book book) => book.id == bookId);

  void toggleFavorite(Book book) {
    if (isFavorite(book.id)) {
      _favorites = _favorites.where((Book b) => b.id != book.id).toList();
    } else {
      _favorites = <Book>[..._favorites, book];
    }
    _prefs.setString(_kFavorites, Book.encodeList(_favorites));
    notifyListeners();
  }

  LibraryEntry? entryFor(String bookId) => _history[bookId];

  void saveProgress(
    Book book,
    Chapter chapter,
    Duration position, {
    bool notify = true,
  }) {
    if (book.id.isEmpty || chapter.id.isEmpty) return;
    final existing = _history[book.id];
    if (existing != null &&
        existing.chapterId == chapter.id &&
        (existing.position - position).inSeconds.abs() < 5) {
      return;
    }
    _history[book.id] = LibraryEntry(
      book: book,
      chapterId: chapter.id,
      position: position,
      updatedAt: DateTime.now(),
    );
    _prefs.setString(
      _kHistory,
      jsonEncode(_history.map((String key, LibraryEntry value) =>
          MapEntry<String, dynamic>(key, value.toJson()))),
    );
    if (notify) notifyListeners();
  }

  void removeHistory(String bookId) {
    _history.remove(bookId);
    _prefs.setString(
      _kHistory,
      jsonEncode(_history.map((String key, LibraryEntry value) =>
          MapEntry<String, dynamic>(key, value.toJson()))),
    );
    notifyListeners();
  }
}
