class TextUtils {
  static String stripHtml(String input) {
    return input
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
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
