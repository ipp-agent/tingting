import '../models.dart';
import '../services/http_client.dart';
import '../services/storage_account_store.dart';
import 'source.dart';
import 'webdav_source.dart';

typedef WebDavHttpClientFactory = AppHttpClient Function(
  StorageAccount account,
);

/// 将多个互相隔离的 WebDAV 账号聚合为一个内容源。
class MultiWebDavSource extends ContentSource {
  MultiWebDavSource({
    required this.store,
    WebDavHttpClientFactory? httpClientFactory,
  }) : _httpClientFactory = httpClientFactory ?? _defaultClientFactory;

  final StorageAccountStore store;
  final WebDavHttpClientFactory _httpClientFactory;
  final Map<String, _AccountRuntime> _runtimes = <String, _AccountRuntime>{};
  SourceContext _context = const SourceContext();

  static AppHttpClient _defaultClientFactory(StorageAccount account) =>
      AppHttpClient();

  @override
  String get id => 'multi_webdav';

  @override
  String get name => '多账号 WebDAV';

  @override
  String get group => '本地与网盘';

  @override
  bool get isPersonalResource => true;

  @override
  String get description => '汇总多个 WebDAV 账号，每个目录作为一本书。';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  /// 分类值使用账号名；catalog 同时接受账号 id 和 account:id，便于稳定筛选。
  @override
  List<String> get categories {
    final Set<String> values = <String>{};
    for (final StorageAccount account in store.accounts) {
      if (account.enabled) values.add(account.name);
    }
    return List<String>.unmodifiable(values);
  }

  @override
  void configure(SourceContext context) {
    _context = context;
  }

  SourceContext _accountContext(StorageAccount account, Uri rootUri) {
    // 每个 runtime 都拿到新的 SourceContext，避免 URL / 凭据串号。
    return _context.copyWith(
      webdavUrl: rootUri.toString(),
      webdavUser: account.username,
      webdavPassword: account.password,
    );
  }

  _AccountRuntime _runtimeFor(StorageAccount account) {
    final _AccountRuntime? old = _runtimes[account.id];
    if (old != null && old.hasConfigurationOf(account)) return old;
    old?.client.close();
    final AppHttpClient client = _httpClientFactory(account);
    final Uri rootUri = WebDavPath.resolveRoot(
      Uri.parse(account.url.trim()),
      account.rootPath,
    );
    final WebDavSource source = WebDavSource(httpClient: client)
      ..configure(_accountContext(account, rootUri));
    final _AccountRuntime runtime = _AccountRuntime(
      account: account,
      client: client,
      source: source,
    );
    _runtimes[account.id] = runtime;
    return runtime;
  }

  List<StorageAccount> _accountsForCategory(String category) {
    final String filter = category.trim();
    return store.accounts.where((StorageAccount account) {
      if (!account.enabled) return false;
      return filter.isEmpty ||
          filter == account.id ||
          filter == account.name ||
          filter == 'account:${account.id}';
    }).toList();
  }

  Future<List<Book>> _load(String category) async {
    final List<StorageAccount> accounts = _accountsForCategory(category);
    final List<List<Book>> byAccount = await Future.wait<List<Book>>(
      accounts.map(_loadAccount),
    );
    return byAccount.expand((List<Book> books) => books).toList();
  }

  Future<List<Book>> _loadAccount(StorageAccount account) async {
    final _AccountRuntime runtime = _runtimeFor(account);
    final List<Book> books = await runtime.source.catalog();
    return books.map((Book book) {
      return Book.create(
        sourceId: id,
        rawId: '${account.id}:${book.rawId}',
        title: '[${account.name}] ${book.title}',
        author: account.name,
        coverUrl: book.coverUrl,
        description: book.description,
        sourceUrl: book.sourceUrl,
        category: account.name,
        chapters: book.chapters,
        extra: <String, dynamic>{...book.extra, 'accountId': account.id},
      );
    }).toList();
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) =>
      _load(category);

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String query = keyword.trim().toLowerCase();
    final List<Book> books = await _load('');
    if (query.isEmpty) return books;
    return books
        .where(
          (Book book) =>
              book.title.toLowerCase().contains(query) ||
              book.author.toLowerCase().contains(query) ||
              book.chapters.any(
                (Chapter chapter) =>
                    chapter.title.toLowerCase().contains(query),
              ),
        )
        .toList();
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    String? accountId = book.extra['accountId'] as String?;
    if (accountId == null) {
      for (final StorageAccount account in store.accounts) {
        if (book.rawId.startsWith('${account.id}:')) {
          accountId = account.id;
          break;
        }
      }
    }
    final StorageAccount? account = accountId == null
        ? null
        : store.byId(accountId);
    if (account == null) throw StateError('找不到章节所属的 WebDAV 账号');
    return _runtimeFor(account).source.resolve(book, chapter);
  }

  /// 用独立的临时客户端测试未保存配置，避免命中旧账号的缓存客户端。
  Future<void> testConnection(StorageAccount account) async {
    final String? validation = account.validate();
    if (validation != null) throw ArgumentError(validation);
    final AppHttpClient client = _httpClientFactory(account);
    final Uri rootUri = WebDavPath.resolveRoot(
      Uri.parse(account.url.trim()),
      account.rootPath,
    );
    final WebDavSource source = WebDavSource(httpClient: client)
      ..configure(_accountContext(account, rootUri));
    try {
      await source.testConnection();
    } finally {
      client.close();
    }
  }

  /// 释放所有账号连接池；由上层集成在源不再使用时调用。
  void close() {
    for (final _AccountRuntime runtime in _runtimes.values) {
      runtime.client.close();
    }
    _runtimes.clear();
  }
}

class _AccountRuntime {
  const _AccountRuntime({
    required this.account,
    required this.client,
    required this.source,
  });

  final StorageAccount account;
  final AppHttpClient client;
  final WebDavSource source;

  bool hasConfigurationOf(StorageAccount other) =>
      account.id == other.id &&
      account.name == other.name &&
      account.url == other.url &&
      account.username == other.username &&
      account.password == other.password &&
      account.rootPath == other.rootPath;
}
