import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tingshu_app/services/shared_file_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('读取初始文件并把系统URI复制为应用文件', () async {
    const MethodChannel channel = MethodChannel(
      'com.tinghu.tingshu_app/shared_files',
    );
    var initial = 'content://docs/book/1';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          if (call.method == 'takeInitialSharedFile') {
            final String? value = initial;
            initial = '';
            return value;
          }
          if (call.method == 'cacheSharedFile') {
            expect(call.arguments, <String, String>{
              'uri': 'content://docs/book/1',
            });
            return <String, String>{
              'path': '/tmp/imported-book.epub',
              'name': 'book.epub',
            };
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final SharedFileService service = SharedFileService(channel);
    expect(await service.takeInitialFile(), 'content://docs/book/1');
    final SharedFile file = await service.cache('content://docs/book/1');
    expect(file.path, '/tmp/imported-book.epub');
    expect(file.name, 'book.epub');
  });
}
