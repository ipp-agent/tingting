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

  static final RegExp _mediaExtension = RegExp(
    r'\.(?:mp3|m4a|aac|wma|ogg|oga|flac|opus|wav|mp4)$',
    caseSensitive: false,
  );

  static const Map<String, int> _chineseDigits = <String, int>{
    '零': 0,
    '〇': 0,
    '一': 1,
    '二': 2,
    '两': 2,
    '三': 3,
    '四': 4,
    '五': 5,
    '六': 6,
    '七': 7,
    '八': 8,
    '九': 9,
  };

  static const Map<String, int> _chineseUnits = <String, int>{
    '十': 10,
    '百': 100,
    '千': 1000,
    '万': 10000,
    '亿': 100000000,
  };

  /// 自然排序：支持阿拉伯/全角/中文数字及「上中下」分集，忽略大小写和音频后缀。
  static int naturalCompare(String a, String b) {
    final String left = a.toLowerCase().replaceFirst(_mediaExtension, '');
    final String right = b.toLowerCase().replaceFirst(_mediaExtension, '');
    var i = 0;
    var j = 0;
    while (i < left.length && j < right.length) {
      final _NumberToken? leftNumber = _numberAt(left, i);
      final _NumberToken? rightNumber = _numberAt(right, j);
      if (leftNumber != null && rightNumber != null) {
        final int compared = leftNumber.value.compareTo(rightNumber.value);
        if (compared != 0) return compared;
        i = leftNumber.end;
        j = rightNumber.end;
        continue;
      }

      final int? leftPart = _partNumberAt(left, i);
      final int? rightPart = _partNumberAt(right, j);
      if (leftPart != null && rightPart != null) {
        final int compared = leftPart.compareTo(rightPart);
        if (compared != 0) return compared;
        i++;
        j++;
        continue;
      }

      final String leftChar = left[i];
      final String rightChar = right[j];
      if (leftChar != rightChar) return leftChar.compareTo(rightChar);
      i++;
      j++;
    }
    final int remaining = (left.length - i).compareTo(right.length - j);
    return remaining != 0 ? remaining : a.compareTo(b);
  }

  static _NumberToken? _numberAt(String value, int start) {
    final String first = value[start];
    if (_isAsciiDigit(first.codeUnitAt(0)) || _isFullwidthDigit(first)) {
      var end = start;
      var number = 0;
      while (end < value.length) {
        final String char = value[end];
        final int? digit = _arabicDigit(char);
        if (digit == null) break;
        number = number * 10 + digit;
        end++;
      }
      return _NumberToken(number, end);
    }

    if (!_chineseDigits.containsKey(first)) return null;
    var end = start;
    var hasUnit = false;
    while (end < value.length) {
      final String char = value[end];
      if (_chineseDigits.containsKey(char)) {
        end++;
      } else if (_chineseUnits.containsKey(char)) {
        hasUnit = true;
        end++;
      } else {
        break;
      }
    }
    final String raw = value.substring(start, end);
    if (!hasUnit) {
      var digits = 0;
      for (final String char in raw.split('')) {
        digits = digits * 10 + _chineseDigits[char]!;
      }
      return _NumberToken(digits, end);
    }

    var total = 0;
    var section = 0;
    var number = 0;
    for (final String char in raw.split('')) {
      final int? digit = _chineseDigits[char];
      if (digit != null) {
        number = digit;
        continue;
      }
      final int unit = _chineseUnits[char]!;
      if (unit < 10000) {
        section += (number == 0 ? 1 : number) * unit;
      } else {
        total += (section + number) * unit;
        section = 0;
      }
      number = 0;
    }
    return _NumberToken(total + section + number, end);
  }

  static int? _partNumberAt(String value, int index) {
    final int? rank = switch (value[index]) {
      '上' => 1,
      '中' => 2,
      '下' => 3,
      _ => null,
    };
    if (rank == null) return null;
    final String? next = index + 1 < value.length ? value[index + 1] : null;
    if (next != null && !RegExp(r'[\s\-_—–（）()【】\[\]集部卷册季]').hasMatch(next)) {
      return null;
    }
    return rank;
  }

  static int? _arabicDigit(String char) {
    if (_isAsciiDigit(char.codeUnitAt(0))) return char.codeUnitAt(0) - 0x30;
    if (_isFullwidthDigit(char)) return char.codeUnitAt(0) - 0xFF10;
    return null;
  }

  static bool _isAsciiDigit(int code) => code >= 0x30 && code <= 0x39;

  static bool _isFullwidthDigit(String char) {
    final int code = char.codeUnitAt(0);
    return code >= 0xFF10 && code <= 0xFF19;
  }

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

class _NumberToken {
  const _NumberToken(this.value, this.end);

  final int value;
  final int end;
}
