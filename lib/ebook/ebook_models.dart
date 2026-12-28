enum EbookFormat { txt, epub, mobi, azw, azw3, pdf }

extension EbookFormatInfo on EbookFormat {
  String get label => switch (this) {
    EbookFormat.azw3 => 'AZW3',
    _ => name.toUpperCase(),
  };

  static EbookFormat fromExtension(String fileName) {
    final String lower = fileName.toLowerCase();
    final int dot = lower.lastIndexOf('.');
    final String extension = dot < 0 ? lower : lower.substring(dot + 1);
    return EbookFormat.values.firstWhere(
      (EbookFormat format) => format.name == extension,
      orElse: () =>
          throw ArgumentError.value(fileName, 'fileName', '不支持的电子书格式'),
    );
  }
}

class EbookChapter {
  const EbookChapter({
    required this.index,
    required this.title,
    required this.text,
  });

  final int index;
  final String title;
  final String text;
}

class EbookDocument {
  EbookDocument({
    required this.title,
    required this.author,
    required this.format,
    required List<EbookChapter> chapters,
    this.metadata = const <String, String>{},
  }) : chapters = List<EbookChapter>.unmodifiable(chapters);

  final String title;
  final String author;
  final EbookFormat format;
  final List<EbookChapter> chapters;
  final Map<String, String> metadata;

  String get text =>
      chapters.map((EbookChapter chapter) => chapter.text).join('\n\n');
}

class EbookPosition {
  const EbookPosition({
    this.chapterIndex = 0,
    this.segmentIndex = 0,
    this.characterOffset = 0,
  });

  final int chapterIndex;
  final int segmentIndex;
  final int characterOffset;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'chapterIndex': chapterIndex,
    'segmentIndex': segmentIndex,
    'characterOffset': characterOffset,
  };

  factory EbookPosition.fromJson(Map<String, dynamic> json) => EbookPosition(
    chapterIndex: (json['chapterIndex'] as num?)?.toInt() ?? 0,
    segmentIndex: (json['segmentIndex'] as num?)?.toInt() ?? 0,
    characterOffset: (json['characterOffset'] as num?)?.toInt() ?? 0,
  );
}

class EbookSettings {
  const EbookSettings({
    this.speechRate = 0.5,
    this.voiceName,
    this.voiceLocale,
    this.cleanupPatterns = const <String>[],
    this.pronunciationReplacements = const <String, String>{},
    this.chapterPattern,
    this.encoding,
  });

  final double speechRate;
  final String? voiceName;
  final String? voiceLocale;
  final List<String> cleanupPatterns;
  final Map<String, String> pronunciationReplacements;
  final String? chapterPattern;
  final String? encoding;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'speechRate': speechRate,
    'voiceName': voiceName,
    'voiceLocale': voiceLocale,
    'cleanupPatterns': cleanupPatterns,
    'pronunciationReplacements': pronunciationReplacements,
    'chapterPattern': chapterPattern,
    'encoding': encoding,
  };

  factory EbookSettings.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> rawReplacements =
        json['pronunciationReplacements'] as Map<String, dynamic>? ??
        const <String, dynamic>{};
    return EbookSettings(
      speechRate: ((json['speechRate'] as num?)?.toDouble() ?? 0.5).clamp(
        0.1,
        2.0,
      ),
      voiceName: json['voiceName'] as String?,
      voiceLocale: json['voiceLocale'] as String?,
      cleanupPatterns:
          (json['cleanupPatterns'] as List<dynamic>? ?? const <dynamic>[])
              .whereType<String>()
              .toList(growable: false),
      pronunciationReplacements: rawReplacements.map(
        (String key, dynamic value) => MapEntry<String, String>(key, '$value'),
      ),
      chapterPattern: json['chapterPattern'] as String?,
      encoding: json['encoding'] as String?,
    );
  }
}

class EbookBook {
  const EbookBook({
    required this.id,
    required this.title,
    required this.author,
    required this.fileName,
    required this.path,
    required this.format,
    required this.addedAt,
    required this.chapterCount,
    this.position = const EbookPosition(),
    this.settings = const EbookSettings(),
  });

  final String id;
  final String title;
  final String author;
  final String fileName;
  final String path;
  final EbookFormat format;
  final DateTime addedAt;
  final int chapterCount;
  final EbookPosition position;
  final EbookSettings settings;

  EbookBook copyWith({
    String? title,
    EbookPosition? position,
    EbookSettings? settings,
    int? chapterCount,
  }) => EbookBook(
    id: id,
    title: title ?? this.title,
    author: author,
    fileName: fileName,
    path: path,
    format: format,
    addedAt: addedAt,
    chapterCount: chapterCount ?? this.chapterCount,
    position: position ?? this.position,
    settings: settings ?? this.settings,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'author': author,
    'fileName': fileName,
    'path': path,
    'format': format.name,
    'addedAt': addedAt.millisecondsSinceEpoch,
    'chapterCount': chapterCount,
    'position': position.toJson(),
    'settings': settings.toJson(),
  };

  factory EbookBook.fromJson(Map<String, dynamic> json) {
    final String fileName = json['fileName'] as String? ?? '';
    final String rawFormat = json['format'] as String? ?? '';
    final EbookFormat format = EbookFormat.values.firstWhere(
      (EbookFormat value) => value.name == rawFormat,
      orElse: () => EbookFormatInfo.fromExtension(fileName),
    );
    return EbookBook(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? fileName,
      author: json['author'] as String? ?? '',
      fileName: fileName,
      path: json['path'] as String? ?? '',
      format: format,
      addedAt: DateTime.fromMillisecondsSinceEpoch(
        (json['addedAt'] as num?)?.toInt() ?? 0,
      ),
      chapterCount: (json['chapterCount'] as num?)?.toInt() ?? 0,
      position: EbookPosition.fromJson(
        json['position'] as Map<String, dynamic>? ?? const <String, dynamic>{},
      ),
      settings: EbookSettings.fromJson(
        json['settings'] as Map<String, dynamic>? ?? const <String, dynamic>{},
      ),
    );
  }
}
