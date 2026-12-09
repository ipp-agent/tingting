class TextUtils {
  static final RegExp _urlPattern = RegExp(r'https?://[^\s<>"】）)]+');

  /// URL 末尾常见的中英文标点（分享文案里 URL 后面常跟着标点）。
  static final RegExp _trailingUrlPunctuation = RegExp(
    r'''[。，、；：！？,.;:!?)\]}>】）》」』'"`]+$''',
  );

  static final RegExp _tagPattern = RegExp(r'<[^>]+>');
  static final RegExp _whitespacePattern = RegExp(r'\s+');

  /// 一次性匹配数字实体与常见命名实体，避免 `&amp;lt;` 被二次解码。
  static final RegExp _entityPattern = RegExp(
    r'&#(?:[xX]([0-9a-fA-F]+)|([0-9]+));'
    r'|&(amp|lt|gt|quot|apos|nbsp|hellip|mdash|ndash|copy|reg|trade|'
    r'times|divide|laquo|raquo|middot|rsquo|lsquo|ldquo|rdquo|bull|deg);',
  );

  static const Map<String, String> _namedEntities = <String, String>{
    'amp': '&',
    'lt': '<',
    'gt': '>',
    'quot': '"',
    'apos': "'",
    'nbsp': ' ',
    'hellip': '…',
    'mdash': '—',
    'ndash': '–',
    'copy': '©',
    'reg': '®',
    'trade': '™',
    'times': '×',
    'divide': '÷',
    'laquo': '«',
    'raquo': '»',
    'middot': '·',
    'rsquo': '’',
    'lsquo': '‘',
    'ldquo': '“',
    'rdquo': '”',
    'bull': '•',
    'deg': '°',
  };

  /// 从分享文案里抽取第一个 http(s) 链接，并做 host 非空校验。
  ///
  /// 支持「【书名】 https://... 复制打开 App」这类带前后缀的分享文本。
  static String? extractUrl(String text) {
    final match = _urlPattern.firstMatch(text);
    if (match == null) return null;
    var value = match.group(0)!;
    value = value.replaceFirst(_trailingUrlPunctuation, '');
    if (value.isEmpty) return null;
    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty) return null;
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    return value;
  }

  /// 自然排序：数字段按数值比较，例如「第2集」排在「第10集」前。
  static int naturalCompare(String a, String b) {
    final left = a.toLowerCase();
    final right = b.toLowerCase();
    var i = 0;
    var j = 0;
    while (i < left.length && j < right.length) {
      final leftCode = left.codeUnitAt(i);
      final rightCode = right.codeUnitAt(j);
      final leftIsDigit = leftCode >= 0x30 && leftCode <= 0x39;
      final rightIsDigit = rightCode >= 0x30 && rightCode <= 0x39;
      if (leftIsDigit && rightIsDigit) {
        final leftStart = i;
        final rightStart = j;
        while (i < left.length && _isDigit(left.codeUnitAt(i))) {
          i++;
        }
        while (j < right.length && _isDigit(right.codeUnitAt(j))) {
          j++;
        }
        final leftNumber = int.tryParse(left.substring(leftStart, i));
        final rightNumber = int.tryParse(right.substring(rightStart, j));
        if (leftNumber != null && rightNumber != null) {
          final compared = leftNumber.compareTo(rightNumber);
          if (compared != 0) return compared;
        }
      } else {
        final leftChar = left[i];
        final rightChar = right[j];
        if (leftChar != rightChar) return leftChar.compareTo(rightChar);
        i++;
        j++;
      }
    }
    return (left.length - i).compareTo(right.length - j);
  }

  static bool _isDigit(int code) => code >= 0x30 && code <= 0x39;

  static String stripHtml(String input) {
    if (input.isEmpty) return '';
    final decoded = input.replaceAllMapped(_entityPattern, (Match match) {
      final named = match.group(3);
      if (named != null) return _namedEntities[named] ?? match.group(0)!;
      final hex = match.group(1);
      final decimal = match.group(2);
      final raw = hex ?? decimal;
      if (raw == null) return match.group(0)!;
      final code = int.tryParse(raw, radix: hex == null ? 10 : 16);
      if (code == null || code <= 0 || code > 0x10FFFF) {
        return match.group(0)!;
      }
      if (code >= 0xD800 && code <= 0xDFFF) return match.group(0)!;
      return String.fromCharCode(code);
    });
    return decoded
        .replaceAll(_tagPattern, '')
        .replaceAll(_whitespacePattern, ' ')
        .trim();
  }

  static String fixUrl(String value) {
    final url = value.trim();
    if (url.startsWith('//')) return 'https:$url';
    return url;
  }

  static String formatDuration(Duration? duration) {
    if (duration == null) return '';
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:'
          '${minutes.toString().padLeft(2, '0')}:'
          '${seconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  static String parseDuration(String value) {
    final parts = value.trim().split(':');
    if (parts.isEmpty || parts.length > 3) return '';
    int total = 0;
    for (final part in parts) {
      final seconds = int.tryParse(part.trim());
      if (seconds == null) return '';
      total = total * 60 + seconds;
    }
    return total.toString();
  }
}
