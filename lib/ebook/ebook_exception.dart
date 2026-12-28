class EbookParseException implements Exception {
  const EbookParseException(this.message);

  final String message;

  @override
  String toString() => '电子书解析失败：$message';
}
