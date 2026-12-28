import 'dart:math' as math;

import 'package:archive/archive.dart';

import 'ebook_exception.dart';

class BoundedOutputStream extends OutputStream {
  BoundedOutputStream(this.maximumBytes)
    : super(size: math.min(math.max(maximumBytes, 1), 64 * 1024));

  final int maximumBytes;

  void _check(int count) {
    if (count < 0 || length + count > maximumBytes) {
      throw const EbookParseException('解压后的内容超过安全大小限制');
    }
  }

  @override
  void writeByte(int value) {
    _check(1);
    super.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, [int? len]) {
    _check(len ?? bytes.length);
    super.writeBytes(bytes, len);
  }

  @override
  void writeInputStream(InputStreamBase stream) {
    _check(stream.length);
    super.writeInputStream(stream);
  }
}
