import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/app_sync_coordinator.dart';
import 'package:tingshu_app/services/cloud_sync_service.dart';
import 'package:tingshu_app/services/custom_source_store.dart';
import 'package:tingshu_app/services/library_store.dart';
import 'package:tingshu_app/services/sync_payload.dart';
import 'package:tingshu_app/sources/dynamic/source_rule.dart';

final DateTime _oldTime = DateTime.utc(2024, 1, 1);
final DateTime _newTime = DateTime.utc(2024, 2, 1);

Book _book(String rawId, [String title = '书名']) => Book.create(
  sourceId: 'demo',
  rawId: rawId,
  title: title,
  chapters: const <Chapter>[
    Chapter(id: 'c1', title: '第一集', duration: Duration(minutes: 10)),
    Chapter(id: 'c2', title: '第二集', duration: Duration(minutes: 12)),
  ],
);

SourceRule _rule(String id, String name) =>
    SourceRule.fromJson(<String, dynamic>{
      'id': id,
      'name': name,
      'home': 'https://example.com',
      'search': <String, dynamic>{
        'url': '/search?name={keyword}',
        'items': r'$.data[*]',
        'id': r'$.id',
        'title': r'$.name',
      },
      'play': <String, dynamic>{'audio': r'$.audio'},
    });

Map<String, dynamic> _favorite(
  Book book,
  DateTime updatedAt, {
  String? title,
}) => <String, dynamic>{
  ...(title == null ? book : book.copyWith(title: title))
      .copyWith(chapters: const <Chapter>[])
      .toJson(),
  'updatedAt': updatedAt.toUtc().toIso8601String(),
};

Map<String, dynamic> _history(
  Book book,
  DateTime updatedAt,
  int seconds, {
  String? title,
}) => LibraryEntry(
  book: (title == null ? book : book.copyWith(title: title)).copyWith(
    chapters: const <Chapter>[],
  ),
  chapterId: 'c1',
  chapterTitle: '第一集',
  chapterDuration: const Duration(minutes: 10),
  position: Duration(seconds: seconds),
  updatedAt: updatedAt,
).toJson();

Map<String, dynamic> _position(Book book, DateTime updatedAt, int seconds) =>
    ChapterProgress(
      bookId: book.id,
      chapterId: 'c1',
      chapterTitle: '第一集',
      chapterDuration: const Duration(minutes: 10),
      position: Duration(seconds: seconds),
      updatedAt: updatedAt,
    ).toJson();

Map<String, dynamic> _bookmark(
  String id,
  Book book,
  DateTime updatedAt,
  String note,
) => Bookmark(
  id: id,
  bookId: book.id,
  chapterId: 'c1',
  chapterTitle: '第一集',
  position: const Duration(seconds: 30),
  note: note,
  createdAt: updatedAt,
  updatedAt: updatedAt,
).toJson();

Map<String, dynamic> _sourceRecord(SourceRule rule, DateTime updatedAt) =>
    <String, dynamic>{
      ...rule.toJson(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };

String _positionKey(Book book) => '${book.id}/c1';

class _MemoryCloud {
  String? backup;

  CloudSyncService service(CloudSyncSettings settings) {
    final MockClient client = MockClient((http.Request request) async {
      switch (request.method) {
        case 'MKCOL':
          return http.Response('', 405);
        case 'GET':
          return http.Response.bytes(
            utf8.encode(backup ?? ''),
            backup == null ? 404 : 200,
          );
        case 'PUT':
          backup = utf8.decode(request.bodyBytes);
          return http.Response('', 201);
        default:
          return http.Response('unexpected', 400);
      }
    });
    final CloudSyncService service = CloudSyncService(settings, client: client);
    addTearDown(service.close);
    return service;
  }
}

AppSyncCoordinator _coordinator({
  required LibraryStore library,
  required CustomSourceStore sources,
  required CloudSyncService service,
  required String deviceId,
  required int Function() readRevision,
  required void Function(int revision) writeRevision,
  PlaybackSettingsExporter? exportPlaybackSettings,
  PlaybackSettingsApplier? applyPlaybackSettings,
}) => AppSyncCoordinator(
  libraryStore: library,
  customSourceStore: sources,
  cloudSyncService: service,
  deviceId: deviceId,
  loadRevision: readRevision,
  saveRevision: writeRevision,
  exportPlaybackSettings: exportPlaybackSettings,
  applyPlaybackSettings: applyPlaybackSettings,
);

const CloudSyncSettings _settings = CloudSyncSettings(
  webdavUrl: 'https://example.com/dav',
  enabled: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;
  late _MemoryCloud cloud;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefs = await SharedPreferences.getInstance();
    cloud = _MemoryCloud();
  });

  test('双端新增合并、较新记录胜出、播放回调及重载持久化', () async {
    final Book shared = _book('shared');
    final Book onlyA = _book('only-a', 'A 的书');
    final Book onlyB = _book('only-b', 'B 的书');
    final LibraryStore libraryA = LibraryStore(prefs);
    final LibraryStore libraryB = LibraryStore(prefs);
    final CustomSourceStore sourcesA = CustomSourceStore(prefs);
    final CustomSourceStore sourcesB = CustomSourceStore(prefs);

    libraryA.applySyncSnapshot(
      favorites: <dynamic>[
        _favorite(shared, _oldTime, title: '旧书名'),
        _favorite(onlyA, _oldTime),
      ],
      history: <String, dynamic>{
        shared.id: _history(shared, _oldTime, 10, title: '旧书名'),
        onlyA.id: _history(onlyA, _oldTime, 11),
      },
      chapterPositions: <String, dynamic>{
        _positionKey(shared): _position(shared, _oldTime, 12),
        _positionKey(onlyA): _position(onlyA, _oldTime, 13),
      },
      bookmarks: <dynamic>[
        _bookmark('shared-bookmark', shared, _oldTime, '旧备注'),
        _bookmark('bookmark-a', onlyA, _oldTime, 'A 的书签'),
      ],
    );
    libraryB.applySyncSnapshot(
      favorites: <dynamic>[
        _favorite(shared, _newTime, title: '新书名'),
        _favorite(onlyB, _newTime),
      ],
      history: <String, dynamic>{
        shared.id: _history(shared, _newTime, 100, title: '新书名'),
        onlyB.id: _history(onlyB, _newTime, 101),
      },
      chapterPositions: <String, dynamic>{
        _positionKey(shared): _position(shared, _newTime, 102),
        _positionKey(onlyB): _position(onlyB, _newTime, 103),
      },
      bookmarks: <dynamic>[
        _bookmark('shared-bookmark', shared, _newTime, '新备注'),
        _bookmark('bookmark-b', onlyB, _newTime, 'B 的书签'),
      ],
    );
    await sourcesA.applySyncSnapshot(
      customSources: <dynamic>[
        _sourceRecord(_rule('shared_rule', '旧规则'), _oldTime),
        _sourceRecord(_rule('rule_a', 'A 的规则'), _oldTime),
      ],
    );
    await sourcesB.applySyncSnapshot(
      customSources: <dynamic>[
        _sourceRecord(_rule('shared_rule', '新规则'), _newTime),
        _sourceRecord(_rule('rule_b', 'B 的规则'), _newTime),
      ],
    );

    int revisionA = 2;
    int revisionB = 4;
    final List<Map<String, dynamic>> playbackA = <Map<String, dynamic>>[];
    final List<Map<String, dynamic>> playbackB = <Map<String, dynamic>>[];
    final AppSyncCoordinator coordinatorA = _coordinator(
      library: libraryA,
      sources: sourcesA,
      service: cloud.service(_settings),
      deviceId: 'device-a',
      readRevision: () => revisionA,
      writeRevision: (int value) => revisionA = value,
      exportPlaybackSettings: () => <String, dynamic>{'speed': 1.25},
      applyPlaybackSettings: playbackA.add,
    );
    final AppSyncCoordinator coordinatorB = _coordinator(
      library: libraryB,
      sources: sourcesB,
      service: cloud.service(_settings),
      deviceId: 'device-b',
      readRevision: () => revisionB,
      writeRevision: (int value) => revisionB = value,
      exportPlaybackSettings: () => <String, dynamic>{'sleepTimer': 30},
      applyPlaybackSettings: playbackB.add,
    );

    final SyncPayload firstA = await coordinatorA.sync();
    final SyncPayload firstB = await coordinatorB.sync();
    final SyncPayload finalA = await coordinatorA.sync();

    expect(firstA.revision, 3);
    expect(firstB.revision, 5);
    expect(finalA.revision, 5);
    expect(revisionA, 5);
    expect(revisionB, 5);
    expect(coordinatorA.lastSyncedAt, finalA.updatedAt);
    expect(coordinatorB.lastSyncedAt, firstB.updatedAt);
    expect(coordinatorA.isSyncing, isFalse);
    expect(playbackB.single, <String, dynamic>{
      'speed': 1.25,
      'sleepTimer': 30,
    });
    expect(playbackA.last, <String, dynamic>{'speed': 1.25, 'sleepTimer': 30});

    void expectMerged(LibraryStore library, CustomSourceStore sources) {
      expect(library.favorites, hasLength(3));
      expect(
        library.favorites
            .singleWhere((Book book) => book.id == shared.id)
            .title,
        '新书名',
      );
      expect(library.history, hasLength(3));
      expect(library.entryFor(shared.id)!.position.inSeconds, 100);
      expect(library.positionFor(shared.id, 'c1').inSeconds, 102);
      expect(library.bookmarks, hasLength(3));
      expect(
        library.bookmarks
            .singleWhere((Bookmark item) => item.id == 'shared-bookmark')
            .note,
        '新备注',
      );
      expect(sources.rules, hasLength(3));
      expect(
        sources.rules
            .singleWhere((SourceRule rule) => rule.id == 'shared_rule')
            .name,
        '新规则',
      );
    }

    expectMerged(libraryA, sourcesA);
    expectMerged(libraryB, sourcesB);
    expectMerged(LibraryStore(prefs), CustomSourceStore(prefs));
  });

  test('收藏历史书签及规则删除通过墓碑传播，旧数据不能复活', () async {
    final Book deleted = _book('deleted');
    final Book kept = _book('kept', '保留的书');
    final LibraryStore libraryA = LibraryStore(prefs);
    final LibraryStore libraryB = LibraryStore(prefs);
    final CustomSourceStore sourcesA = CustomSourceStore(prefs);
    final CustomSourceStore sourcesB = CustomSourceStore(prefs);
    final List<dynamic> oldFavorites = <dynamic>[
      _favorite(deleted, _oldTime),
      _favorite(kept, _oldTime),
    ];
    final Map<String, dynamic> oldHistory = <String, dynamic>{
      deleted.id: _history(deleted, _oldTime, 10),
      kept.id: _history(kept, _oldTime, 20),
    };
    final Map<String, dynamic> oldPositions = <String, dynamic>{
      _positionKey(deleted): _position(deleted, _oldTime, 11),
      '${deleted.id}/c2': ChapterProgress(
        bookId: deleted.id,
        chapterId: 'c2',
        position: const Duration(seconds: 12),
        updatedAt: _oldTime,
      ).toJson(),
      _positionKey(kept): _position(kept, _oldTime, 21),
    };
    final List<dynamic> oldBookmarks = <dynamic>[
      _bookmark('deleted-bookmark', deleted, _oldTime, '删除'),
      _bookmark('kept-bookmark', kept, _oldTime, '保留'),
    ];
    final List<dynamic> oldSources = <dynamic>[
      _sourceRecord(_rule('deleted_rule', '删除规则'), _oldTime),
      _sourceRecord(_rule('kept_rule', '保留规则'), _oldTime),
    ];

    for (final LibraryStore library in <LibraryStore>[libraryA, libraryB]) {
      library.applySyncSnapshot(
        favorites: oldFavorites,
        history: oldHistory,
        chapterPositions: oldPositions,
        bookmarks: oldBookmarks,
      );
    }
    for (final CustomSourceStore sources in <CustomSourceStore>[
      sourcesA,
      sourcesB,
    ]) {
      await sources.applySyncSnapshot(customSources: oldSources);
    }

    int revisionA = 0;
    int revisionB = 0;
    final AppSyncCoordinator coordinatorA = _coordinator(
      library: libraryA,
      sources: sourcesA,
      service: cloud.service(_settings),
      deviceId: 'device-a',
      readRevision: () => revisionA,
      writeRevision: (int value) => revisionA = value,
    );
    final AppSyncCoordinator coordinatorB = _coordinator(
      library: libraryB,
      sources: sourcesB,
      service: cloud.service(_settings),
      deviceId: 'device-b',
      readRevision: () => revisionB,
      writeRevision: (int value) => revisionB = value,
    );
    await coordinatorA.sync();
    await coordinatorB.sync();

    libraryB.toggleFavorite(deleted);
    libraryB.removeHistory(deleted.id);
    libraryB.removeBookmark('deleted-bookmark');
    await sourcesB.delete('deleted_rule');
    await coordinatorB.sync();
    await coordinatorA.sync();

    void expectDeleted(LibraryStore library, CustomSourceStore sources) {
      expect(library.favorites.map((Book book) => book.id), <String>[kept.id]);
      expect(library.history.map((LibraryEntry item) => item.book.id), <String>[
        kept.id,
      ]);
      expect(library.chapterProgress(deleted.id, 'c1'), isNull);
      expect(library.chapterProgress(deleted.id, 'c2'), isNull);
      expect(library.positionFor(kept.id, 'c1').inSeconds, 21);
      expect(library.bookmarks.map((Bookmark item) => item.id), <String>[
        'kept-bookmark',
      ]);
      expect(sources.rules.map((SourceRule rule) => rule.id), <String>[
        'kept_rule',
      ]);
    }

    expectDeleted(libraryA, sourcesA);

    libraryA.applySyncSnapshot(
      favorites: <dynamic>[_favorite(deleted, _oldTime)],
      history: <String, dynamic>{deleted.id: _history(deleted, _oldTime, 10)},
      chapterPositions: <String, dynamic>{
        _positionKey(deleted): _position(deleted, _oldTime, 11),
      },
      bookmarks: <dynamic>[
        _bookmark('deleted-bookmark', deleted, _oldTime, '删除'),
      ],
    );
    await sourcesA.applySyncSnapshot(
      customSources: <dynamic>[
        _sourceRecord(_rule('deleted_rule', '删除规则'), _oldTime),
      ],
    );
    expectDeleted(libraryA, sourcesA);
    expectDeleted(LibraryStore(prefs), CustomSourceStore(prefs));

    final Map<String, dynamic> deletions =
        libraryA.exportSyncSnapshot()['deletions'] as Map<String, dynamic>;
    expect(deletions, contains('favorites:${deleted.id}'));
    expect(deletions, contains('history:${deleted.id}'));
    expect(deletions, contains('chapterPositions:${deleted.id}/c1'));
    expect(deletions, contains('chapterPositions:${deleted.id}/c2'));
    expect(deletions, contains('bookmarks:deleted-bookmark'));
    final Map<String, dynamic> sourceDeletions =
        sourcesA.exportSyncSnapshot()['deletions'] as Map<String, dynamic>;
    expect(sourceDeletions, contains('customSources:deleted_rule'));

    libraryA.clearHistory();
    final Map<String, dynamic> clearedDeletions =
        libraryA.exportSyncSnapshot()['deletions'] as Map<String, dynamic>;
    expect(clearedDeletions, contains('history:${kept.id}'));
    expect(clearedDeletions, contains('chapterPositions:${kept.id}/c1'));
    expect(libraryA.favorites, hasLength(1));
    expect(LibraryStore(prefs).history, isEmpty);
  });

  test('关闭规则同步时仍同步书库但不应用远端规则', () async {
    final Book remoteBook = _book('remote', '远端书');
    cloud.backup = jsonEncode(
      SyncPayload(
        deviceId: 'remote',
        revision: 7,
        updatedAt: _newTime,
        favorites: <dynamic>[_favorite(remoteBook, _newTime)],
        customSources: <dynamic>[
          _sourceRecord(_rule('remote_rule', '远端规则'), _newTime),
        ],
      ).toJson(),
    );
    final LibraryStore library = LibraryStore(prefs);
    final CustomSourceStore sources = CustomSourceStore(prefs);
    await sources.applySyncSnapshot(
      customSources: <dynamic>[
        _sourceRecord(_rule('local_rule', '本地规则'), _oldTime),
      ],
    );
    int revision = 0;
    final AppSyncCoordinator coordinator = _coordinator(
      library: library,
      sources: sources,
      service: cloud.service(_settings.copyWith(syncPlugins: false)),
      deviceId: 'local',
      readRevision: () => revision,
      writeRevision: (int value) => revision = value,
    );

    final SyncPayload result = await coordinator.sync();

    expect(library.favorites.single.id, remoteBook.id);
    expect(sources.rules.single.id, 'local_rule');
    expect(
      (result.customSources!.single as Map<String, dynamic>)['id'],
      'local_rule',
    );
    expect(result.revision, 8);
  });

  test('旧收藏用历史时间迁移且同步时间戳持久化', () async {
    final Book book = _book('legacy');
    final DateTime historyTime = DateTime.utc(2023, 3, 4, 5, 6, 7);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'favorites_v1': jsonEncode(<dynamic>[book.toJson()]),
      'history_v1': jsonEncode(<String, dynamic>{
        book.id: _history(book, historyTime, 42),
      }),
    });
    prefs = await SharedPreferences.getInstance();

    final LibraryStore store = LibraryStore(prefs);
    expect(store.favoriteUpdatedAt(book.id), historyTime);
    final List<dynamic> exported =
        store.exportSyncSnapshot()['favorites'] as List<dynamic>;
    expect(
      (exported.single as Map<String, dynamic>)['updatedAt'],
      historyTime.millisecondsSinceEpoch,
    );

    final LibraryStore reloaded = LibraryStore(prefs);
    expect(reloaded.favoriteUpdatedAt(book.id), historyTime);
    expect(reloaded.favorites.single.id, book.id);
  });

  test('手动同步状态可观察且拒绝并发', () async {
    final Completer<void> getStarted = Completer<void>();
    final Completer<void> releaseGet = Completer<void>();
    final MockClient client = MockClient((http.Request request) async {
      if (request.method == 'MKCOL') return http.Response('', 405);
      if (request.method == 'GET') {
        getStarted.complete();
        await releaseGet.future;
        return http.Response('missing', 404);
      }
      if (request.method == 'PUT') return http.Response('', 201);
      return http.Response('unexpected', 400);
    });
    final CloudSyncService service = CloudSyncService(
      _settings,
      client: client,
    );
    addTearDown(service.close);
    addTearDown(() {
      if (!releaseGet.isCompleted) releaseGet.complete();
    });
    int revision = 0;
    final AppSyncCoordinator coordinator = _coordinator(
      library: LibraryStore(prefs),
      sources: CustomSourceStore(prefs),
      service: service,
      deviceId: 'device',
      readRevision: () => revision,
      writeRevision: (int value) => revision = value,
    );

    final Future<SyncPayload> first = coordinator.sync();
    await getStarted.future;
    expect(coordinator.isSyncing, isTrue);
    expect(coordinator.lastSyncedAt, isNull);
    await expectLater(coordinator.sync(), throwsStateError);

    releaseGet.complete();
    final SyncPayload result = await first;
    expect(result.revision, 1);
    expect(revision, 1);
    expect(coordinator.isSyncing, isFalse);
    expect(coordinator.lastSyncedAt, result.updatedAt);
  });
}
