import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'catalog.dart';

/// 用户对一本书的显示覆盖：书名、作者、简介、备注、自定义标签与阅读状态。
///
/// 只改显示，不改书源返回的原始数据；删除覆盖即恢复原值。标签用于书架筛选，
/// 与书源自带分类分开保存。
@immutable
class BookOverride {
  const BookOverride({
    this.title,
    this.author,
    this.summary,
    this.remark,
    this.tags = const [],
    this.pinned = false,
    this.bookUrl,
    this.readState,
  });

  final String? title;
  final String? author;
  final String? summary;
  final String? remark;
  final List<String> tags;

  /// 在书架里置顶显示（仍受分类与筛选约束）。
  final bool pinned;

  /// 覆盖后的正文地址；只用于目录刷新与详情重取，不动已缓存章节。
  final String? bookUrl;

  /// 手动阅读状态：`read` 已读 / `unread` 未读；空表示按进度自动判断。
  final String? readState;

  bool get isEmpty =>
      _blank(title) &&
      _blank(author) &&
      _blank(summary) &&
      _blank(remark) &&
      tags.isEmpty &&
      !pinned &&
      _blank(bookUrl) &&
      readState == null;

  static const readStates = {'read', 'unread'};

  /// 书架排序用：置顶的排前面，两者相同时返回 0 交给后续比较。
  static int pinOrder(bool a, bool b) => a == b ? 0 : (a ? -1 : 1);

  static bool _blank(String? value) => value == null || value.trim().isEmpty;

  BookOverride copyWith({
    Object? title = _unchanged,
    Object? author = _unchanged,
    Object? summary = _unchanged,
    Object? remark = _unchanged,
    List<String>? tags,
    bool? pinned,
    Object? bookUrl = _unchanged,
    Object? readState = _unchanged,
  }) => BookOverride(
    title: identical(title, _unchanged) ? this.title : title as String?,
    author: identical(author, _unchanged) ? this.author : author as String?,
    summary: identical(summary, _unchanged) ? this.summary : summary as String?,
    remark: identical(remark, _unchanged) ? this.remark : remark as String?,
    tags: tags ?? this.tags,
    pinned: pinned ?? this.pinned,
    bookUrl: identical(bookUrl, _unchanged) ? this.bookUrl : bookUrl as String?,
    readState: identical(readState, _unchanged)
        ? this.readState
        : readState as String?,
  );

  static const _unchanged = Object();

  Map<String, Object?> toJson() => {
    if (!_blank(title)) 'title': title!.trim(),
    if (!_blank(author)) 'author': author!.trim(),
    if (!_blank(summary)) 'summary': summary!.trim(),
    if (!_blank(remark)) 'remark': remark!.trim(),
    if (tags.isNotEmpty) 'tags': tags,
    if (readStates.contains(readState)) 'readState': readState,
    if (pinned) 'pinned': true,
    if (!_blank(bookUrl)) 'bookUrl': bookUrl!.trim(),
  };

  static BookOverride fromJson(Object? raw) {
    if (raw is! Map) return const BookOverride();
    String? text(Object? value) {
      if (value is! String) return null;
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    return BookOverride(
      title: text(raw['title']),
      author: text(raw['author']),
      summary: text(raw['summary']),
      remark: text(raw['remark']),
      tags: [
        for (final tag in (raw['tags'] is List ? raw['tags'] as List : const []))
          if (tag is String && tag.trim().isNotEmpty) tag.trim(),
      ],
      pinned: raw['pinned'] == true,
      bookUrl: text(raw['bookUrl']),
      readState: readStates.contains(raw['readState'])
          ? raw['readState'] as String
          : null,
    );
  }

  /// 覆盖值优先，空值回落到原书。
  Novel applyTo(Novel book) {
    if (isEmpty) return book;
    return Novel(
      id: book.id,
      title: title?.trim().isNotEmpty == true ? title!.trim() : book.title,
      author: author?.trim().isNotEmpty == true ? author!.trim() : book.author,
      genre: book.genre,
      summary: summary?.trim().isNotEmpty == true
          ? summary!.trim()
          : book.summary,
      colors: book.colors,
      chapters: book.chapters,
      isComplete: book.isComplete,
      coverUrl: book.coverUrl,
      lastUpdate: book.lastUpdate,
      chapterCount: book.chapterCount,
      wordCount: book.wordCount,
      navigation: book.navigation,
      source: bookUrl?.trim().isNotEmpty == true
          ? book.source?.copyWith(bookUrl: bookUrl!.trim())
          : book.source,
    );
  }
}

/// 书籍显示覆盖的存储。按书 id 存一条记录，随备份与同步一起走。
class BookOverrides extends ChangeNotifier {
  BookOverrides(this._preferences);

  static const preferenceKey = 'bookOverrides.v1';
  static const maxBooks = 20000;
  static const maxTags = 20;
  static const maxTagLength = 20;

  final SharedPreferences _preferences;
  final Map<int, BookOverride> _entries = {};
  bool _loaded = false;

  Map<int, BookOverride> get entries => Map.unmodifiable(_entries);

  void load() {
    if (_loaded) return;
    _loaded = true;
    final raw = _preferences.getString(preferenceKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      for (final entry in decoded.entries) {
        final id = int.tryParse('${entry.key}');
        if (id == null || id <= 0) continue;
        final value = BookOverride.fromJson(entry.value);
        if (!value.isEmpty) _entries[id] = value;
      }
    } on FormatException {
      // 损坏的记录按「没有覆盖」处理，不阻断书架。
    }
  }

  BookOverride overrideFor(int id) {
    load();
    return _entries[id] ?? const BookOverride();
  }

  Novel apply(Novel book) => overrideFor(book.id).applyTo(book);

  List<String> tagsOf(int id) => overrideFor(id).tags;

  bool isPinned(int id) => overrideFor(id).pinned;

  /// 正文地址只接受 http(s)，留空表示沿用书源地址。
  static String? _bookUrl(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw const FormatException('正文地址需要 http:// 或 https://');
    }
    if (trimmed.length > 2048) throw const FormatException('正文地址过长');
    return trimmed;
  }

  /// 写入或清除一本书的覆盖；内容为空时删除记录。
  Future<void> set(int id, BookOverride value) async {
    load();
    final tags = <String>[];
    for (final tag in value.tags) {
      final trimmed = tag.trim();
      if (trimmed.isEmpty || tags.contains(trimmed)) continue;
      if (trimmed.length > maxTagLength) {
        throw const FormatException('单个标签最多 20 个字');
      }
      tags.add(trimmed);
      if (tags.length > maxTags) throw const FormatException('最多 20 个标签');
    }
    final next = BookOverride(
      title: value.title,
      author: value.author,
      summary: value.summary,
      remark: value.remark,
      tags: tags,
      pinned: value.pinned,
      bookUrl: _bookUrl(value.bookUrl),
      readState: BookOverride.readStates.contains(value.readState)
          ? value.readState
          : null,
    );
    if (next.isEmpty) {
      if (_entries.remove(id) == null) return;
    } else {
      if (!_entries.containsKey(id) && _entries.length >= maxBooks) {
        throw const FormatException('书籍信息记录已满');
      }
      _entries[id] = next;
    }
    await _save();
  }

  Future<void> clear(int id) async {
    load();
    if (_entries.remove(id) == null) return;
    await _save();
  }

  /// 备份与同步使用的整份记录。
  Map<String, Object?> toRecord() => {
    for (final entry in _entries.entries) '${entry.key}': entry.value.toJson(),
  };

  Future<void> restoreRecord(Object? raw, {bool keepLocal = false}) async {
    load();
    if (raw is! Map) return;
    var changed = false;
    for (final entry in raw.entries) {
      final id = int.tryParse('${entry.key}');
      if (id == null || id <= 0) continue;
      final value = BookOverride.fromJson(entry.value);
      if (value.isEmpty) {
        if (keepLocal) continue;
        changed = _entries.remove(id) != null || changed;
        continue;
      }
      if (keepLocal && _entries.containsKey(id)) continue;
      final previous = _entries[id];
      if (previous == null ||
          jsonEncode(previous.toJson()) != jsonEncode(value.toJson())) {
        _entries[id] = value;
        changed = true;
      }
    }
    if (changed) await _save();
  }

  Future<void> _save() async {
    if (!await _preferences.setString(
      preferenceKey,
      jsonEncode(toRecord()),
    )) {
      throw const FormatException('书籍信息保存失败');
    }
    notifyListeners();
  }
}
