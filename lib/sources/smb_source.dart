// just_audio 将任务要求的流式接口标为 experimental，统一在此封装其版本边界。
// ignore_for_file: experimental_member_use

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:just_audio/just_audio.dart';
import 'package:smb_connect/smb_connect.dart';

import '../models.dart';
import '../services/smb_account_store.dart';
import '../services/text_utils.dart';
import 'source.dart';

/// 与 smb_connect 的具体对象解耦的目录条目，测试无需构造 SMB 协议对象。
class SmbEntry {
  const SmbEntry({
    required this.name,
    required this.path,
    required this.isDirectory,
    this.size = 0,
    this.lastModified = 0,
  });

  final String name;
  final String path;
  final bool isDirectory;
  final int size;
  final int lastModified;
}

/// SMB 操作边界。所有浏览和播放操作都可由纯内存 fake 实现。
abstract interface class SmbAdapter {
  Future<List<SmbEntry>> listShares();

  Future<List<SmbEntry>> listFiles(String path);

  /// 必须返回真实随机访问文件；实现不得先下载整个文件到内存或磁盘。
  Future<RandomAccessFile> open(String path);

  Future<void> close();
}

typedef SmbAdapterFactory = Future<SmbAdapter> Function(SmbAccount account);

/// 仅处理 SMB 共享内的绝对路径，避免目录枚举或章节数据越出账号根目录。
class SmbPath {
  const SmbPath._();

  static String normalize(String path) {
    final List<String> segments = <String>[];
    for (final String segment in path.replaceAll('\\', '/').split('/')) {
      if (segment.isEmpty) continue;
      if (segment == '.' || segment == '..' || segment.contains('\u0000')) {
        throw ArgumentError.value(path, 'path', 'SMB 路径包含非法片段');
      }
      segments.add(segment);
    }
    return '/${segments.join('/')}';
  }

  static String root(SmbAccount account) {
    final String? error = account.validate();
    if (error != null) throw ArgumentError(error);
    return normalize('/${account.share.trim()}/${account.normalizedRootPath}');
  }

  static String child(String directory, String name) {
    if (name.isEmpty ||
        name == '.' ||
        name == '..' ||
        name.contains(RegExp(r'[/\\]')) ||
        name.contains('\u0000')) {
      throw ArgumentError.value(name, 'name', 'SMB 条目名无效');
    }
    return normalize('${normalize(directory)}/$name');
  }

  /// 返回 path 相对 root 的路径；path 不在 root 内时为 null。
  static String? relative(String root, String path) {
    final String normalizedRoot = normalize(root);
    final String normalizedPath = normalize(path);
    if (normalizedPath == normalizedRoot) return '';
    final String prefix = normalizedRoot == '/' ? '/' : '$normalizedRoot/';
    if (!normalizedPath.startsWith(prefix)) return null;
    return normalizedPath.substring(prefix.length);
  }

  static String displayName(String path, String fallback) {
    final String normalized = normalize(path);
    if (normalized == '/') return fallback;
    return normalized.split('/').last;
  }
}

/// just_audio 的 SMB 随机访问流。每次 range 请求只读取请求范围并关闭对应句柄。
class SmbAudioSource extends StreamAudioSource {
  SmbAudioSource({
    required this.adapter,
    required this.path,
    this.chunkSize = 64 * 1024,
    String? contentType,
    super.tag,
  }) : assert(chunkSize > 0),
       contentType = contentType ?? smbAudioMimeType(path);

  final SmbAdapter adapter;
  final String path;
  final int chunkSize;
  final String contentType;

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    final int requestedStart = start ?? 0;
    if (requestedStart < 0 || (end != null && end < requestedStart)) {
      throw RangeError('无效的 SMB 字节范围：$requestedStart-${end ?? ''}');
    }

    final RandomAccessFile file = await adapter.open(path);
    try {
      final int sourceLength = await file.length();
      if (sourceLength < 0 || requestedStart > sourceLength) {
        throw RangeError.range(
          requestedStart,
          0,
          math.max(0, sourceLength),
          'start',
          'SMB range 起点超出文件长度',
        );
      }
      final int requestedEnd = math.min(end ?? sourceLength, sourceLength);
      final Stream<Uint8List> stream = _readRange(
        file,
        requestedStart,
        requestedEnd,
      );
      return StreamAudioResponse(
        rangeRequestsSupported: true,
        sourceLength: sourceLength,
        contentLength: requestedEnd - requestedStart,
        offset: requestedStart,
        contentType: contentType,
        stream: stream,
      );
    } catch (_) {
      // 响应尚未交给播放器时，这里拥有句柄并负责释放。
      try {
        await file.close();
      } catch (_) {
        // 保留原始的打开或 range 校验错误。
      }
      rethrow;
    }
  }

  Stream<Uint8List> _readRange(
    RandomAccessFile file,
    int start,
    int end,
  ) async* {
    try {
      await file.setPosition(start);
      var position = start;
      while (position < end) {
        final int count = math.min(chunkSize, end - position);
        final Uint8List buffer = Uint8List(count);
        final int read = await file.readInto(buffer, 0, count);
        if (read <= 0 || read > count) {
          throw StateError('SMB 文件在 range 完成前提前结束或返回了非法长度');
        }
        position += read;
        yield read == count ? buffer : Uint8List.sublistView(buffer, 0, read);
      }
    } finally {
      // 正常读完、读取失败以及订阅取消都会执行，连接由 SmbSource 统一缓存。
      await file.close();
    }
  }
}

String smbAudioMimeType(String path) {
  final String extension = path.contains('.')
      ? path.split('.').last.toLowerCase()
      : '';
  return switch (extension) {
    'mp3' => 'audio/mpeg',
    'm4a' || 'mp4' => 'audio/mp4',
    'aac' => 'audio/aac',
    'wma' => 'audio/x-ms-wma',
    'ogg' || 'oga' || 'opus' => 'audio/ogg',
    'flac' => 'audio/flac',
    'wav' => 'audio/wav',
    _ => 'application/octet-stream',
  };
}

/// 将多个 SMB 账号聚合为一个内容源，每个直接包含音频的文件夹是一本书。
class SmbSource extends ContentSource implements StreamingContentSource {
  SmbSource({
    required this.store,
    SmbAdapterFactory? adapterFactory,
    this.maxDepth = 8,
    this.maxEntries = 2000,
    this.maxDirectories = 500,
  }) : _adapterFactory = adapterFactory ?? _connectRealAdapter,
       assert(maxDepth >= 0),
       assert(maxEntries > 0),
       assert(maxDirectories > 0) {
    store.addListener(_onAccountsChanged);
  }

  final SmbAccountStore store;
  final SmbAdapterFactory _adapterFactory;
  final int maxDepth;
  final int maxEntries;
  final int maxDirectories;
  final Map<String, _SmbRuntime> _runtimes = <String, _SmbRuntime>{};
  bool _disposed = false;

  static const Set<String> audioExtensions = <String>{
    'mp3',
    'm4a',
    'aac',
    'wma',
    'ogg',
    'oga',
    'flac',
    'opus',
    'wav',
    'mp4',
  };

  @override
  String get id => 'smb';

  @override
  String get name => 'SMB / Samba';

  @override
  String get description => '读取 SMB 共享中的音频，每个文件夹作为一本书。';

  @override
  String get group => '本地与网盘';

  @override
  bool get isPersonalResource => true;

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories {
    final Set<String> names = <String>{};
    for (final SmbAccount account in store.accounts) {
      if (account.enabled) names.add(account.name);
    }
    return List<String>.unmodifiable(names);
  }

  void _onAccountsChanged() {
    if (_disposed) return;
    for (final MapEntry<String, _SmbRuntime> entry
        in _runtimes.entries.toList()) {
      final SmbAccount? current = store.byId(entry.key);
      if (current == null ||
          !current.enabled ||
          !entry.value.hasConfigurationOf(current)) {
        _runtimes.remove(entry.key);
        unawaited(entry.value.close());
      }
    }
  }

  _SmbRuntime _runtimeFor(SmbAccount account) {
    if (_disposed) throw StateError('SMB 数据源已释放');
    final _SmbRuntime? old = _runtimes[account.id];
    if (old != null && old.hasConfigurationOf(account)) return old;
    if (old != null) {
      _runtimes.remove(account.id);
      unawaited(old.close());
    }
    final _SmbRuntime runtime = _SmbRuntime(account, _adapterFactory);
    _runtimes[account.id] = runtime;
    return runtime;
  }

  List<SmbAccount> _accountsForCategory(String category) {
    final String filter = category.trim();
    return store.accounts.where((SmbAccount account) {
      if (!account.enabled) return false;
      return filter.isEmpty ||
          filter == account.id ||
          filter == account.name ||
          filter == 'account:${account.id}';
    }).toList();
  }

  Future<List<Book>> _load(String category) async {
    final List<List<Book>> byAccount = await Future.wait<List<Book>>(
      _accountsForCategory(category).map(_loadAccount),
    );
    final List<Book> books = byAccount
        .expand((List<Book> items) => items)
        .toList();
    books.sort((Book a, Book b) {
      final int accountOrder = TextUtils.naturalCompare(a.author, b.author);
      return accountOrder != 0
          ? accountOrder
          : TextUtils.naturalCompare(a.title, b.title);
    });
    return books;
  }

  Future<List<Book>> _loadAccount(SmbAccount account) async {
    final SmbAdapter adapter = await _runtimeFor(account).adapter();
    final String rootPath = SmbPath.root(account);
    final List<_PendingDirectory> pending = <_PendingDirectory>[
      _PendingDirectory(rootPath, '', 0),
    ];
    final Set<String> visited = <String>{rootPath.toLowerCase()};
    final List<Book> books = <Book>[];
    var pendingIndex = 0;
    var entryCount = 0;
    var directoryCount = 1;

    while (pendingIndex < pending.length && entryCount < maxEntries) {
      final _PendingDirectory current = pending[pendingIndex++];
      final List<SmbEntry> entries = await adapter.listFiles(current.path);
      entries.sort(
        (SmbEntry a, SmbEntry b) => TextUtils.naturalCompare(a.name, b.name),
      );
      final List<Chapter> chapters = <Chapter>[];

      for (final SmbEntry entry in entries) {
        if (entryCount >= maxEntries) break;
        final String childPath;
        try {
          childPath = SmbPath.child(current.path, entry.name);
        } on ArgumentError {
          continue;
        }
        if (!visited.add(childPath.toLowerCase())) continue;
        entryCount++;
        if (entry.isDirectory) {
          if (current.depth < maxDepth && directoryCount < maxDirectories) {
            final String relative = SmbPath.relative(rootPath, childPath) ?? '';
            pending.add(
              _PendingDirectory(childPath, relative, current.depth + 1),
            );
            directoryCount++;
          }
          continue;
        }
        final int dot = entry.name.lastIndexOf('.');
        if (dot < 0 ||
            !audioExtensions.contains(
              entry.name.substring(dot + 1).toLowerCase(),
            )) {
          continue;
        }
        chapters.add(
          Chapter(
            id: '${account.id}:$childPath',
            title: entry.name,
            extra: <String, dynamic>{
              'accountId': account.id,
              'path': childPath,
              'size': entry.size,
              'modified': entry.lastModified,
            },
          ),
        );
      }

      if (chapters.isNotEmpty) {
        chapters.sort(
          (Chapter a, Chapter b) => TextUtils.naturalCompare(a.title, b.title),
        );
        final String rawFolder = current.relativePath.isEmpty
            ? '.'
            : current.relativePath;
        books.add(
          Book.create(
            sourceId: id,
            rawId: '${account.id}:$rawFolder',
            title: current.relativePath.isEmpty
                ? account.name
                : SmbPath.displayName(current.path, account.name),
            author: account.name,
            sourceUrl: current.path,
            category: account.name,
            chapters: chapters,
            extra: <String, dynamic>{
              'accountId': account.id,
              'share': account.share,
              'path': current.path,
            },
          ),
        );
      }
    }
    return books;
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

  /// 为未保存配置枚举共享，使用临时连接，避免命中旧凭据的缓存。
  Future<List<String>> listShares(SmbAccount account) async {
    final String? validation = account.validate(requireShare: false);
    if (validation != null) throw ArgumentError(validation);
    final SmbAdapter adapter = await _adapterFactory(account);
    try {
      final List<SmbEntry> shares = await adapter.listShares();
      final Map<String, String> unique = <String, String>{};
      for (final SmbEntry share in shares) {
        final String name = share.name.trim();
        if (name.isEmpty || name.toUpperCase() == 'IPC\$') continue;
        unique[name.toLowerCase()] = name;
      }
      final List<String> result = unique.values.toList()
        ..sort(TextUtils.naturalCompare);
      return List<String>.unmodifiable(result);
    } catch (error) {
      throw Exception(account.redact(error.toString()));
    } finally {
      await adapter.close();
    }
  }

  /// 保存前测试当前共享和根目录；连接和目录枚举都成功才返回。
  Future<void> testConnection(SmbAccount account) async {
    final String? validation = account.validate();
    if (validation != null) throw ArgumentError(validation);
    final SmbAdapter adapter = await _adapterFactory(account);
    try {
      await adapter.listFiles(SmbPath.root(account));
    } catch (error) {
      throw Exception(account.redact(error.toString()));
    } finally {
      await adapter.close();
    }
  }

  SmbAccount _accountFor(Book book, Chapter chapter) {
    String? accountId =
        chapter.extra['accountId'] as String? ??
        book.extra['accountId'] as String?;
    if (accountId == null) {
      for (final SmbAccount account in store.accounts) {
        if (book.rawId.startsWith('${account.id}:')) {
          accountId = account.id;
          break;
        }
      }
    }
    final SmbAccount? account = accountId == null
        ? null
        : store.byId(accountId);
    if (account == null || !account.enabled) {
      throw StateError('找不到已启用的 SMB 章节账号');
    }
    return account;
  }

  /// 创建可交给 AudioPlayer.setAudioSource 的真实 SMB 流式音源。
  @override
  Future<SmbAudioSource> createAudioSource(
    Book book,
    Chapter chapter, {
    Object? tag,
  }) async {
    final SmbAccount account = _accountFor(book, chapter);
    final String path = chapter.extra['path'] as String? ?? '';
    if (path.isEmpty || SmbPath.relative(SmbPath.root(account), path) == null) {
      throw StateError('SMB 章节路径无效或越出账号根目录');
    }
    final SmbAdapter adapter = await _runtimeFor(account).adapter();
    return SmbAudioSource(adapter: adapter, path: path, tag: tag);
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final SmbAccount account = _accountFor(book, chapter);
    final String path = chapter.extra['path'] as String? ?? '';
    if (path.isEmpty || SmbPath.relative(SmbPath.root(account), path) == null) {
      throw StateError('SMB 章节路径无效或越出账号根目录');
    }
    return Playable(
      kind: PlayableKind.stream,
      url: 'smb://${account.host}$path',
      mimeType: smbAudioMimeType(path),
    );
  }

  /// 释放所有账号的缓存连接。正在读取的 range 仍各自负责关闭文件句柄。
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    store.removeListener(_onAccountsChanged);
    final List<_SmbRuntime> runtimes = _runtimes.values.toList();
    _runtimes.clear();
    await Future.wait<void>(
      runtimes.map((_SmbRuntime runtime) => runtime.close()),
    );
  }
}

class _PendingDirectory {
  const _PendingDirectory(this.path, this.relativePath, this.depth);

  final String path;
  final String relativePath;
  final int depth;
}

class _SmbRuntime {
  _SmbRuntime(this.account, this.factory);

  final SmbAccount account;
  final SmbAdapterFactory factory;
  Future<SmbAdapter>? _adapterFuture;
  Future<void>? _closeFuture;
  bool _closed = false;

  bool hasConfigurationOf(SmbAccount other) =>
      account.id == other.id &&
      account.name == other.name &&
      account.host == other.host &&
      account.domain == other.domain &&
      account.username == other.username &&
      account.password == other.password &&
      account.share == other.share &&
      account.rootPath == other.rootPath &&
      account.enabled == other.enabled;

  Future<SmbAdapter> adapter() async {
    if (_closed) throw StateError('SMB 连接已释放');
    final Future<SmbAdapter> future = _adapterFuture ??= factory(account);
    try {
      final SmbAdapter adapter = await future;
      if (_closed) {
        await adapter.close();
        throw StateError('SMB 连接已释放');
      }
      return adapter;
    } catch (_) {
      if (identical(_adapterFuture, future)) _adapterFuture = null;
      rethrow;
    }
  }

  Future<void> close() {
    return _closeFuture ??= _close();
  }

  Future<void> _close() async {
    _closed = true;
    final Future<SmbAdapter>? future = _adapterFuture;
    if (future == null) return;
    try {
      final SmbAdapter adapter = await future;
      await adapter.close();
    } catch (_) {
      // 连接建立失败或已断开时没有可继续释放的资源。
    }
  }
}

Future<SmbAdapter> _connectRealAdapter(SmbAccount account) async {
  final SmbConnect connection = await SmbConnect.connectAuth(
    host: account.host.trim(),
    domain: account.domain,
    username: account.username,
    password: account.password,
    // 上游低层错误可能包含协议细节；不在模块中开启凭据调试输出。
    debugPrint: false,
    debugPrintLowLevel: false,
  );
  return _SmbConnectAdapter(connection);
}

class _SmbConnectAdapter implements SmbAdapter {
  _SmbConnectAdapter(this._connection);

  final SmbConnect _connection;
  bool _closed = false;

  SmbEntry _entry(SmbFile file) => SmbEntry(
    name: file.name,
    path: file.path,
    isDirectory: file.isDirectory(),
    size: file.size,
    lastModified: file.lastModified,
  );

  @override
  Future<List<SmbEntry>> listShares() async {
    if (_closed) throw StateError('SMB 连接已关闭');
    final List<SmbFile> files = await _connection.listShares();
    return files.map(_entry).toList();
  }

  @override
  Future<List<SmbEntry>> listFiles(String path) async {
    if (_closed) throw StateError('SMB 连接已关闭');
    final SmbFile folder = await _connection.file(SmbPath.normalize(path));
    if (!folder.isExists) throw FileSystemException('SMB 目录不存在', path);
    if (!folder.isDirectory()) {
      throw FileSystemException('SMB 路径不是目录', path);
    }
    final List<SmbFile> files = await _connection.listFiles(folder);
    return files.map(_entry).toList();
  }

  @override
  Future<RandomAccessFile> open(String path) async {
    if (_closed) throw StateError('SMB 连接已关闭');
    final SmbFile file = await _connection.file(SmbPath.normalize(path));
    if (!file.isExists || file.isDirectory()) {
      throw FileSystemException('SMB 音频不存在或不是文件', path);
    }
    return _connection.open(file, mode: FileMode.read);
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _connection.close();
  }
}
