import 'library_state.dart';

/// 一本书的批注导出内容。
class BookMarkExport {
  const BookMarkExport({
    required this.title,
    required this.author,
    required this.marks,
  });

  final String title;
  final String author;
  final List<ReaderBookmark> marks;
}

/// 把书签与划线导出成 Markdown 文本，便于存到笔记或分享出去。
///
/// 纯数据、无 Flutter 依赖：调用方负责写剪贴板或分享。顺序按传入顺序，
/// 同一章内的条目保持阅读位置顺序；空摘录与空备注不会产生多余的空行。
String exportBookmarksMarkdown(
  List<BookMarkExport> books, {
  DateTime? now,
}) {
  final stamp = _dayStamp(now ?? DateTime.now());
  final buffer = StringBuffer()..writeln('# 阅读批注');
  buffer
    ..writeln()
    ..writeln('导出时间：$stamp')
    ..writeln();
  var written = 0;
  for (final book in books) {
    final marks = book.marks
        .where((mark) => _hasContent(mark))
        .toList()
      ..sort(_byPosition);
    if (marks.isEmpty) continue;
    written += marks.length;
    final title = book.title.trim().isEmpty ? '未命名书籍' : book.title.trim();
    buffer
      ..writeln('## 《$title》')
      ..writeln()
      ..writeln('作者：${book.author.trim().isEmpty ? '未知作者' : book.author.trim()}')
      ..writeln();
    String? chapter;
    for (final mark in marks) {
      final heading = mark.chapterTitle.trim().isEmpty
          ? '（未知章节）'
          : mark.chapterTitle.trim();
      if (heading != chapter) {
        chapter = heading;
        buffer
          ..writeln('### $heading')
          ..writeln();
      }
      final quote = _normalize(mark.quote);
      final note = _normalize(mark.annotation.note);
      final line = StringBuffer('- ');
      if (quote.isNotEmpty) line.write('「$quote」');
      if (note.isNotEmpty) {
        if (quote.isNotEmpty) line.write(' ');
        line.write('备注：$note');
      }
      if (mark.isUnderline && quote.isEmpty && note.isEmpty) {
        line.write('划线（无摘录）');
      }
      final created = _createdStamp(mark);
      if (created != null) line.write('（$created）');
      buffer.writeln(line.toString().trimRight());
    }
    buffer.writeln();
  }
  if (written == 0) return '还没有可导出的书签或划线。\n';
  return buffer.toString();
}

bool _hasContent(ReaderBookmark mark) =>
    _normalize(mark.quote).isNotEmpty ||
    _normalize(mark.annotation.note).isNotEmpty ||
    mark.isUnderline;

/// 只导出摘录（划线原文），不含备注与无摘录的划线。
///
/// 与 [exportBookmarksMarkdown] 的区别：后者面向「我的批注」，保留备注和
/// 空划线；这个面向「金句本」，每条都是可直接引用的原文，输出成引用块，
/// 方便贴进笔记软件或社交平台。
String exportExcerptsMarkdown(
  List<BookMarkExport> books, {
  DateTime? now,
}) {
  final stamp = _dayStamp(now ?? DateTime.now());
  final buffer = StringBuffer()..writeln('# 阅读摘录');
  buffer
    ..writeln()
    ..writeln('导出时间：$stamp')
    ..writeln();
  var written = 0;
  for (final book in books) {
    final marks = book.marks
        .where((mark) => _normalize(mark.quote).isNotEmpty)
        .toList()
      ..sort(_byPosition);
    if (marks.isEmpty) continue;
    written += marks.length;
    final title = book.title.trim().isEmpty ? '未命名书籍' : book.title.trim();
    buffer
      ..writeln('## 《$title》')
      ..writeln();
    final author = book.author.trim();
    if (author.isNotEmpty) {
      buffer
        ..writeln('作者：$author')
        ..writeln();
    }
    String? chapter;
    for (final mark in marks) {
      final heading = mark.chapterTitle.trim().isEmpty
          ? '（未知章节）'
          : mark.chapterTitle.trim();
      if (heading != chapter) {
        chapter = heading;
        buffer
          ..writeln('### $heading')
          ..writeln();
      }
      buffer.writeln('> ${_normalize(mark.quote)}');
      final created = _createdStamp(mark);
      if (created != null) buffer.writeln('>');
      if (created != null) buffer.writeln('> —— $created');
      buffer.writeln();
    }
  }
  if (written == 0) return '还没有可导出的摘录。\n';
  return buffer.toString();
}

int _byPosition(ReaderBookmark a, ReaderBookmark b) {
  final chapter = a.position.chapter.compareTo(b.position.chapter);
  if (chapter != 0) return chapter;
  final paragraph = (a.position.paragraphIndex ?? 0).compareTo(
    b.position.paragraphIndex ?? 0,
  );
  if (paragraph != 0) return paragraph;
  return (a.position.textOffset ?? 0).compareTo(b.position.textOffset ?? 0);
}

String _normalize(String value) =>
    value.replaceAll(RegExp(r'\s+'), ' ').trim();

String? _createdStamp(ReaderBookmark mark) {
  final created = mark.createdAt;
  if (created == null) return null;
  final offset = mark.createdOffsetMinutes;
  final local = offset == null
      ? created.toLocal()
      : created.add(Duration(minutes: offset));
  return _dayStamp(local);
}

String _dayStamp(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';
