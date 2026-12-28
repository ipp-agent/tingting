import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tingshu_app/services/transcript_service.dart';
import 'package:tingshu_app/ui/transcript_page.dart';

TranscriptCue _cue(int start, int end, String text) => TranscriptCue(
  start: Duration(milliseconds: start),
  end: Duration(milliseconds: end),
  text: text,
);

Uint8List _uint32(int value) => Uint8List.fromList(<int>[
  (value >> 24) & 0xff,
  (value >> 16) & 0xff,
  (value >> 8) & 0xff,
  value & 0xff,
]);

Uint8List _uint32Le(int value) => Uint8List.fromList(<int>[
  value & 0xff,
  (value >> 8) & 0xff,
  (value >> 16) & 0xff,
  (value >> 24) & 0xff,
]);

Uint8List _syncSafe(int value) => Uint8List.fromList(<int>[
  (value >> 21) & 0x7f,
  (value >> 14) & 0x7f,
  (value >> 7) & 0x7f,
  value & 0x7f,
]);

Uint8List _id3Frame(String id, List<int> payload, {int version = 3}) {
  final BytesBuilder builder = BytesBuilder();
  builder.add(ascii.encode(id));
  builder.add(
    version == 4 ? _syncSafe(payload.length) : _uint32(payload.length),
  );
  builder.add(<int>[0, 0]);
  builder.add(payload);
  return builder.takeBytes();
}

Uint8List _id3Tag(List<Uint8List> frames, {int version = 3}) {
  final BytesBuilder body = BytesBuilder();
  for (final Uint8List frame in frames) {
    body.add(frame);
  }
  final Uint8List bytes = body.takeBytes();
  final BytesBuilder tag = BytesBuilder();
  tag.add(ascii.encode('ID3'));
  tag.add(<int>[version, 0, 0]);
  tag.add(_syncSafe(bytes.length));
  tag.add(bytes);
  return tag.takeBytes();
}

Uint8List _uslt(String text) {
  final BytesBuilder payload = BytesBuilder();
  payload.addByte(3); // UTF-8
  payload.add(ascii.encode('eng'));
  payload.addByte(0); // 空描述
  payload.add(utf8.encode(text));
  return payload.takeBytes();
}

Uint8List _sylt() {
  final BytesBuilder payload = BytesBuilder();
  payload.addByte(3); // UTF-8
  payload.add(ascii.encode('eng'));
  payload.add(<int>[2, 1, 0]); // 毫秒、歌词、空描述
  payload.add(utf8.encode('第一句'));
  payload.addByte(0);
  payload.add(_uint32(1250));
  payload.add(utf8.encode('第二句'));
  payload.addByte(0);
  payload.add(_uint32(2750));
  return payload.takeBytes();
}

Uint8List _flacWithComments(List<String> comments) {
  final BytesBuilder commentsData = BytesBuilder();
  final Uint8List vendor = Uint8List.fromList(utf8.encode('test'));
  commentsData.add(_uint32Le(vendor.length));
  commentsData.add(vendor);
  commentsData.add(_uint32Le(comments.length));
  for (final String comment in comments) {
    final Uint8List bytes = Uint8List.fromList(utf8.encode(comment));
    commentsData.add(_uint32Le(bytes.length));
    commentsData.add(bytes);
  }
  final Uint8List data = commentsData.takeBytes();
  final BytesBuilder file = BytesBuilder();
  file.add(ascii.encode('fLaC'));
  file.add(<int>[
    0x84, // last metadata block + Vorbis Comment
    (data.length >> 16) & 0xff,
    (data.length >> 8) & 0xff,
    data.length & 0xff,
  ]);
  file.add(data);
  return file.takeBytes();
}

http.ByteStream _byteStream(String value) =>
    http.ByteStream.fromBytes(utf8.encode(value));

http.Client _responseClient(
  String body, {
  int statusCode = 200,
  Map<String, String>? headers,
}) => MockClient.streaming((
  http.BaseRequest request,
  http.ByteStream bodyStream,
) async {
  await bodyStream.toBytes();
  return http.StreamedResponse(
    http.ByteStream.fromBytes(Uint8List.fromList(utf8.encode(body))),
    statusCode,
    headers: headers ?? <String, String>{'content-type': 'application/json'},
  );
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TranscriptParser', () {
    test('TranscriptCue JSON 往返并保留时间轴', () {
      final TranscriptCue cue = _cue(1234, 5678, '第一行\n第二行');
      final TranscriptCue decoded = TranscriptCue.fromJson(
        jsonDecode(jsonEncode(cue)) as Map<String, dynamic>,
      );
      expect(decoded, cue);
      expect(decoded.toJson(), <String, dynamic>{
        'startMs': 1234,
        'endMs': 5678,
        'text': '第一行\n第二行',
      });
    });

    test('SRT 支持逗号/点小数、多行、无序和重叠 cue', () {
      final List<TranscriptCue> cues = TranscriptParser.parseSrt('''
2
00:00:05.250 --> 00:00:07,000
后出现的字幕
第二行

1
00:00:01,500 --> 00:00:06.000
先出现的字幕
仍然重叠
''');
      expect(cues, hasLength(2));
      expect(cues[0].start, const Duration(milliseconds: 1500));
      expect(cues[0].end, const Duration(milliseconds: 6000));
      expect(cues[0].text, '先出现的字幕\n仍然重叠');
      expect(cues[1].start, const Duration(milliseconds: 5250));
      expect(cues[1].end, const Duration(milliseconds: 7000));
      expect(cues[1].text, '后出现的字幕\n第二行');
      // 重叠区间保留，不裁掉第一条的 6 秒结束时间。
      expect(cues[0].end > cues[1].start, isTrue);
    });

    test('WebVTT 支持无小时时间、cue 设置、标识和注释', () {
      final List<TranscriptCue> cues = TranscriptParser.parse('''WEBVTT

NOTE 这是一段注释
不会进入正文

intro
01:02.500 --> 01:05.250 align:start position:10%
你好，WebVTT
第二行

02:03,000 --> 02:04,100
下一条
''');
      expect(cues, hasLength(2));
      expect(cues.first.start, const Duration(seconds: 62, milliseconds: 500));
      expect(cues.first.end, const Duration(seconds: 65, milliseconds: 250));
      expect(cues.first.text, '你好，WebVTT\n第二行');
      expect(cues.last.start, const Duration(seconds: 123));
    });

    test('LRC 支持多时间戳、元数据、无序和点/逗号小数', () {
      final List<TranscriptCue> cues = TranscriptParser.parseLrc('''
[ar:歌手]
[00:03.20]第二句
[00:01,05][00:02.50]第一句
''');
      expect(cues, hasLength(3));
      expect(cues.map((TranscriptCue cue) => cue.start), <Duration>[
        const Duration(milliseconds: 1050),
        const Duration(milliseconds: 2500),
        const Duration(milliseconds: 3200),
      ]);
      expect(cues[0].end, cues[1].start);
      expect(cues[1].end, cues[2].start);
      // LRC 没有最后一句的结束时间，不虚构时长。
      expect(cues[2].end, cues[2].start);
      expect(cues[0].text, '第一句');
      expect(cues[1].text, '第一句');
      expect(cues[2].text, '第二句');
    });

    test('无有效字幕时明确抛错', () {
      expect(
        () => TranscriptParser.parse('只是普通文本'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => TranscriptParser.parseSrt('1\n没有时间的正文'),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('TranscriptStore', () {
    test('SharedPreferences 按书/章节保存读取删除并导出 JSON', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final TranscriptStore store = TranscriptStore(prefs);
      addTearDown(store.dispose);
      final List<TranscriptCue> source = <TranscriptCue>[
        _cue(3000, 4000, '后面'),
        _cue(0, 2000, '前面'),
      ];

      await store.save(bookId: 'book/1', chapterId: '章:1', cues: source);
      final TranscriptStore restored = TranscriptStore(prefs);
      addTearDown(restored.dispose);
      expect(
        await restored.load(bookId: 'book/1', chapterId: '章:1'),
        <TranscriptCue>[_cue(0, 2000, '前面'), _cue(3000, 4000, '后面')],
      );

      final String? exported = await restored.exportJson(
        bookId: 'book/1',
        chapterId: '章:1',
      );
      final Map<String, dynamic> json =
          jsonDecode(exported!) as Map<String, dynamic>;
      expect(json['version'], 1);
      expect(json['bookId'], 'book/1');
      expect(json['chapterId'], '章:1');
      expect(json['cues'], hasLength(2));

      await restored.delete(bookId: 'book/1', chapterId: '章:1');
      expect(await restored.load(bookId: 'book/1', chapterId: '章:1'), isNull);
      expect(
        await TranscriptStore(prefs).load(bookId: 'book/1', chapterId: '章:1'),
        isNull,
      );
    });

    test('无 SharedPreferences 时内存可用，并支持文本导入', () async {
      final TranscriptStore store = TranscriptStore();
      addTearDown(store.dispose);
      final List<TranscriptCue> cues = await store.importText(
        bookId: 'book',
        chapterId: 'chapter',
        source: '[00:01.00]内存歌词',
      );
      expect(cues.single.text, '内存歌词');
      expect((await store.load(bookId: 'book', chapterId: 'chapter'))!, cues);
    });

    test('全书关键词搜索跨章节且不区分大小写', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final TranscriptStore store = TranscriptStore(prefs);
      addTearDown(store.dispose);
      await store.save(
        bookId: 'book',
        chapterId: 'c2',
        cues: <TranscriptCue>[_cue(0, 1000, 'Hello 世界')],
      );
      await store.save(
        bookId: 'book',
        chapterId: 'c1',
        cues: <TranscriptCue>[
          _cue(0, 1000, '无关'),
          _cue(1000, 2000, 'hello again'),
        ],
      );
      await store.save(
        bookId: 'other',
        chapterId: 'c1',
        cues: <TranscriptCue>[_cue(0, 1000, 'hello other')],
      );

      final TranscriptStore restored = TranscriptStore(prefs);
      addTearDown(restored.dispose);
      final List<TranscriptSearchResult> results = await restored.searchBook(
        'book',
        ' HeLLo ',
      );
      expect(results, hasLength(2));
      expect(
        results.map((TranscriptSearchResult item) => item.chapterId),
        <String>['c1', 'c2'],
      );
      expect(results.first.cueIndex, 1);
      expect(results.first.cue.text, 'hello again');
      expect(await restored.searchBook('book', '   '), isEmpty);
    });

    test('拒绝异常大的单 cue 与总文本，失败不会覆盖旧文稿', () async {
      final TranscriptStore store = TranscriptStore.withLimits(
        null,
        maxCueBytes: 8,
        maxTotalBytes: 12,
      );
      addTearDown(store.dispose);
      await store.save(
        bookId: 'book',
        chapterId: 'chapter',
        cues: <TranscriptCue>[_cue(0, 1, '旧')],
      );
      expect(
        () => store.save(
          bookId: 'book',
          chapterId: 'chapter',
          cues: <TranscriptCue>[_cue(0, 1, '123456789')],
        ),
        throwsA(isA<TranscriptSizeException>()),
      );
      expect(
        () => store.save(
          bookId: 'book',
          chapterId: 'chapter',
          cues: <TranscriptCue>[_cue(0, 1, '12345678'), _cue(1, 2, '12345678')],
        ),
        throwsA(isA<TranscriptSizeException>()),
      );
      expect(
        (await store.load(bookId: 'book', chapterId: 'chapter'))!.single.text,
        '旧',
      );
    });

    test('损坏的持久化 JSON 安全返回 null', () async {
      const String key = '${TranscriptStore.storagePrefix}book/chapter';
      SharedPreferences.setMockInitialValues(<String, Object>{key: '{bad'});
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final TranscriptStore store = TranscriptStore(prefs);
      addTearDown(store.dispose);
      expect(await store.load(bookId: 'book', chapterId: 'chapter'), isNull);
    });
  });

  group('AudioTranscriptReader', () {
    late Directory temp;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('transcript_tags_');
    });

    tearDown(() async {
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('读取 MP3 ID3v2.3 USLT 中的 LRC', () async {
      final File file = File('${temp.path}/uslt.mp3');
      await file.writeAsBytes(<int>[
        ..._id3Tag(<Uint8List>[
          _id3Frame('USLT', _uslt('[00:01.00]内嵌第一句\n[00:02.50]内嵌第二句')),
        ]),
        0xff,
        0xfb,
        0x00,
      ]);
      final List<TranscriptCue>? cues = await AudioTranscriptReader.readCues(
        file.path,
      );
      expect(cues, hasLength(2));
      expect(cues!.first.start, const Duration(seconds: 1));
      expect(cues.first.text, '内嵌第一句');
      expect(cues.last.text, '内嵌第二句');
    });

    test('读取 ID3v2.4 SYLT 毫秒时间戳', () async {
      final File file = File('${temp.path}/sylt.mp3');
      await file.writeAsBytes(
        _id3Tag(<Uint8List>[
          _id3Frame('SYLT', _sylt(), version: 4),
        ], version: 4),
      );
      final List<TranscriptCue>? cues = await AudioTranscriptReader.readCues(
        file.path,
      );
      expect(cues, hasLength(2));
      expect(cues![0].start, const Duration(milliseconds: 1250));
      expect(cues[0].end, const Duration(milliseconds: 2750));
      expect(cues[0].text, '第一句');
      expect(cues[1].start, const Duration(milliseconds: 2750));
      expect(cues[1].text, '第二句');
    });

    test('无时间 USLT 保留真实正文但不虚构时间轴', () async {
      final File file = File('${temp.path}/plain.mp3');
      await file.writeAsBytes(
        _id3Tag(<Uint8List>[_id3Frame('USLT', _uslt('无时间歌词正文'))]),
      );
      final List<TranscriptCue>? cues = await AudioTranscriptReader.readCues(
        file.path,
      );
      expect(cues!.single.start, Duration.zero);
      expect(cues.single.end, Duration.zero);
      expect(cues.single.text, '无时间歌词正文');
    });

    test('读取 FLAC Vorbis Comment 的 LYRICS，标签名不区分大小写', () async {
      final File file = File('${temp.path}/lyrics.flac');
      await file.writeAsBytes(
        _flacWithComments(<String>[
          'TITLE=测试',
          'lyrics=[00:00.50]FLAC 第一句\n[00:02.00]FLAC 第二句',
        ]),
      );
      final List<TranscriptCue>? cues = await AudioTranscriptReader.readCues(
        file.path,
      );
      expect(cues, hasLength(2));
      expect(cues!.first.start, const Duration(milliseconds: 500));
      expect(cues.first.text, 'FLAC 第一句');
      expect(cues.last.text, 'FLAC 第二句');
    });

    test('没有标签或文件返回 null，已有字幕优先于音频解析', () async {
      final File file = File('${temp.path}/none.mp3');
      await file.writeAsBytes(<int>[1, 2, 3, 4]);
      expect(await AudioTranscriptReader.readCues(file.path), isNull);
      expect(
        await AudioTranscriptReader.readCues('${temp.path}/none.flac'),
        isNull,
      );

      final List<TranscriptCue> existing = <TranscriptCue>[
        _cue(9000, 10000, '已有字幕'),
      ];
      final List<TranscriptCue>? preferred =
          await AudioTranscriptReader.readCues(
            '${temp.path}/not-downloaded.mp3',
            existingCues: existing,
          );
      expect(preferred, existing);
    });
  });

  group('TranscriptionService', () {
    late Directory temp;
    late File audio;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('transcript_http_');
      audio = File('${temp.path}/audio.mp3');
      await audio.writeAsString('real-audio-payload');
    });

    tearDown(() async {
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    const TranscriptionConfig config = TranscriptionConfig(
      endpoint: 'https://example.test/v1/audio/transcriptions',
      apiKey: 'test-key',
      model: 'whisper-test',
      language: TranscriptionLanguage.cantonese,
    );

    test('真实 Multipart 上传本地音频并解析 verbose_json segments', () async {
      Map<String, String>? fields;
      Map<String, String>? headers;
      String? contentType;
      String? upload;
      final http.Client client = MockClient.streaming((
        http.BaseRequest request,
        http.ByteStream bodyStream,
      ) async {
        expect(request, isA<http.MultipartRequest>());
        final http.MultipartRequest multipart =
            request as http.MultipartRequest;
        fields = Map<String, String>.of(multipart.fields);
        headers = Map<String, String>.of(multipart.headers);
        contentType = multipart.headers['content-type'];
        upload = utf8.decode(await bodyStream.toBytes(), allowMalformed: true);
        return http.StreamedResponse(
          _byteStream(
            jsonEncode(<String, dynamic>{
              'text': '全部文本',
              'segments': <Map<String, dynamic>>[
                <String, dynamic>{'start': 2.5, 'end': 4, 'text': ' 第二段 '},
                <String, dynamic>{'start': 0.25, 'end': 2.75, 'text': ' 第一段 '},
              ],
            }),
          ),
          200,
          headers: <String, String>{'content-type': 'application/json'},
        );
      });
      final TranscriptionService service = TranscriptionService(
        config: config,
        client: client,
      );

      final List<TranscriptCue> cues = await service.transcribe(audio.path);
      expect(cues, hasLength(2));
      expect(cues.first.start, const Duration(milliseconds: 250));
      expect(cues.first.end, const Duration(milliseconds: 2750));
      expect(cues.first.text, '第一段');
      expect(cues.last.text, '第二段');
      expect(fields!['model'], 'whisper-test');
      expect(fields!['response_format'], 'verbose_json');
      expect(fields!['language'], 'yue');
      expect(headers!['Authorization'], 'Bearer test-key');
      expect(contentType, startsWith('multipart/form-data; boundary='));
      expect(upload, contains('name="file"'));
      expect(upload, contains('filename="audio.mp3"'));
      expect(upload, contains('real-audio-payload'));
    });

    test('解析 JSON text 和普通 text 响应', () async {
      final TranscriptionService jsonService = TranscriptionService(
        config: config,
        client: _responseClient(
          jsonEncode(<String, String>{'text': ' JSON 正文 '}),
        ),
      );
      final List<TranscriptCue> jsonCues = await jsonService.transcribe(
        audio.path,
      );
      expect(jsonCues.single.text, 'JSON 正文');
      expect(jsonCues.single.start, Duration.zero);
      expect(jsonCues.single.end, Duration.zero);

      final TranscriptionService textService = TranscriptionService(
        config: config,
        client: _responseClient('plain transcript'),
      );
      expect(
        (await textService.transcribe(audio.path)).single.text,
        'plain transcript',
      );
    });

    test('auto 不发送 language，其他语言使用明确 API 值', () async {
      expect(TranscriptionLanguage.auto.apiValue, isEmpty);
      expect(TranscriptionLanguage.mandarin.apiValue, 'zh');
      expect(TranscriptionLanguage.cantonese.apiValue, 'yue');
      expect(TranscriptionLanguage.english.apiValue, 'en');
      expect(TranscriptionLanguage.japanese.apiValue, 'ja');

      final Map<String, String> captured = <String, String>{};
      final http.Client client = MockClient.streaming((
        http.BaseRequest request,
        http.ByteStream bodyStream,
      ) async {
        captured.addAll((request as http.MultipartRequest).fields);
        await bodyStream.toBytes();
        return http.StreamedResponse(_byteStream('ok'), 200);
      });
      final TranscriptionService service = TranscriptionService(
        config: const TranscriptionConfig(
          endpoint: 'https://example.test/audio/transcriptions',
          apiKey: 'key',
          model: 'model',
        ),
        client: client,
      );
      await service.transcribe(audio.path);
      expect(captured.containsKey('language'), isFalse);
    });

    test('未配置、远程未下载和本地缺失均明确抛错且不发请求', () async {
      var requests = 0;
      final http.Client client = MockClient.streaming((
        http.BaseRequest request,
        http.ByteStream bodyStream,
      ) async {
        requests += 1;
        return http.StreamedResponse(_byteStream('unexpected'), 200);
      });
      final TranscriptionService unconfigured = TranscriptionService(
        client: client,
      );
      expect(
        () => unconfigured.transcribe(audio.path),
        throwsA(
          isA<TranscriptionException>().having(
            (TranscriptionException error) => error.message,
            'message',
            contains('尚未配置'),
          ),
        ),
      );

      final TranscriptionService configured = TranscriptionService(
        config: config,
        client: client,
      );
      expect(
        () => configured.transcribe('https://example.test/audio.mp3'),
        throwsA(
          isA<TranscriptionException>().having(
            (TranscriptionException error) => error.message,
            'message',
            contains('尚未下载'),
          ),
        ),
      );
      expect(
        () => configured.transcribe('${temp.path}/missing.mp3'),
        throwsA(
          isA<TranscriptionException>().having(
            (TranscriptionException error) => error.message,
            'message',
            contains('不存在'),
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(requests, 0);
    });

    test('HTTP 错误和空响应不会被当成文稿', () async {
      final TranscriptionService errorService = TranscriptionService(
        config: config,
        client: _responseClient('unauthorized', statusCode: 401),
      );
      expect(
        () => errorService.transcribe(audio.path),
        throwsA(
          isA<TranscriptionException>().having(
            (TranscriptionException error) => error.message,
            'message',
            contains('401'),
          ),
        ),
      );
      final TranscriptionService emptyService = TranscriptionService(
        config: config,
        client: _responseClient('{"segments": []}'),
      );
      expect(
        () => emptyService.transcribe(audio.path),
        throwsA(isA<TranscriptionException>()),
      );
    });
  });

  testWidgets('TranscriptPage 高亮、搜索和点击 seek', (WidgetTester tester) async {
    final TranscriptStore store = TranscriptStore();
    addTearDown(store.dispose);
    await store.save(
      bookId: 'book',
      chapterId: 'chapter',
      cues: <TranscriptCue>[_cue(0, 2000, '第一句'), _cue(2000, 4000, '第二句')],
    );
    final ValueNotifier<Duration> position = ValueNotifier<Duration>(
      Duration.zero,
    );
    addTearDown(position.dispose);
    final List<Duration> seeks = <Duration>[];

    await tester.pumpWidget(
      MaterialApp(
        home: TranscriptPage(
          store: store,
          bookId: 'book',
          chapterId: 'chapter',
          positionListenable: position,
          onSeek: (Duration value) async {
            seeks.add(value);
            position.value = value;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('第一句'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('第一句')).style?.fontWeight,
      FontWeight.w600,
    );

    position.value = const Duration(milliseconds: 2500);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      tester.widget<Text>(find.text('第二句')).style?.fontWeight,
      FontWeight.w600,
    );

    await tester.enterText(find.byType(TextField), '第二');
    await tester.pump();
    expect(find.text('第一句'), findsNothing);
    expect(find.text('第二句'), findsOneWidget);
    await tester.tap(find.text('第二句'));
    await tester.pump();
    expect(seeks, <Duration>[const Duration(seconds: 2)]);
    expect(tester.takeException(), isNull);
  });
}
