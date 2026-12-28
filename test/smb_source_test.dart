// 测试直接验证 just_audio 标为 experimental 的 range 响应契约。
// ignore_for_file: experimental_member_use

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/smb_account_store.dart';
import 'package:tingshu_app/sources/smb_source.dart';
import 'package:tingshu_app/sources/source.dart';

SmbAccount _account({
  String id = 'one',
  String name = 'NAS 一',
  String host = 'nas-one',
  String password = 'secret',
  String share = 'media',
  String rootPath = 'Audio',
  bool enabled = true,
}) {
  return SmbAccount(
    id: id,
    name: name,
    host: host,
    domain: 'WORKGROUP',
    username: 'reader',
    password: password,
    share: share,
    rootPath: rootPath,
    enabled: enabled,
  );
}

SmbEntry _directory(String name) =>
    SmbEntry(name: name, path: '/$name', isDirectory: true);

SmbEntry _file(String name, [int size = 16]) =>
    SmbEntry(name: name, path: '/$name', isDirectory: false, size: size);

_FakeSmbAdapter _treeAdapter() {
  return _FakeSmbAdapter(
    shares: const <SmbEntry>[
      SmbEntry(name: 'media', path: '/media', isDirectory: true),
    ],
    directories: <String, List<SmbEntry>>{
      '/media/Audio': <SmbEntry>[
        _directory('Book'),
        _file('ignored.txt'),
        _file('第10集.mp3'),
        _file('第2集.mp3'),
        _directory('Empty'),
      ],
      '/media/Audio/Book': <SmbEntry>[
        _file('10.mp3'),
        _file('2.mp3'),
        _file('1.MP3'),
        _directory('Deep'),
      ],
      '/media/Audio/Book/Deep': <SmbEntry>[_file('deep.m4a')],
      '/media/Audio/Empty': <SmbEntry>[],
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SMB 账号配置', () {
    test('JSON、增删改、启停和 SharedPreferences 重载', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final SmbAccountStore store = SmbAccountStore(prefs);
      final SmbAccount first = _account(
        password: 'p@ ss',
        rootPath: r'\Audio\Books\',
      );

      expect(first.toString(), isNot(contains('p@ ss')));
      expect(first.toRedactedJson()['password'], '******');
      expect(first.redact('bad p@ ss'), 'bad ******');
      expect(first.redact('bad p%40%20ss'), 'bad ******');
      expect(first.redact('bad p%40+ss'), 'bad ******');
      expect(await store.save(first), isNull);
      expect(store.accounts.single.rootPath, 'Audio/Books');
      expect(store.accounts.single.username, 'reader');

      await store.save(_account(id: 'two', name: 'NAS 二', host: 'nas-two'));
      await store.save(store.byId('one')!.copyWith(name: '客厅 NAS'));
      await store.setEnabled('two', false);

      final SmbAccountStore reloaded = SmbAccountStore(prefs);
      expect(reloaded.accounts, hasLength(2));
      expect(reloaded.byId('one')!.name, '客厅 NAS');
      expect(reloaded.byId('one')!.password, 'p@ ss');
      expect(reloaded.byId('two')!.enabled, isFalse);
      expect(
        reloaded.byId('one')!.toJson(),
        SmbAccount.fromJson(reloaded.byId('one')!.toJson()).toJson(),
      );

      await reloaded.delete('two');
      expect(SmbAccountStore(prefs).accounts.map((SmbAccount a) => a.id), [
        'one',
      ]);
    });

    test('非法主机、共享和目录不会进入存储', () async {
      final SmbAccountStore store = SmbAccountStore();
      expect(await store.save(_account(share: '')), isNotNull);
      expect(await store.save(_account(host: 'smb://nas/share')), isNotNull);
      expect(await store.save(_account(host: 'nas:445')), isNotNull);
      expect(await store.save(_account(rootPath: '../private')), isNotNull);
      expect(store.accounts, isEmpty);

      SharedPreferences.setMockInitialValues(<String, Object>{
        SmbAccountStore.storageKey: 'broken-json',
      });
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(SmbAccountStore(prefs).accounts, isEmpty);
    });
  });

  test('路径拼接、根目录约束和显示名', () {
    final SmbAccount account = _account(rootPath: r'\Audio\Books\');
    expect(SmbPath.root(account), '/media/Audio/Books');
    expect(SmbPath.child('/media/Audio', 'Book'), '/media/Audio/Book');
    expect(
      SmbPath.relative('/media/Audio', '/media/Audio/Book/a.mp3'),
      'Book/a.mp3',
    );
    expect(SmbPath.relative('/media/Audio', '/media/Audio2/a.mp3'), isNull);
    expect(SmbPath.displayName('/media/Audio/Book', 'fallback'), 'Book');
    expect(() => SmbPath.child('/media', '..'), throwsArgumentError);
    expect(() => SmbPath.normalize('/media/a/../b'), throwsArgumentError);
  });

  test('共享枚举与连接测试使用临时连接且始终关闭', () async {
    final List<_FakeSmbAdapter> created = <_FakeSmbAdapter>[];
    final SmbSource source = SmbSource(
      store: SmbAccountStore(),
      adapterFactory: (SmbAccount account) async {
        final _FakeSmbAdapter adapter = _FakeSmbAdapter(
          shares: <SmbEntry>[
            _directory('Video'),
            _directory('IPC\$'),
            _directory('Music'),
            _directory('music'),
          ],
          directories: <String, List<SmbEntry>>{'/media/Audio': <SmbEntry>[]},
        );
        created.add(adapter);
        return adapter;
      },
    );

    final List<String> shares = await source.listShares(_account(share: ''));
    expect(shares, <String>['music', 'Video']);
    await source.testConnection(_account());
    expect(created, hasLength(2));
    expect(
      created.every((_FakeSmbAdapter adapter) => adapter.closeCount == 1),
      isTrue,
    );
    expect(created.last.listedPaths, <String>['/media/Audio']);
    await source.dispose();
  });

  test('连接错误中的密码被脱敏', () async {
    const String password = 'never-log-this';
    final _FakeSmbAdapter adapter = _FakeSmbAdapter(
      directories: <String, List<SmbEntry>>{},
      listError: 'authentication failed: $password',
    );
    final SmbSource source = SmbSource(
      store: SmbAccountStore(),
      adapterFactory: (SmbAccount account) async => adapter,
    );
    await expectLater(
      source.testConnection(_account(password: password)),
      throwsA(
        predicate(
          (Object error) =>
              !error.toString().contains(password) &&
              error.toString().contains('******'),
        ),
      ),
    );
    expect(adapter.closeCount, 1);
  });

  test('多账号递归按文件夹成书、自然排序、搜索和分类', () async {
    final SmbAccountStore store = SmbAccountStore();
    await store.save(_account());
    await store.save(_account(id: 'two', name: 'NAS 二', host: 'nas-two'));
    final _FakeSmbAdapter one = _treeAdapter();
    final _FakeSmbAdapter two = _FakeSmbAdapter(
      directories: <String, List<SmbEntry>>{
        '/media/Audio': <SmbEntry>[_directory('Book')],
        '/media/Audio/Book': <SmbEntry>[_file('same.mp3')],
      },
    );
    var connectionCount = 0;
    final SmbSource source = SmbSource(
      store: store,
      adapterFactory: (SmbAccount account) async {
        connectionCount++;
        return account.id == 'one' ? one : two;
      },
    );
    addTearDown(source.dispose);

    final List<Book> books = await source.catalog();
    expect(books, hasLength(4));
    expect(books.map((Book book) => book.id).toSet(), hasLength(4));
    expect(
      books.every(
        (Book book) =>
            book.id.contains(book.extra['accountId']! as String) &&
            book.rawId.startsWith('${book.extra['accountId']}:'),
      ),
      isTrue,
    );
    final Book root = books.singleWhere((Book book) => book.rawId == 'one:.');
    expect(root.chapters.map((Chapter chapter) => chapter.title), <String>[
      '第2集.mp3',
      '第10集.mp3',
    ]);
    final Book book = books.singleWhere(
      (Book item) => item.rawId == 'one:Book',
    );
    expect(book.title, 'Book');
    expect(book.category, 'NAS 一');
    expect(book.chapters.map((Chapter chapter) => chapter.title), <String>[
      '1.MP3',
      '2.mp3',
      '10.mp3',
    ]);
    expect(
      book.chapters.every((Chapter chapter) => chapter.url == null),
      isTrue,
    );
    expect(book.chapters.first.extra['path'], '/media/Audio/Book/1.MP3');

    expect(
      (await source.catalog(category: 'account:two')).single.author,
      'NAS 二',
    );
    expect((await source.catalog(category: 'NAS 二')).single.rawId, 'two:Book');
    expect((await source.search('deep')).single.rawId, 'one:Book/Deep');
    expect((await source.search('NAS 二')).single.author, 'NAS 二');
    expect(source.categories, <String>['NAS 一', 'NAS 二']);

    // 第二次加载复用每个账号的连接，而不是重新认证。
    await source.catalog();
    expect(connectionCount, 2);
    await store.setEnabled('two', false);
    expect(source.categories, <String>['NAS 一']);
    expect(
      (await source.catalog()).every((Book item) => item.author == 'NAS 一'),
      isTrue,
    );
    // 播放不再抛 UnsupportedError：返回可流式播放的描述，真实随机访问
    // 由 createAudioSource 交给 just_audio。
    final Playable playable = await source.resolve(book, book.chapters.first);
    expect(playable.kind, PlayableKind.stream);
    expect(playable.url, startsWith('smb://'));
    expect(playable.mimeType, 'audio/mpeg');
    expect(source, isA<StreamingContentSource>());
  });

  test('递归深度和条目上限不会触发额外目录请求', () async {
    Future<SmbSource> limitedSource({
      required int depth,
      required int entries,
      required _FakeSmbAdapter adapter,
    }) async {
      final SmbAccountStore store = SmbAccountStore();
      await store.save(_account());
      final SmbSource source = SmbSource(
        store: store,
        adapterFactory: (SmbAccount account) async => adapter,
        maxDepth: depth,
        maxEntries: entries,
      );
      addTearDown(source.dispose);
      return source;
    }

    final _FakeSmbAdapter depthAdapter = _treeAdapter();
    final SmbSource depthSource = await limitedSource(
      depth: 0,
      entries: 50,
      adapter: depthAdapter,
    );
    final List<Book> rootOnly = await depthSource.catalog();
    expect(rootOnly.single.rawId, 'one:.');
    expect(depthAdapter.listedPaths, <String>['/media/Audio']);

    final _FakeSmbAdapter entryAdapter = _treeAdapter();
    final SmbSource entrySource = await limitedSource(
      depth: 8,
      entries: 1,
      adapter: entryAdapter,
    );
    expect(await entrySource.catalog(), isEmpty);
    expect(entryAdapter.listedPaths, <String>['/media/Audio']);
  });

  test('range 流只读请求字节，支持钳制、非法范围和取消释放', () async {
    final Uint8List bytes = Uint8List.fromList(
      List<int>.generate(20, (int index) => index),
    );
    final _FakeSmbAdapter adapter = _FakeSmbAdapter(
      directories: <String, List<SmbEntry>>{},
      files: <String, Uint8List>{'/media/a.mp3': bytes},
    );
    final SmbAudioSource audio = SmbAudioSource(
      adapter: adapter,
      path: '/media/a.mp3',
      chunkSize: 3,
    );

    final StreamAudioResponse response = await audio.request(4, 11);
    expect(response.contentType, 'audio/mpeg');
    expect(response.rangeRequestsSupported, isTrue);
    expect(response.sourceLength, 20);
    expect(response.contentLength, 7);
    expect(response.offset, 4);
    final List<List<int>> chunks = await response.stream.toList();
    expect(chunks.expand((List<int> chunk) => chunk), <int>[
      4,
      5,
      6,
      7,
      8,
      9,
      10,
    ]);
    expect(chunks.every((List<int> chunk) => chunk.length <= 3), isTrue);
    final _FakeRandomAccessFile file = adapter.opened.single;
    expect(file.setPositions, <int>[4]);
    expect(file.readSizes, <int>[3, 3, 1]);
    expect(file.closeCount, 1);

    final StreamAudioResponse clamped = await audio.request(18, 100);
    expect(clamped.contentLength, 2);
    expect(
      await clamped.stream.expand((List<int> chunk) => chunk).toList(),
      <int>[18, 19],
    );

    final int beforeInvalid = adapter.opened.length;
    await expectLater(audio.request(-1), throwsRangeError);
    expect(adapter.opened, hasLength(beforeInvalid));
    await expectLater(audio.request(21), throwsRangeError);
    expect(adapter.opened.last.closeCount, 1);

    final StreamAudioResponse empty = await audio.request(20, 100);
    expect(empty.contentLength, 0);
    expect(await empty.stream.toList(), isEmpty);
    expect(adapter.opened.last.closeCount, 1);

    final StreamAudioResponse cancelled = await audio.request(0, 12);
    final StreamIterator<List<int>> iterator = StreamIterator<List<int>>(
      cancelled.stream,
    );
    expect(await iterator.moveNext(), isTrue);
    await iterator.cancel();
    expect(adapter.opened.last.closeCount, 1);
  });

  test('内容源创建真实随机访问音源，缓存连接并由 dispose 释放', () async {
    final SmbAccountStore store = SmbAccountStore();
    await store.save(_account(id: 'play', rootPath: ''));
    final _FakeSmbAdapter adapter = _FakeSmbAdapter(
      directories: <String, List<SmbEntry>>{
        '/media': <SmbEntry>[_file('a.mp3')],
      },
      files: <String, Uint8List>{
        '/media/a.mp3': Uint8List.fromList(
          List<int>.generate(16, (int index) => index),
        ),
      },
    );
    var factoryCount = 0;
    final SmbSource source = SmbSource(
      store: store,
      adapterFactory: (SmbAccount account) async {
        factoryCount++;
        return adapter;
      },
    );

    final Book book = (await source.catalog()).single;
    final SmbAudioSource first = await source.createAudioSource(
      book,
      book.chapters.single,
      tag: 'chapter-tag',
    );
    expect(first.tag, 'chapter-tag');
    final StreamAudioResponse response = await first.request(3, 7);
    expect(
      await response.stream.expand((List<int> chunk) => chunk).toList(),
      <int>[3, 4, 5, 6],
    );
    await source.createAudioSource(book, book.chapters.single);
    expect(factoryCount, 1);

    await source.dispose();
    await source.dispose();
    expect(adapter.closeCount, 1);
    await expectLater(
      source.createAudioSource(book, book.chapters.single),
      throwsStateError,
    );
  });
}

class _FakeSmbAdapter implements SmbAdapter {
  _FakeSmbAdapter({
    this.shares = const <SmbEntry>[],
    required this.directories,
    this.files = const <String, Uint8List>{},
    this.listError,
  });

  final List<SmbEntry> shares;
  final Map<String, List<SmbEntry>> directories;
  final Map<String, Uint8List> files;
  final String? listError;
  final List<String> listedPaths = <String>[];
  final List<_FakeRandomAccessFile> opened = <_FakeRandomAccessFile>[];
  int closeCount = 0;
  bool closed = false;

  @override
  Future<List<SmbEntry>> listShares() async => List<SmbEntry>.of(shares);

  @override
  Future<List<SmbEntry>> listFiles(String path) async {
    if (closed) throw StateError('closed');
    listedPaths.add(path);
    if (listError != null) throw StateError(listError!);
    final List<SmbEntry>? entries = directories[path];
    if (entries == null) throw FileSystemException('not found', path);
    return List<SmbEntry>.of(entries);
  }

  @override
  Future<RandomAccessFile> open(String path) async {
    if (closed) throw StateError('closed');
    final Uint8List? bytes = files[path];
    if (bytes == null) throw FileSystemException('not found', path);
    final _FakeRandomAccessFile file = _FakeRandomAccessFile(bytes);
    opened.add(file);
    return file;
  }

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    closeCount++;
  }
}

class _FakeRandomAccessFile implements RandomAccessFile {
  _FakeRandomAccessFile(this.bytes);

  final Uint8List bytes;
  final List<int> setPositions = <int>[];
  final List<int> readSizes = <int>[];
  int _position = 0;
  int closeCount = 0;

  @override
  Future<int> length() async => bytes.length;

  @override
  Future<RandomAccessFile> setPosition(int position) async {
    setPositions.add(position);
    _position = position;
    return this;
  }

  @override
  Future<int> readInto(List<int> buffer, [int start = 0, int? end]) async {
    final int targetEnd = end ?? buffer.length;
    final int count = math.min(
      targetEnd - start,
      math.max(0, bytes.length - _position),
    );
    if (count <= 0) return 0;
    buffer.setRange(start, start + count, bytes, _position);
    _position += count;
    readSizes.add(count);
    return count;
  }

  @override
  Future<void> close() async {
    closeCount++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnimplementedError('测试未调用 ${invocation.memberName}');
  }
}
