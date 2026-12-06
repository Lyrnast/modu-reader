import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'catalog.dart';
import 'reader_recall_index.dart';
import 'ui_notifiers.dart';

const _bodyFormatMarker = '\u0000WK-BODY-${OfflineCacheStore.bodyFormat}\n';
final _bodyFormatPrefix = RegExp('^\u0000WK-BODY-(\\d+)\n');
List<int> _encodeBody(String text) => utf8.encode('$_bodyFormatMarker$text');
List<int> _encodeMetadata(Map<String, Object?> data) =>
    utf8.encode(jsonEncode(data));
Object? _decodeMetadata(String text) => jsonDecode(text);

typedef CacheEpoch = ({int all, int book});

class OfflineBook {
  OfflineBook({
    required this.novel,
    required this.chapterBytes,
    this.illustrationBytes = const {},
    this.lastTouched,
  }) : chapterIds = Set.unmodifiable(
         novel.chapters.map((chapter) => chapter.id),
       ),
       cachedCount = novel.chapters
           .where((chapter) => chapterBytes.containsKey(chapter.id))
           .length,
       bytes =
           chapterBytes.values.fold(0, (a, b) => a + b) +
           illustrationBytes.values.fold(0, (a, b) => a + b);

  OfflineBook._({
    required this.novel,
    required this.chapterBytes,
    required this.illustrationBytes,
    required this.chapterIds,
    required this.cachedCount,
    required this.bytes,
    required this.lastTouched,
  });
  final Novel novel;
  final Map<int, int> chapterBytes;
  final Map<String, int> illustrationBytes;
  final Set<int> chapterIds;
  final int cachedCount;
  final int bytes;

  /// 这本书最近一次落盘的时间，配额淘汰按它做 LRU。
  /// 扫描时取目录内 `book.json` 与正文文件 mtime 的最大值；写入时就地更新。
  final DateTime? lastTouched;

  OfflineBook _withChapter(int id, int size) => OfflineBook._(
    novel: novel,
    chapterBytes: Map.unmodifiable({...chapterBytes, id: size}),
    illustrationBytes: illustrationBytes,
    chapterIds: chapterIds,
    cachedCount: cachedCount + (chapterBytes.containsKey(id) ? 0 : 1),
    bytes: bytes - (chapterBytes[id] ?? 0) + size,
    lastTouched: DateTime.now(),
  );

  OfflineBook _withIllustration(String url, int size) => OfflineBook._(
    novel: novel,
    chapterBytes: chapterBytes,
    illustrationBytes: Map.unmodifiable({...illustrationBytes, url: size}),
    chapterIds: chapterIds,
    cachedCount: cachedCount,
    bytes: bytes - (illustrationBytes[url] ?? 0) + size,
    lastTouched: DateTime.now(),
  );
}

/// Body files are separate from the small metadata/directory snapshot. Writes
/// and deletion share one queue; generations reject late network completions.
class OfflineCacheStore extends ChangeNotifier {
  OfflineCacheStore(this.directory);
  final Directory directory;

  /// 正文提取规则变更时递增：旧正文仍可离线阅读，联网阅读会重新抓取。
  static const bodyFormat = 4;
  static const maxBodyBytes = 8 * 1024 * 1024;
  static const maxIllustrationBytes = 8 * 1024 * 1024;

  /// 离线缓存总量上限：默认 512 MB，低性能档 256 MB。
  ///
  /// 原来是「只有单项上限、没有总量上限」，缓存多少本都不回收，长期使用会把
  /// 设备撑满。上限只管自动淘汰，不影响用户手动清除缓存。
  static const defaultLimitBytes = 512 * 1024 * 1024;
  static const lowTierLimitBytes = 256 * 1024 * 1024;

  /// 两次配额检查的最小间隔。阅读时每章都全量算一遍总量太浪费。
  static const quotaCheckInterval = Duration(seconds: 30);

  /// 刚写入的书在这么久内一律不淘汰，避免刚缓存完就被自己挤掉。
  /// 实例字段而非常量：单元测试需要把它置零才能构造淘汰场景。
  /// 取舍：窗口内的书即使未受保护也不淘汰，总量可能在窗口期内暂时超过
  /// 上限，配额不是硬顶；[quotaBlocked] 也只在窗口外仍超限且无可淘汰
  /// 对象时才成立。详见 `docs/O4-offline-cache-quota.md` 的实现补充。
  Duration freshWindow = const Duration(hours: 24);

  int _limit = defaultLimitBytes;
  DateTime? _lastQuotaCheck;
  Set<int> Function()? _protectedNovels;
  final Map<int, OfflineBook> _books = {};
  final Map<String, Set<int>> _illustrationOwners = {};
  final Map<int, int> _bookEpochs = {};
  final Map<int, FrameChangeNotifier> _bookChanges = {};
  int _allEpoch = 0;
  Future<void> _writes = Future.value();
  Future<void>? _loading;
  bool _disposed = false;
  bool _loaded = false;
  bool get loaded => _loaded;

  static Future<OfflineCacheStore> forApp() async {
    final support = await getApplicationSupportDirectory();
    return OfflineCacheStore(Directory('${support.path}/wenku8-offline-v1'));
  }

  List<OfflineBook> get books => List.unmodifiable(_books.values);
  OfflineBook? book(int id) => _books[id];
  Listenable bookChanges(int id) =>
      _bookChanges.putIfAbsent(id, FrameChangeNotifier.new);
  int get bytes => _books.values.fold(0, (total, book) => total + book.bytes);

  /// 当前总量上限（字节）。
  int get limit => _limit;

  /// 是否已经超出上限（受保护的书太多时会一直为 true，此时停写新缓存）。
  bool get overQuota => bytes > _limit;

  /// 超出上限、但没有可淘汰对象时的状态，供 UI 提示用户。
  bool get quotaBlocked => overQuota && _evictableBooks().isEmpty;

  /// 受保护、不会被自动淘汰的书：书架收藏 + 有阅读记录的书。
  ///
  /// 由 `main.dart` 在组装时注入；未注入时保护名单为空，只靠 freshWindow 兜底。
  void setProtectedNovels(Set<int> Function()? provider) {
    _protectedNovels = provider;
  }

  /// 调整总量上限（设置页或性能档位切换时调用），并立即收敛一次。
  Future<void> setLimit(int value) {
    final next = value < 0 ? 0 : value;
    if (next == _limit) return Future.value();
    _limit = next;
    _lastQuotaCheck = null;
    return _serialize(_enforceQuota);
  }

  CacheEpoch epochFor(int id) => (all: _allEpoch, book: _bookEpochs[id] ?? 0);
  bool isCurrent(int id, CacheEpoch epoch) => epochFor(id) == epoch;

  Directory _folder(int id) {
    if (id <= 0) throw ArgumentError.value(id, 'novelId');
    return Directory('${directory.path}/b$id');
  }

  File _body(int id, int chapter) {
    if (chapter <= 0) throw ArgumentError.value(chapter, 'chapterId');
    return File('${_folder(id).path}/c$chapter.txt');
  }

  // The digest is a fixed-length filesystem key, not an integrity check. Images
  // live with their book, outside the transport's evictable viewing cache.
  File _illustration(int id, String url) => File(
    '${_folder(id).path}/images/${sha256.convert(utf8.encode(url))}.image',
  );

  Future<Map<String, int>> _scanIllustrations(int id) async {
    final manifest = File('${_folder(id).path}/images.json');
    try {
      if (!await manifest.exists() ||
          await manifest.length() > 4 * 1024 * 1024) {
        return const {};
      }
      final data = jsonDecode(await manifest.readAsString());
      if (data is! Map<String, dynamic> ||
          data['version'] != 1 ||
          data['images'] is! Map<String, dynamic>) {
        return const {};
      }
      final sizes = <String, int>{};
      for (final entry in (data['images'] as Map<String, dynamic>).entries) {
        final size = entry.value;
        if (size is! int || size <= 0 || size > maxIllustrationBytes) continue;
        final file = _illustration(id, entry.key);
        if (await file.exists() && await file.length() == size) {
          sizes[entry.key] = size;
        }
      }
      return Map.unmodifiable(sizes);
    } on FileSystemException {
      return const {};
    } on FormatException {
      return const {};
    }
  }

  Future<bool> hasIllustration(int id, String url) async {
    await load();
    final size = _books[id]?.illustrationBytes[url];
    if (size == null) return false;
    try {
      final file = _illustration(id, url);
      return await file.exists() && await file.length() == size;
    } on FileSystemException {
      return false;
    }
  }

  /// Reader lookups are indexed by URL; reopening a book needs no network call
  /// and does not scan every cached book or decode all its illustrations.
  Future<Uint8List?> readIllustration(String url) async {
    await load();
    for (final id in _illustrationOwners[url]?.toList() ?? const <int>[]) {
      if (!await hasIllustration(id, url)) continue;
      try {
        final bytes = await _illustration(id, url).readAsBytes();
        if (bytes.length == _books[id]?.illustrationBytes[url]) return bytes;
      } on FileSystemException {
        // Another book may also own this image; deletion never causes a miss
        // for its remaining durable copy.
      }
    }
    return null;
  }

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final result = _writes.then((_) => operation());
    _writes = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  void _changed([int? id]) {
    if (_disposed) return;
    if (id == null) {
      for (final observer in _bookChanges.values) {
        observer.notifyListeners();
      }
    } else {
      _bookChanges[id]?.notifyListeners();
    }
    notifyListeners();
  }

  Future<void> load() {
    if (_loading != null) return _loading!;
    final pending = _serialize(_scan);
    _loading = pending;
    return pending.catchError((Object error, StackTrace stack) {
      _loading = null;
      Error.throwWithStackTrace(error, stack);
    });
  }

  Future<void> _scan() async {
    await directory.create(recursive: true);
    final found = <int, OfflineBook>{};
    await for (final entry in directory.list(followLinks: false)) {
      if (entry is! Directory) continue;
      final name = entry.uri.pathSegments.where((part) => part.isNotEmpty).last;
      final match = RegExp(r'^b([1-9][0-9]*)$').firstMatch(name);
      if (match == null) continue;
      final id = int.tryParse(match.group(1)!);
      if (id == null) continue;
      final novel = await readBook(id);
      if (novel == null) continue;
      final sizes = <int, int>{};
      DateTime? touched;
      void observe(DateTime? modified) {
        if (modified == null) return;
        if (touched == null || modified.isAfter(touched!)) touched = modified;
      }

      await for (final body in entry.list(followLinks: false)) {
        if (body is! File) continue;
        final filename = body.uri.pathSegments.last;
        final chapter = RegExp(r'^c([1-9][0-9]*)\.txt$').firstMatch(filename);
        if (chapter == null) continue;
        final cid = int.tryParse(chapter.group(1)!);
        if (cid == null) continue;
        final stat = await body.stat();
        final size = stat.size;
        if (size > 0 && size <= maxBodyBytes) sizes[cid] = size;
        observe(stat.modified);
      }
      // 目录快照本身也参与「最近使用」判断：只存过目录、还没下正文的书也要算。
      final snapshot = File('${entry.path}/book.json');
      if (await snapshot.exists()) observe((await snapshot.stat()).modified);
      found[id] = OfflineBook(
        novel: novel,
        chapterBytes: Map.unmodifiable(sizes),
        illustrationBytes: await _scanIllustrations(id),
        lastTouched: touched,
      );
    }
    _books
      ..clear()
      ..addAll(found);
    _illustrationOwners.clear();
    for (final book in found.values) {
      for (final url in book.illustrationBytes.keys) {
        (_illustrationOwners[url] ??= {}).add(book.novel.id);
      }
    }
    _loaded = true;
    _changed();
    // 启动扫描后收敛一次：否则历史超限的缓存永远不会回到上限以内。
    await _enforceQuota();
  }

  Future<Novel?> readBook(int id) async {
    if (id <= 0) return null;
    final file = File('${_folder(id).path}/book.json');
    try {
      if (!await file.exists() || await file.length() > 4 * 1024 * 1024) {
        return null;
      }
      final source = await file.readAsString();
      final decoded = source.length > 64 * 1024
          ? await compute(_decodeMetadata, source)
          : _decodeMetadata(source);
      if (decoded is! Map<String, dynamic>) return null;
      final data = decoded;
      if (data['version'] != 1) return null;
      if (data['novel'] is! Map<String, dynamic> || data['chapters'] is! List) {
        return null;
      }
      final meta = Novel.fromSnapshot(data['novel'] as Map<String, dynamic>);
      if (meta.id != id) return null;
      final chapters = <NovelChapter>[];
      final ids = <int>{};
      for (final value in data['chapters'] as List) {
        if (value is! Map<String, dynamic>) return null;
        final cid = value['id'];
        final title = value['title'];
        if (cid is! int || cid <= 0 || title is! String || !ids.add(cid)) {
          return null;
        }
        chapters.add(
          NovelChapter(
            title,
            '',
            id: cid,
            isLocked: value['isLocked'] == true,
            volumeId: value['volumeId'] is int ? value['volumeId'] as int : 0,
            volumeTitle: value['volumeTitle'] is String
                ? value['volumeTitle'] as String
                : '',
            sourceUrl: value['sourceUrl'] is String
                ? value['sourceUrl'] as String
                : null,
            sourceNextUrl: value['sourceNextUrl'] is String
                ? value['sourceNextUrl'] as String
                : null,
          ),
        );
      }
      return meta.withChapters(List.unmodifiable(chapters));
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  Future<String?> readChapter(int id, int cid, {int minFormat = 1}) async {
    if (id <= 0 || cid <= 0) return null;
    final file = _body(id, cid);
    try {
      if (!await file.exists()) return null;
      final size = await file.length();
      if (size == 0 || size > maxBodyBytes) return null;
      var text = await file.readAsString();
      // 旧版本用 WK-BODY-2 等标记，升级后仍要能识别并剥离标记，
      // 只是低于当前格式的正文在联网时会要求重新抓取。
      var format = 1;
      final marker = _bodyFormatPrefix.firstMatch(text);
      if (marker != null) {
        format = int.tryParse(marker.group(1)!) ?? 1;
        text = text.substring(marker.end);
      }
      if (format < minFormat) return null;
      return text.trim().isEmpty ? null : text;
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _atomicWrite(File target, List<int> bytes) async {
    await target.parent.create(recursive: true);
    final temporary = File('${target.path}.part');
    try {
      await temporary.writeAsBytes(bytes, flush: true);
      await temporary.rename(target.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }

  Future<bool> saveBook(Novel novel, {required CacheEpoch epoch}) async {
    await load();
    return _serialize(() async {
      if (!isCurrent(novel.id, epoch)) return false;
      final previous = _books[novel.id];
      // A metadata-only response must not erase an already usable directory.
      final stored = novel.chapters.isEmpty && previous != null
          ? novel.withChapters(previous.novel.chapters)
          : novel;
      final ids = <int>{};
      if (stored.chapters.any((c) => c.id <= 0 || !ids.add(c.id))) {
        throw const FormatException('目录缺少唯一的稳定章节标识');
      }
      final document = <String, Object?>{
        'version': 1,
        'novel': stored.toSnapshot(),
        'chapters': [
          for (final chapter in stored.chapters)
            {
              'id': chapter.id,
              'title': chapter.title,
              if (chapter.isLocked) 'isLocked': true,
              if (chapter.volumeId != 0) 'volumeId': chapter.volumeId,
              if (chapter.volumeTitle.isNotEmpty)
                'volumeTitle': chapter.volumeTitle,
              if (chapter.sourceUrl != null) 'sourceUrl': chapter.sourceUrl,
              if (chapter.sourceNextUrl != null)
                'sourceNextUrl': chapter.sourceNextUrl,
            },
        ],
      };
      final encoded = stored.chapters.length > 300
          ? await compute(_encodeMetadata, document)
          : _encodeMetadata(document);
      if (encoded.length > 4 * 1024 * 1024) {
        throw const FormatException('目录超过本地缓存大小限制');
      }
      await _atomicWrite(File('${_folder(novel.id).path}/book.json'), encoded);
      _books[novel.id] = OfflineBook(
        novel: stored,
        chapterBytes: previous?.chapterBytes ?? const {},
        illustrationBytes: previous?.illustrationBytes ?? const {},
      );
      _changed(novel.id);
      return true;
    });
  }

  Future<bool> saveChapter(
    int id,
    int cid,
    String text, {
    required CacheEpoch epoch,
  }) async {
    if (text.trim().isEmpty) throw const FormatException('章节正文为空');
    final encoded = text.length > 20 * 1024
        ? await compute(_encodeBody, text)
        : _encodeBody(text);
    if (encoded.length > maxBodyBytes) {
      throw const FormatException('章节超过本地缓存大小限制');
    }
    await load();
    return _serialize(() async {
      if (!isCurrent(id, epoch)) return false;
      final previous = _books[id];
      // No orphan body: the saved directory is required for offline navigation.
      if (previous == null || !previous.chapterIds.contains(cid)) {
        return false;
      }
      // 写入前预检（O4 方案 §四）：已超限且无可淘汰对象时拒绝本次写入，
      // 否则只剩 quotaBlocked 一个标志位，缓存仍会越过上限继续增长。
      if (quotaBlocked) return false;
      await _atomicWrite(_body(id, cid), encoded);
      _books[id] = previous._withChapter(cid, encoded.length);
      _changed(id);
      // 回溯索引挂在这里而不是调用方：正文入缓存只有这一个入口，
      // 正常阅读、批量预下载、人工编辑三条路径都要建索引。
      unawaited(RecallIndex.forCache(directory).updateChapter(id, cid, text));
      await _enforceQuotaThrottled();
      return true;
    });
  }

  Future<bool> saveIllustration(
    int id,
    String url,
    Uint8List bytes, {
    required CacheEpoch epoch,
  }) async {
    if (bytes.isEmpty || bytes.length > maxIllustrationBytes) {
      throw const FormatException('插图超过本地缓存大小限制');
    }
    await load();
    return _serialize(() async {
      if (!isCurrent(id, epoch)) return false;
      final previous = _books[id];
      if (previous == null) return false;
      // 同 saveChapter：超限且无可淘汰对象时停写（O4 方案 §四）。
      if (quotaBlocked) return false;
      final updated = previous._withIllustration(url, bytes.length);
      final manifest = _encodeMetadata({
        'version': 1,
        'images': updated.illustrationBytes,
      });
      if (manifest.length > 4 * 1024 * 1024) {
        throw const FormatException('插图目录超过本地缓存大小限制');
      }
      await _atomicWrite(_illustration(id, url), bytes);
      await _atomicWrite(File('${_folder(id).path}/images.json'), manifest);
      _books[id] = updated;
      (_illustrationOwners[url] ??= {}).add(id);
      _changed(id);
      await _enforceQuotaThrottled();
      return true;
    });
  }

  /// 可被自动淘汰的书，LRU 在前。
  ///
  /// 受保护（书架 / 有阅读记录）的书永不入选；刚写入 [freshWindow] 内的书也不选，
  /// 避免「刚缓存完就被自己挤掉」。没有 lastTouched 的按最旧处理。
  List<OfflineBook> _evictableBooks() {
    final protected = _protectedNovels?.call() ?? const <int>{};
    final cutoff = DateTime.now().subtract(freshWindow);
    final candidates = <OfflineBook>[];
    for (final book in _books.values) {
      if (protected.contains(book.novel.id)) continue;
      final touched = book.lastTouched;
      if (touched != null && touched.isAfter(cutoff)) continue;
      candidates.add(book);
    }
    candidates.sort((a, b) {
      final left = a.lastTouched;
      final right = b.lastTouched;
      if (left == null && right == null) return 0;
      if (left == null) return -1;
      if (right == null) return 1;
      return left.compareTo(right);
    });
    return candidates;
  }

  /// 把总量收敛到 [limit] 以内：整本删除，删到够为止。
  ///
  /// 保护优先于上限 —— 受保护的书再多也不删，宁可不缓存新的，也不动用户
  /// 收藏或正在读的内容。
  Future<void> _enforceQuota() async {
    _lastQuotaCheck = DateTime.now();
    if (bytes <= _limit) return;
    var changed = false;
    for (final book in _evictableBooks()) {
      if (bytes <= _limit) break;
      final id = book.novel.id;
      final folder = _folder(id);
      try {
        if (await folder.exists()) await folder.delete(recursive: true);
      } on FileSystemException {
        continue;
      }
      _books.remove(id);
      _bookEpochs[id] = (_bookEpochs[id] ?? 0) + 1;
      RecallIndex.forCache(directory).forget(id);
      _illustrationOwners.removeWhere((_, owners) {
        owners.remove(id);
        return owners.isEmpty;
      });
      changed = true;
    }
    if (changed) _changed();
  }

  /// 写入路径上的收敛：按 [quotaCheckInterval] 节流。
  Future<void> _enforceQuotaThrottled() async {
    // 纯时间节流：超限时也按 [quotaCheckInterval] 收敛，否则每写一章都要全量
    // 扫描 + 淘汰，阅读时反而更卡。超限最多维持一个间隔，代价可接受。
    final last = _lastQuotaCheck;
    if (last != null &&
        DateTime.now().difference(last) < quotaCheckInterval) {
      return;
    }
    await _enforceQuota();
  }

  Future<void> removeBook(int id) {
    // Invalidate immediately, even when a write is already queued.
    _bookEpochs[id] = (_bookEpochs[id] ?? 0) + 1;
    return _serialize(() async {
      final folder = _folder(id);
      if (await folder.exists()) await folder.delete(recursive: true);
      _books.remove(id);
      _illustrationOwners.removeWhere((_, owners) {
        owners.remove(id);
        return owners.isEmpty;
      });
      _changed(id);
    });
  }

  /// 批量清除缓存：一次串行任务、一次全局通知，逐本失效各自的缓存 epoch。
  Future<void> removeBooks(Iterable<int> ids) {
    final targets = ids.toSet();
    if (targets.isEmpty) return Future.value();
    for (final id in targets) {
      _bookEpochs[id] = (_bookEpochs[id] ?? 0) + 1;
    }
    return _serialize(() async {
      for (final id in targets) {
        final folder = _folder(id);
        if (await folder.exists()) await folder.delete(recursive: true);
        _books.remove(id);
        _illustrationOwners.removeWhere((_, owners) {
          owners.remove(id);
          return owners.isEmpty;
        });
      }
      _changed();
    });
  }

  Future<void> clear() {
    _allEpoch++;
    return _serialize(() async {
      if (await directory.exists()) await directory.delete(recursive: true);
      await directory.create(recursive: true);
      _books.clear();
      _illustrationOwners.clear();
      _changed();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    for (final observer in _bookChanges.values) {
      observer.dispose();
    }
    super.dispose();
  }
}

String formatCacheBytes(int bytes) => bytes >= 1024 * 1024 * 1024
    ? '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB'
    : bytes >= 1024 * 1024
    ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB'
    : '${(bytes / 1024).ceil()} KB';
