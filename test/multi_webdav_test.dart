import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/services/storage_account_store.dart';
import 'package:tingshu_app/sources/multi_webdav_source.dart';
import 'package:tingshu_app/sources/webdav_source.dart';
import 'package:tingshu_app/ui/storage_accounts_page.dart';

StorageAccount _account(
  String id, {
  String? name,
  String? url,
  String? username,
  String? password,
  String rootPath = '',
  bool enabled = true,
}) {
  return StorageAccount(
    id: id,
    name: name ?? '账号 $id',
    url: url ?? 'https://$id.example.com/dav',
    username: username ?? '$id-user',
    password: password ?? '$id-password',
    rootPath: rootPath,
    enabled: enabled,
    updatedAt: DateTime.utc(2026, 1, 2, 3, 4, 5),
  );
}

String _directory(String href) =>
    '''
<d:response>
  <d:href>$href</d:href>
  <d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat>
</d:response>''';

String _file(String href, [String? title]) =>
    '''
<d:response>
  <d:href>$href</d:href>
  <d:propstat><d:prop>
    <d:displayname>${title ?? href.split('/').last}</d:displayname>
    <d:resourcetype/>
    <d:getcontentlength>123</d:getcontentlength>
    <d:getlastmodified>Tue, 06 Jan 2026 00:00:00 GMT</d:getlastmodified>
  </d:prop></d:propstat>
</d:response>''';

http.Response _xml(String entries, {int status = 207}) => http.Response.bytes(
  utf8.encode('<d:multistatus xmlns:d="DAV:">$entries</d:multistatus>'),
  status,
  headers: <String, String>{'content-type': 'application/xml; charset=utf-8'},
);

String _basic(String username, String password) =>
    'Basic ${base64Encode(utf8.encode('$username:$password'))}';

Future<void> _fillForm(WidgetTester tester) async {
  await tester.enterText(find.byType(TextField).at(0), '客厅 NAS');
  await tester.enterText(
    find.byType(TextField).at(1),
    'https://nas.example/dav',
  );
  await tester.enterText(find.byType(TextField).at(2), 'reader');
  await tester.enterText(find.byType(TextField).at(3), 'never-log-this');
  await tester.enterText(find.byType(TextField).at(4), '/Audio/Books');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('StorageAccountStore', () {
    test('JSON 持久化支持新增、修改、启停和删除', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final StorageAccountStore store = StorageAccountStore(prefs);
      final StorageAccount original = _account(
        'nas',
        name: '主 NAS',
        rootPath: '/Audio',
      );
      expect(await store.save(original), isNull);

      final StorageAccountStore reloaded = StorageAccountStore(prefs);
      expect(reloaded.accounts, hasLength(1));
      expect(reloaded.accounts.single.name, '主 NAS');
      expect(reloaded.accounts.single.password, 'nas-password');
      expect(reloaded.accounts.single.rootPath, '/Audio');
      expect(reloaded.accounts.single.updatedAt, original.updatedAt);

      await reloaded.save(original.copyWith(name: '备用 NAS'));
      await reloaded.setEnabled('nas', false);
      final StorageAccountStore updated = StorageAccountStore(prefs);
      expect(updated.accounts.single.name, '备用 NAS');
      expect(updated.accounts.single.enabled, isFalse);

      final String raw = prefs.getString(StorageAccountStore.storageKey)!;
      final Object? decoded = jsonDecode(raw);
      expect(decoded, isA<List<dynamic>>());
      await updated.delete('nas');
      expect(StorageAccountStore(prefs).accounts, isEmpty);
    });
  });

  group('MultiWebDavSource', () {
    test('账号隔离书籍 ID、客户端、分类和播放认证', () async {
      final StorageAccount first = _account(
        'a',
        name: 'NAS A',
        url: 'https://one.example/dav',
        username: 'alice',
        password: 'secret-a',
      );
      final StorageAccount second = _account(
        'b',
        name: 'NAS B',
        url: 'https://two.example/dav',
        username: 'bob',
        password: 'secret-b',
      );
      final StorageAccountStore store = StorageAccountStore();
      await store.save(first);
      await store.save(second);
      final Set<AppHttpClient> clients = <AppHttpClient>{};
      final Map<String, List<http.Request>> requests =
          <String, List<http.Request>>{
            'a': <http.Request>[],
            'b': <http.Request>[],
          };
      final MultiWebDavSource source = MultiWebDavSource(
        store: store,
        httpClientFactory: (StorageAccount account) {
          final AppHttpClient client = AppHttpClient(
            client: MockClient((http.Request request) async {
              requests[account.id]!.add(request);
              expect(
                request.headers['authorization'],
                _basic(account.username, account.password),
              );
              return _xml(_file('/dav/shared/01.mp3', '第一集'));
            }),
          );
          clients.add(client);
          return client;
        },
      );
      addTearDown(source.close);

      final List<Book> books = await source.catalog();
      expect(books, hasLength(2));
      expect(clients, hasLength(2));
      final Book bookA = books.singleWhere(
        (Book book) => book.extra['accountId'] == 'a',
      );
      final Book bookB = books.singleWhere(
        (Book book) => book.extra['accountId'] == 'b',
      );
      expect(bookA.id, isNot(bookB.id));
      expect(bookA.id, startsWith('multi_webdav:a:'));
      expect(bookB.id, startsWith('multi_webdav:b:'));
      expect(bookA.title, contains('NAS A'));
      expect(bookB.title, contains('NAS B'));
      expect(source.categories, containsAll(<String>['NAS A', 'NAS B']));

      final Playable playableA = await source.resolve(
        bookA,
        bookA.chapters.single,
      );
      final Playable playableB = await source.resolve(
        bookB,
        bookB.chapters.single,
      );
      expect(playableA.headers['Authorization'], _basic('alice', 'secret-a'));
      expect(playableB.headers['Authorization'], _basic('bob', 'secret-b'));
      expect(requests['a']!.single.url.host, 'one.example');
      expect(requests['b']!.single.url.host, 'two.example');

      expect(await source.catalog(category: 'a'), hasLength(1));
      expect(
        (await source.catalog(category: 'NAS B')).single.category,
        'NAS B',
      );
      await store.setEnabled('b', false);
      expect(await source.catalog(), hasLength(1));
      expect(source.categories, isNot(contains('NAS B')));
    });

    test('指定根目录用于连接测试和目录加载', () async {
      final StorageAccount account = _account(
        'root',
        url: 'https://nas.example/dav',
        rootPath: '/Library/Audio',
      );
      final StorageAccountStore store = StorageAccountStore();
      await store.save(account);
      final List<http.Request> requests = <http.Request>[];
      final MultiWebDavSource source = MultiWebDavSource(
        store: store,
        httpClientFactory: (StorageAccount account) => AppHttpClient(
          client: MockClient((http.Request request) async {
            requests.add(request);
            return _xml(
              _directory('/dav/Library/Audio/') +
                  _file('/dav/Library/Audio/Album/01.mp3'),
            );
          }),
        ),
      );
      addTearDown(source.close);

      await source.testConnection(account);
      final List<Book> books = await source.catalog();
      expect(books.single.rawId, 'root:Album');
      expect(requests, hasLength(2));
      expect(requests[0].headers['depth'], '0');
      expect(requests[1].headers['depth'], 'infinity');
      for (final http.Request request in requests) {
        expect(request.method, 'PROPFIND');
        expect(
          request.url.toString(),
          'https://nas.example/dav/Library/Audio/',
        );
      }
    });

    test('连接测试只接受成功的 PROPFIND', () async {
      final StorageAccount account = _account('denied');
      final MultiWebDavSource source = MultiWebDavSource(
        store: StorageAccountStore(),
        httpClientFactory: (StorageAccount account) => AppHttpClient(
          client: MockClient(
            (http.Request request) async => http.Response('denied', 401),
          ),
        ),
      );
      addTearDown(source.close);
      expect(source.testConnection(account), throwsException);
    });
  });

  group('WebDAV Depth: 1 回退', () {
    test('递归目录、防止循环，并按真实父文件夹分组', () async {
      final Map<String, int> depthOneCalls = <String, int>{};
      final MockClient client = MockClient((http.Request request) async {
        final String path = request.url.path;
        final String depth = request.headers['depth']!;
        if (depth == 'infinity') return http.Response('unsupported', 403);
        expect(depth, '1');
        depthOneCalls[path] = (depthOneCalls[path] ?? 0) + 1;
        switch (path) {
          case '/dav/':
            return _xml(
              _directory('/dav/') +
                  _file('/dav/root.mp3') +
                  _directory('/dav/Book/'),
            );
          case '/dav/Book/':
            return _xml(
              _directory('/dav/Book/') +
                  _file('/dav/Book/01.mp3') +
                  _directory('/dav/Book/Nested/'),
            );
          case '/dav/Book/Nested/':
            return _xml(
              _directory('/dav/Book/Nested/') +
                  _file('/dav/Book/Nested/02.mp3') +
                  _directory('/dav/'),
            );
          default:
            return http.Response('unexpected $path', 500);
        }
      });
      final WebDavSource source = WebDavSource(
        httpClient: AppHttpClient(client: client),
      )..configure(const SourceContext(webdavUrl: 'https://nas.example/dav'));

      final List<Book> books = await source.catalog();
      expect(books.map((Book book) => book.rawId).toSet(), <String>{
        '.',
        'Book',
        'Book/Nested',
      });
      expect(
        books.singleWhere((Book book) => book.rawId == 'Book').chapters,
        hasLength(1),
      );
      expect(
        books
            .singleWhere((Book book) => book.rawId == 'Book/Nested')
            .chapters
            .single
            .title,
        '02.mp3',
      );
      expect(depthOneCalls['/dav/'], 1);
      expect(depthOneCalls['/dav/Book/'], 1);
      expect(depthOneCalls['/dav/Book/Nested/'], 1);
    });
  });

  group('StorageAccountsPage', () {
    testWidgets('窄屏下测试失败禁止保存，成功后保存并可启停', (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final StorageAccountStore store = StorageAccountStore();
      var shouldSucceed = false;
      final List<StorageAccount> tested = <StorageAccount>[];
      await tester.pumpWidget(
        MaterialApp(
          home: StorageAccountsPage(
            store: store,
            connectionTester: (StorageAccount account) async {
              tested.add(account);
              if (!shouldSucceed) throw StateError('PROPFIND 被拒绝');
            },
          ),
        ),
      );

      await tester.tap(find.text('新增账号'));
      await tester.pumpAndSettle();
      await _fillForm(tester);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(store.accounts, isEmpty);
      expect(find.textContaining('连接失败'), findsOneWidget);

      shouldSucceed = true;
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(store.accounts, hasLength(1));
      expect(tested, hasLength(2));
      expect(store.accounts.single.rootPath, '/Audio/Books');
      expect(store.accounts.single.password, 'never-log-this');
      expect(store.accounts.single.username, 'reader');

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(store.accounts.single.enabled, isFalse);
      expect(tester.takeException(), isNull);
    });
  });
}
