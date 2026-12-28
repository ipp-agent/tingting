import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/services/cloud_sync_service.dart';
import 'package:tingshu_app/services/sync_payload.dart';

const String _password = 'never-print-this-password';
const CloudSyncSettings _settings = CloudSyncSettings(
  webdavUrl: 'https://example.com/dav',
  username: 'alice',
  password: _password,
  enabled: true,
);

SyncPayload _payload({
  String deviceId = 'local-device',
  int revision = 1,
  DateTime? updatedAt,
  List<dynamic>? favorites,
  Map<String, dynamic>? history,
  Map<String, dynamic>? chapterPositions,
  List<dynamic>? bookmarks,
  Map<String, dynamic>? playbackSettings,
  List<dynamic>? customSources,
  Map<String, dynamic>? deletions,
}) => SyncPayload(
  deviceId: deviceId,
  revision: revision,
  updatedAt: updatedAt ?? DateTime.utc(2024, 1, 1),
  favorites: favorites,
  history: history,
  chapterPositions: chapterPositions,
  bookmarks: bookmarks,
  playbackSettings: playbackSettings,
  customSources: customSources,
  deletions: deletions,
);

Map<String, dynamic> _decodedObject(String value) {
  final Object? decoded = jsonDecode(value);
  return decoded as Map<String, dynamic>;
}

Future<CloudSyncException> _expectCloudError(Future<dynamic> operation) async {
  try {
    await operation;
  } on CloudSyncException catch (error) {
    return error;
  }
  fail('预期抛出 CloudSyncException');
}

void main() {
  group('CloudSyncSettings', () {
    test('JSON 持久化密码，字符串日志形式脱敏', () {
      final Map<String, dynamic> json = _decodedObject(
        jsonEncode(_settings.toJson()),
      );
      final CloudSyncSettings restored = CloudSyncSettings.fromJson(json);

      expect(restored.webdavUrl, _settings.webdavUrl);
      expect(restored.username, 'alice');
      expect(restored.password, _password);
      expect(restored.enabled, isTrue);
      expect(restored.syncPlugins, isTrue);
      expect(restored.syncDeletions, isTrue);
      expect(_settings.toString(), isNot(contains(_password)));
      expect(_settings.toString(), contains('<redacted>'));
    });
  });

  group('CloudSyncService WebDAV', () {
    test('Basic Auth、MKCOL 405 与 PROPFIND Depth 0', () async {
      final List<http.Request> requests = <http.Request>[];
      final MockClient client = MockClient((http.Request request) async {
        requests.add(request);
        if (request.method == 'MKCOL') return http.Response('', 405);
        if (request.method == 'PROPFIND') {
          return http.Response('<multistatus/>', 207);
        }
        return http.Response('unexpected', 400);
      });
      final CloudSyncService service = CloudSyncService(
        _settings,
        client: client,
      );
      addTearDown(service.close);

      expect(await service.testConnection(), isTrue);
      expect(requests.map((http.Request r) => r.method), <String>[
        'MKCOL',
        'PROPFIND',
      ]);
      final String expectedAuth =
          'Basic ${base64Encode(utf8.encode('alice:$_password'))}';
      for (final http.Request request in requests) {
        expect(request.url.toString(), 'https://example.com/dav/Tingshu/');
        expect(request.headers['Authorization'], expectedAuth);
      }
      expect(requests.last.headers['Depth'], '0');
    });

    test('PUT 上传 UTF-8 backup.json，GET 下载同一对象', () async {
      String? uploadedBody;
      final List<http.Request> requests = <http.Request>[];
      final MockClient client = MockClient((http.Request request) async {
        requests.add(request);
        switch (request.method) {
          case 'MKCOL':
            return http.Response('', 201);
          case 'PUT':
            uploadedBody = utf8.decode(request.bodyBytes);
            return http.Response('', 201);
          case 'GET':
            return http.Response.bytes(
              utf8.encode(uploadedBody ?? ''),
              uploadedBody == null ? 404 : 200,
            );
          default:
            return http.Response('unexpected', 400);
        }
      });
      final CloudSyncService service = CloudSyncService(
        _settings,
        client: client,
      );
      addTearDown(service.close);
      final SyncPayload payload = _payload(
        updatedAt: DateTime.utc(2024, 2, 3, 4, 5, 6),
        favorites: <dynamic>[
          <String, dynamic>{'id': 'book:一', 'title': '中文书籍'},
        ],
      );

      await service.upload(payload);
      final SyncPayload? downloaded = await service.download();

      final http.Request put = requests.singleWhere(
        (http.Request request) => request.method == 'PUT',
      );
      final http.Request get = requests.singleWhere(
        (http.Request request) => request.method == 'GET',
      );
      expect(put.url.toString(), 'https://example.com/dav/Tingshu/backup.json');
      expect(get.url, put.url);
      expect(put.headers['Content-Type'], contains('charset=utf-8'));
      expect(uploadedBody, contains('中文书籍'));
      expect(_decodedObject(uploadedBody!)['deviceId'], 'local-device');
      expect(downloaded, isNotNull);
      expect(downloaded!.deviceId, 'local-device');
      expect(downloaded.updatedAt, DateTime.utc(2024, 2, 3, 4, 5, 6));
      expect(
        (downloaded.favorites!.single as Map<String, dynamic>)['title'],
        '中文书籍',
      );
    });

    test('GET 404 返回 null', () async {
      final MockClient client = MockClient((http.Request request) async {
        if (request.method == 'MKCOL') return http.Response('', 405);
        return http.Response('missing', 404);
      });
      final CloudSyncService service = CloudSyncService(
        _settings,
        client: client,
      );
      addTearDown(service.close);

      expect(await service.download(), isNull);
      expect(service.isSyncing, isFalse);
    });

    test('各操作非 2xx 错误可读且不泄露密码或响应体', () async {
      final MockClient client = MockClient((http.Request request) async {
        if (request.method == 'MKCOL') return http.Response('', 405);
        if (request.method == 'PROPFIND') {
          return http.Response('server echoed $_password', 401);
        }
        if (request.method == 'PUT') return http.Response('secret body', 422);
        return http.Response('secret body', 418);
      });
      final CloudSyncService service = CloudSyncService(
        _settings,
        client: client,
      );
      addTearDown(service.close);

      final CloudSyncException authError = await _expectCloudError(
        service.testConnection(),
      );
      final CloudSyncException uploadError = await _expectCloudError(
        service.upload(_payload()),
      );
      final CloudSyncException downloadError = await _expectCloudError(
        service.download(),
      );

      expect(authError.statusCode, 401);
      expect(uploadError.statusCode, 422);
      expect(downloadError.statusCode, 418);
      for (final CloudSyncException error in <CloudSyncException>[
        authError,
        uploadError,
        downloadError,
      ]) {
        expect(error.toString(), contains('HTTP ${error.statusCode}'));
        expect(error.toString(), isNot(contains(_password)));
        expect(error.toString(), isNot(contains('secret body')));
      }
    });

    test('非 http/https 地址在发请求前拒绝', () async {
      var calls = 0;
      final MockClient client = MockClient((http.Request request) async {
        calls++;
        return http.Response('', 200);
      });
      final CloudSyncService service = CloudSyncService(
        _settings.copyWith(webdavUrl: 'ftp://example.com/dav'),
        client: client,
      );
      addTearDown(service.close);

      final CloudSyncException error = await _expectCloudError(
        service.download(),
      );
      expect(error.message, contains('http/https'));
      expect(calls, 0);
      expect(service.isSyncing, isFalse);
    });

    test('并发操作被防重入锁拒绝，原操作结束后锁释放', () async {
      final Completer<void> requestStarted = Completer<void>();
      final Completer<void> releaseRequest = Completer<void>();
      final MockClient client = MockClient((http.Request request) async {
        if (!requestStarted.isCompleted) requestStarted.complete();
        await releaseRequest.future;
        if (request.method == 'MKCOL') return http.Response('', 405);
        return http.Response('', 404);
      });
      final CloudSyncService service = CloudSyncService(
        _settings,
        client: client,
      );
      addTearDown(service.close);
      addTearDown(() {
        if (!releaseRequest.isCompleted) releaseRequest.complete();
      });

      final Future<SyncPayload?> first = service.download();
      await requestStarted.future;
      expect(service.isSyncing, isTrue);
      await expectLater(service.upload(_payload()), throwsStateError);
      releaseRequest.complete();
      expect(await first, isNull);
      expect(service.isSyncing, isFalse);
    });

    test('sync 下载、按记录合并后上传；禁用时完全离线', () async {
      String? uploadedBody;
      var requests = 0;
      final SyncPayload remote = _payload(
        deviceId: 'remote-device',
        revision: 2,
        updatedAt: DateTime.utc(2024, 1, 2),
        favorites: <dynamic>[
          <String, dynamic>{'id': 'remote', 'title': '远端'},
        ],
      );
      final MockClient client = MockClient((http.Request request) async {
        requests++;
        if (request.method == 'MKCOL') return http.Response('', 405);
        if (request.method == 'GET') {
          return http.Response.bytes(
            utf8.encode(jsonEncode(remote.toJson())),
            200,
          );
        }
        if (request.method == 'PUT') {
          uploadedBody = utf8.decode(request.bodyBytes);
          return http.Response('', 201);
        }
        return http.Response('unexpected', 400);
      });
      final CloudSyncService service = CloudSyncService(
        _settings,
        client: client,
      );
      addTearDown(service.close);
      final SyncPayload local = _payload(
        favorites: <dynamic>[
          <String, dynamic>{'id': 'local', 'title': '本地'},
        ],
      );

      final SyncPayload merged = await service.sync(local);
      expect(merged.favorites, hasLength(2));
      expect(_decodedObject(uploadedBody!)['favorites'], hasLength(2));
      expect(requests, 3);

      final CloudSyncService disabled = CloudSyncService(
        _settings.copyWith(enabled: false),
        client: client,
      );
      addTearDown(disabled.close);
      final SyncPayload unchanged = await disabled.sync(local);
      expect(identical(unchanged, local), isTrue);
      expect(requests, 3);
    });
  });

  group('SyncPayload.merge', () {
    test('按记录时间/revision 合并并保留双端数据，坏元素安全忽略', () {
      final SyncPayload local = _payload(
        revision: 2,
        updatedAt: DateTime.utc(2024, 1, 10),
        favorites: <dynamic>[
          <String, dynamic>{
            'id': 'same',
            'title': '旧本地',
            'updatedAt': '2024-01-01T00:00:00Z',
          },
          <String, dynamic>{
            'id': 'local-only',
            'title': '保留本地',
            'createdAt': '2024-01-02T00:00:00Z',
          },
        ],
        history: <String, dynamic>{
          'newer-local': <String, dynamic>{
            'value': '本地新',
            'updatedAt': '2024-01-12T00:00:00Z',
          },
          'created-at': <String, dynamic>{
            'value': 'createdAt 较新',
            'createdAt': '2024-01-12T00:00:00Z',
          },
        },
        chapterPositions: <String, dynamic>{
          'chapter': <String, dynamic>{
            'position': 1,
            'createdAt': '2024-01-01T00:00:00Z',
            'revision': 1,
          },
        },
        playbackSettings: <String, dynamic>{'speed': 1.0},
        customSources: <dynamic>[
          <String, dynamic>{
            'id': 'source',
            'name': '旧源',
            'createdAt': '2024-01-01T00:00:00Z',
            'revision': 1,
          },
        ],
      );
      final SyncPayload remote = _payload(
        deviceId: 'remote-device',
        revision: 3,
        updatedAt: DateTime.utc(2024, 1, 11),
        favorites: <dynamic>[
          <String, dynamic>{
            'id': 'same',
            'title': '新远端',
            'updatedAt': '2024-01-12T00:00:00Z',
          },
          <String, dynamic>{'id': 'remote-only', 'title': '保留远端'},
          'bad item',
          <String, dynamic>{'title': '缺少 id，忽略'},
        ],
        history: <String, dynamic>{
          'newer-local': <String, dynamic>{
            'value': '远端旧',
            'updatedAt': '2024-01-11T00:00:00Z',
          },
          'created-at': <String, dynamic>{
            'value': '远端旧',
            'updatedAt': '2024-01-11T00:00:00Z',
          },
          'remote-only': <String, dynamic>{'value': '远端新增'},
        },
        chapterPositions: <String, dynamic>{
          'chapter': <String, dynamic>{
            'position': 2,
            'createdAt': '2024-01-01T00:00:00Z',
            'revision': 2,
          },
        },
        playbackSettings: <String, dynamic>{'speed': 2.0},
        customSources: <dynamic>[
          <String, dynamic>{
            'id': 'source',
            'name': '新源',
            'createdAt': '2024-01-01T00:00:00Z',
            'revision': 2,
          },
        ],
      );

      final SyncPayload merged = SyncPayload.merge(local, remote);

      expect(merged.deviceId, 'local-device');
      expect(merged.revision, 3);
      expect(merged.updatedAt, remote.updatedAt);
      expect(merged.favorites, hasLength(3));
      final Map<String, dynamic> favorite = merged.favorites!
          .whereType<Map<String, dynamic>>()
          .singleWhere((Map<String, dynamic> item) => item['id'] == 'same');
      expect(favorite['title'], '新远端');
      expect(
        merged.favorites!.whereType<Map<String, dynamic>>().map(
          (Map<String, dynamic> item) => item['id'],
        ),
        containsAll(<String>['local-only', 'remote-only']),
      );
      expect(merged.history, hasLength(3));
      expect(merged.history!['newer-local']!['value'], '本地新');
      expect(merged.history!['created-at']!['value'], 'createdAt 较新');
      expect(merged.chapterPositions!['chapter']!['position'], 2);
      expect(merged.playbackSettings!['speed'], 2.0);
      expect(
        (merged.customSources!.single as Map<String, dynamic>)['name'],
        '新源',
      );
    });

    test('较新墓碑删除记录，旧墓碑不删新记录，等时间墓碑优先', () {
      final SyncPayload local = _payload(
        favorites: <dynamic>[
          <String, dynamic>{
            'id': 'delete',
            'updatedAt': '2024-01-01T00:00:00Z',
          },
          <String, dynamic>{'id': 'keep', 'updatedAt': '2024-03-01T00:00:00Z'},
          <String, dynamic>{'id': 'equal', 'updatedAt': '2024-02-01T00:00:00Z'},
          <String, dynamic>{'id': 'legacy'},
        ],
        history: <String, dynamic>{
          'h1': <String, dynamic>{'updatedAt': '2024-01-01T00:00:00Z'},
          'h2': <String, dynamic>{'updatedAt': '2024-04-01T00:00:00Z'},
          'shared': <String, dynamic>{'updatedAt': '2024-01-01T00:00:00Z'},
        },
        bookmarks: <dynamic>[
          <String, dynamic>{
            'id': 'shared',
            'updatedAt': '2024-01-01T00:00:00Z',
          },
        ],
      );
      final SyncPayload remote = _payload(
        deviceId: 'remote-device',
        deletions: <String, dynamic>{
          'favorites:delete': <String, dynamic>{
            'deletedAt': '2024-02-01T00:00:00Z',
          },
          'favorites:keep': <String, dynamic>{
            'deletedAt': '2024-02-01T00:00:00Z',
          },
          'favorites:equal': <String, dynamic>{
            'deletedAt': '2024-02-01T00:00:00Z',
          },
          'favorites:legacy': <String, dynamic>{
            'deletedAt': '2024-01-01T00:00:00Z',
          },
          'history/h1': <String, dynamic>{'deletedAt': '2024-01-01T00:00:00Z'},
          'shared': <String, dynamic>{'deletedAt': '2024-02-01T00:00:00Z'},
          'broken': <String, dynamic>{'deletedAt': 'not-a-date'},
          'wrong-type': 42,
        },
      );

      final SyncPayload merged = SyncPayload.merge(local, remote);

      expect(
        merged.favorites!.whereType<Map<String, dynamic>>().map(
          (Map<String, dynamic> item) => item['id'],
        ),
        <String>['keep'],
      );
      expect(merged.history!.keys, <String>['h2']);
      expect(merged.bookmarks, isEmpty);
      expect(merged.deletions, hasLength(6));
      expect(
        merged.deletions!.values.every(
          (dynamic value) => value is Map<String, dynamic>,
        ),
        isTrue,
      );

      final SyncPayload withoutDeletionSync = SyncPayload.merge(
        local,
        remote,
        syncDeletions: false,
      );
      expect(withoutDeletionSync.favorites, hasLength(4));
      expect(withoutDeletionSync.history, hasLength(3));
      expect(withoutDeletionSync.bookmarks, hasLength(1));
      expect(withoutDeletionSync.deletions, isNull);
    });

    test('禁用插件同步时保留本地源，类型不明的字段反序列化时忽略', () {
      final SyncPayload local = _payload(
        customSources: <dynamic>[
          <String, dynamic>{'id': 'local'},
        ],
      );
      final SyncPayload remote = _payload(
        customSources: <dynamic>[
          <String, dynamic>{'id': 'remote'},
        ],
      );
      final SyncPayload merged = SyncPayload.merge(
        local,
        remote,
        syncPlugins: false,
      );
      expect(
        (merged.customSources!.single as Map<String, dynamic>)['id'],
        'local',
      );

      final SyncPayload decoded = SyncPayload.fromJson(<String, dynamic>{
        'schemaVersion': 'bad',
        'revision': 'bad',
        'updatedAt': 'bad',
        'favorites': <String, dynamic>{'wrong': 'container'},
        'history': <dynamic>[],
        'chapterPositions': 1,
        'bookmarks': 'wrong',
        'playbackSettings': <dynamic>[],
        'customSources': <String, dynamic>{},
        'deletions': <dynamic>[],
      });
      expect(decoded.schemaVersion, SyncPayload.currentSchemaVersion);
      expect(decoded.revision, 0);
      expect(
        decoded.updatedAt,
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );
      expect(decoded.favorites, isNull);
      expect(decoded.history, isNull);
      expect(decoded.chapterPositions, isNull);
      expect(decoded.bookmarks, isNull);
      expect(decoded.playbackSettings, isNull);
      expect(decoded.customSources, isNull);
      expect(decoded.deletions, isNull);
    });
  });
}
