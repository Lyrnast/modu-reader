library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// 前文回溯的「章节候选」索引（O8 MVP）。
///
/// 只做一件事：**判断某一章有没有可能出现目标词句**，从而让回溯跳过必然零命中
/// 的章节。命中本身仍由 `reader_recall.dart` 里原有的逐段扫描判定 —— 索引只
/// 缩小候选集，不参与命中判定，因此结果与不建索引时逐条一致。
///
/// 实现取舍：
/// - 每章一个 Bloom 过滤器（8192 bit = 1 KB，k = 3），只会有假阳性（多扫几章），
///   不会有假阴性（漏掉本该命中的章节）；
/// - 词元用「CJK 二元组 + 拉丁词」，与分词器无关，短语命中必然包含其全部二元组；
/// - 索引文件放在离线缓存的书目录里（`b<id>/recall.idx`），删书/清缓存/配额
///   淘汰时跟着整目录一起消失，不需要第二套清理逻辑。

class RecallIndex {
  RecallIndex(this.cacheRoot);

  /// 每章过滤器位数与哈希次数。
  static const bitsPerChapter = 8192;
  static const hashCount = 3;
  static const bytesPerChapter = bitsPerChapter ~/ 8;

  static const magic = 'MRIX';
  static const version = 1;

  /// 正文格式变化（`OfflineCacheStore.bodyFormat`）时索引失效，需重建。
  static const bodyFormat = 4;

  static const headerBytes = 12; // magic(4) + version(1) + format(1) + reserved(6)
  static const recordBytes = 8 + bytesPerChapter; // chapterId(4) + flags(4) + bits

  final Directory cacheRoot;
  static final Map<String, RecallIndex> _shared = {};

  static RecallIndex forCache(Directory cacheRoot) => _shared.putIfAbsent(
    cacheRoot.path,
    () => RecallIndex(cacheRoot),
  );

  /// 每本书的内存视图；懒加载，删书后随目录一起失效。
  final Map<int, _BookIndex> _books = {};

  File _file(int bookId) => File('${cacheRoot.path}/b$bookId/recall.idx');

  /// 把一章的正文并入索引。章节被重抓时同章号覆盖写。
  ///
  /// 失败不抛：索引是加速手段，不能因为它让正文缓存失败。
  Future<void> updateChapter(int bookId, int chapterId, String text) async {
    if (bookId <= 0 || chapterId <= 0) return;
    final tokens = recallTokens(text);
    if (tokens.isEmpty) return;
    try {
      final book = await _open(bookId);
      if (book == null) return;
      if (book.add(chapterId, tokens)) await _append(bookId, book, chapterId);
      if (book.needsCompaction) await _rewrite(bookId, book);
    } on FileSystemException {
      // 目录已被删除（清缓存/删书/配额淘汰）时直接放弃。
    }
  }

  /// 返回该书的章节候选：哪些章已建索引、其中哪些可能命中该查询。
  ///
  /// 索引不可用（没有文件、版本不符、查询词元为空）时返回 null，调用方回退
  /// 到全扫。**没建过索引的章节不能当成「不命中」** —— 存量缓存章节本来就没有
  /// 索引，跳过它们会漏结果，所以调用方只用 [RecallCandidates.indexed] 判断
  /// 哪些章可以安全跳过。
  Future<RecallCandidates?> candidates(int bookId, String query) async {
    final tokens = recallTokens(query);
    if (tokens.isEmpty) return null;
    try {
      final book = await _open(bookId);
      if (book == null || book.chapters.isEmpty) return null;
      return RecallCandidates(
        indexed: book.chapters.toSet(),
        matching: book.match(tokens),
      );
    } on FileSystemException {
      return null;
    }
  }

  /// 丢弃某书的内存视图（删书后调用，避免继续往已删除的目录写索引）。
  void forget(int bookId) {
    _books.remove(bookId);
  }

  /// 已建索引的章节数，供设置页/调试显示。
  Future<int> indexedChapters(int bookId) async {
    final book = await _open(bookId);
    return book?.chapters.length ?? 0;
  }

  Future<_BookIndex?> _open(int bookId) async {
    final cached = _books[bookId];
    if (cached != null && cached.valid) return cached;
    final file = _file(bookId);
    if (!await file.exists()) {
      // 没有索引文件：只有该书已经在缓存里（目录存在）才建立新索引。
      final folder = Directory('${cacheRoot.path}/b$bookId');
      if (!await folder.exists()) return null;
      final created = _BookIndex.empty();
      _books[bookId] = created;
      return created;
    }
    try {
      final bytes = await file.readAsBytes();
      final parsed = _BookIndex.parse(bytes);
      if (parsed == null) {
        final created = _BookIndex.empty();
        _books[bookId] = created;
        return created;
      }
      _books[bookId] = parsed;
      return parsed;
    } on FileSystemException {
      return null;
    }
  }

  Future<void> _append(int bookId, _BookIndex book, int chapterId) async {
    final file = _file(bookId);
    await file.parent.create(recursive: true);
    if (!await file.exists() || await file.length() < headerBytes) {
      final header = _BookIndex.header();
      await file.writeAsBytes(header, flush: true);
      book.baseOffset = header.length;
      book.fileLength = header.length;
    }
    final record = book.record(chapterId);
    if (record == null) return;
    final handle = await file.open(mode: FileMode.append);
    try {
      await handle.writeFrom(record);
      book.fileLength += record.length;
      book.offsets[chapterId] = book.fileLength - record.length;
      book.needsCompaction = book.offsets.length * recordBytes * 2 < book.fileLength;
    } finally {
      await handle.close();
    }
  }

  Future<void> _rewrite(int bookId, _BookIndex book) async {
    final buffer = BytesBuilder(copy: false)..add(_BookIndex.header());
    final offsets = <int, int>{};
    for (final chapterId in book.chapters) {
      final record = book.record(chapterId);
      if (record == null) continue;
      offsets[chapterId] = buffer.length;
      buffer.add(record);
      }
    final file = _file(bookId);
    final temporary = File('${file.path}.part');
    await temporary.writeAsBytes(buffer.takeBytes(), flush: true);
    await temporary.rename(file.path);
    book
      ..offsets = offsets
      ..fileLength = await file.length()
      ..needsCompaction = false;
  }
}

/// 一本书的索引内存视图：章号 → 过滤器位图。
class _BookIndex {
  _BookIndex(this.filters);

  factory _BookIndex.empty() => _BookIndex(<int, Uint8List>{});

  /// 解析落盘文件；返回 null 表示文件不可用（版本/格式不符或已截断）。
  static _BookIndex? parse(Uint8List bytes) {
    if (bytes.length < RecentIndexHeader.length) return null;
    final header = RecentIndexHeader.parse(bytes);
    if (header == null) return null;
    final filters = <int, Uint8List>{};
    var offset = RecentIndexHeader.length;
    while (offset + RecallIndex.recordBytes <= bytes.length) {
      final data = ByteData.sublistView(bytes, offset, offset + 8);
      final chapterId = data.getUint32(0);
      final flags = data.getUint32(4);
      if (flags & 1 == 0) {
        offset += RecallIndex.recordBytes;
        continue;
      }
      filters[chapterId] = Uint8List.fromList(
        bytes.sublist(offset + 8, offset + RecallIndex.recordBytes),
      );
      offset += RecallIndex.recordBytes;
    }
    return _BookIndex(filters);
  }

  static Uint8List header() => RecentIndexHeader.build();

  final Map<int, Uint8List> filters;
  Map<int, int> offsets = <int, int>{};
  int baseOffset = 0;
  int fileLength = 0;
  bool needsCompaction = false;

  Iterable<int> get chapters => filters.keys;

  bool get valid => true;

  /// 写入一章的词元过滤器；同章号覆盖。返回是否有变化。
  bool add(int chapterId, Set<int> tokens) {
    final bits = Uint8List(RecallIndex.bytesPerChapter);
    for (final token in tokens) {
      for (var slot = 0; slot < RecallIndex.hashCount; slot++) {
        final bit = _bitOf(token, slot);
        bits[bit >> 3] |= 1 << (bit & 7);
      }
    }
    final previous = filters[chapterId];
    if (previous != null && _same(previous, bits)) return false;
    filters[chapterId] = bits;
    return true;
  }

  Set<int> match(Set<int> tokens) {
    final hits = <int>{};
    for (final entry in filters.entries) {
      final bits = entry.value;
      var ok = true;
      for (final token in tokens) {
        for (var slot = 0; slot < RecallIndex.hashCount; slot++) {
          final bit = _bitOf(token, slot);
          if (bits[bit >> 3] & (1 << (bit & 7)) == 0) {
            ok = false;
            break;
          }
        }
        if (!ok) break;
      }
      if (ok) hits.add(entry.key);
    }
    return hits;
  }

  Uint8List? record(int chapterId) {
    final bits = filters[chapterId];
    if (bits == null) return null;
    final record = Uint8List(RecallIndex.recordBytes);
    final data = ByteData.sublistView(record);
    data.setUint32(0, chapterId);
    data.setUint32(4, 1);
    record.setRange(8, RecallIndex.recordBytes, bits);
    return record;
  }

  static bool _same(Uint8List left, Uint8List right) {
    if (left.length != right.length) return false;
    for (var i = 0; i < left.length; i++) {
      if (left[i] != right[i]) return false;
    }
    return true;
  }

  static int _bitOf(int token, int slot) {
    var hash = 0x811c9dc5 ^ (slot * 0x9e3779b9);
    var value = token;
    while (value != 0) {
      hash ^= value & 0xff;
      hash = (hash * 0x01000193) & 0xffffffff;
      value >>= 8;
    }
    return hash % RecallIndex.bitsPerChapter;
  }
}

/// 索引文件头：magic + 版本 + 正文格式 + 保留位。
class RecentIndexHeader {
  static const length = RecallIndex.headerBytes;

  static Uint8List build() {
    final header = Uint8List(length);
    header.setRange(0, 4, ascii.encode(RecallIndex.magic));
    header[4] = RecallIndex.version;
    header[5] = RecallIndex.bodyFormat;
    return header;
  }

  static RecentIndexHeader? parse(Uint8List bytes) {
    final magic = ascii.decode(bytes.sublist(0, 4), allowInvalid: true);
    if (magic != RecallIndex.magic) return null;
    if (bytes[4] != RecallIndex.version) return null;
    if (bytes[5] != RecallIndex.bodyFormat) return null;
    return RecentIndexHeader();
  }
}

/// 从正文/查询里抽词元：CJK 走二元组，拉丁字母与数字走整词。
///
/// 二元组的好处是与分词器无关：只要短语在正文里出现过，它的每个相邻二字组
/// 就一定也出现过，所以不会漏匹配。单字 CJK 也单独收录，避免「章」这类
/// 一字查询退化成空集。
Set<int> recallTokenSet(String text) => recallTokens(text);

Set<int> recallTokens(String text) {
  final tokens = <int>{};
  final runes = text.runes.toList();
  final cjk = <int>[];
  final latin = <int>[];

  void flushCjk() {
    if (cjk.isEmpty) return;
    // 只收二元组：单字 run（比如标点之间的一个孤字）不产生词元。
    // 文档侧同样不存单字，两边口径一致才不会出现「查询有、文档没有」的假阴性；
    // 单字查询因此得到空词元集，调用方会回退到全扫。
    for (var i = 0; i + 1 < cjk.length; i++) {
      tokens.add(_hashToken(cjk[i], cjk[i + 1]));
    }
    cjk.clear();
  }

  void flushLatin() {
    if (latin.length >= 2) {
      var hash = 0x811c9dc5;
      for (final unit in latin) {
        hash ^= unit & 0xff;
        hash = (hash * 0x01000193) & 0xffffffff;
      }
      tokens.add(hash == 0 ? 1 : hash);
    }
    latin.clear();
  }

  for (final rune in runes) {
    final isCjk =
        (rune >= 0x4e00 && rune <= 0x9fff) ||
        (rune >= 0x3400 && rune <= 0x4dbf) ||
        (rune >= 0xf900 && rune <= 0xfaff);
    if (isCjk) {
      flushLatin();
      cjk.add(rune);
      continue;
    }
    flushCjk();
    final lower = rune | 0x20;
    final isWord =
        (lower >= 0x61 && lower <= 0x7a) || (rune >= 0x30 && rune <= 0x39);
    if (isWord) {
      latin.add(lower);
    } else {
      flushLatin();
    }
  }
  flushCjk();
  flushLatin();
  return tokens;
}

int _hashToken(int first, int second) {
  var hash = 0x811c9dc5;
  for (final unit in <int>[first & 0xffff, first >> 16, second & 0xffff, second >> 16]) {
    hash ^= unit & 0xff;
    hash = (hash * 0x01000193) & 0xffffffff;
    hash ^= (unit >> 8) & 0xff;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash == 0 ? 1 : hash;
}

/// 一次查询的章节候选：已建索引的章 + 其中可能命中的章。
class RecallCandidates {
  const RecallCandidates({required this.indexed, required this.matching});

  final Set<int> indexed;
  final Set<int> matching;

  /// 该章能否安全跳过：建过索引且过滤器判定不含查询词元。
  ///
  /// 假阳性只会让它被扫描（结果不受影响），假阴性在 Bloom 过滤器里不存在，
  /// 所以这里跳过是安全的。
  bool skippable(int chapter) => indexed.contains(chapter) && !matching.contains(chapter);
}
