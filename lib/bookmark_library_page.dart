import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_interactions.dart';
import 'app_ui.dart';
import 'app_search_field.dart';
import 'catalog.dart';
import 'feature_pages.dart';
import 'library_state.dart';
import 'library_reflow.dart';
import 'local_books.dart';
import 'offline_repository.dart';
import 'pages.dart' show ReaderPage;
import 'quote_card.dart';
import 'reading_report_fonts.dart';
import 'bookmark_categories.dart';
import 'reader_underline.dart';
import 'reader_annotation_editor.dart';
import 'reader_annotation_source.dart';
import 'reader_bookmark_excerpt.dart';
import 'local_platform.dart';
import 'reading_export.dart';
import 'setting_menu.dart';

/// A merged volume keeps its original recovery records. Show the equivalent
/// bookmark in the active series once, without deleting those recovery copies.
List<({int novelId, ReaderBookmark bookmark})> libraryBookmarks(
  LibraryState state, {
  LocalBookStore? books,
}) => state.bookmarkEntries.where((entry) {
  final series = books?.seriesFor(entry.novelId);
  if (series == null || series.id == entry.novelId) return true;
  final original =
      books!.book(entry.novelId) ?? state.cachedNovel(entry.novelId);
  if (original == null) return true;
  final chapter = state.chapterForPosition(original, entry.bookmark.position);
  final volume = series.volumes
      .where((v) => v.bookId == entry.novelId)
      .firstOrNull;
  if (chapter == null ||
      volume == null ||
      chapter >= volume.chapterIds.length) {
    return true;
  }
  final source = entry.bookmark.position;
  List<ReaderUnderlineRange>? sourceRanges;
  if (entry.bookmark.isUnderline) {
    final mapped = <ReaderUnderlineRange>[];
    for (final range in entry.bookmark.underlineRanges) {
      final index = original.chapters.indexWhere(
        (c) => c.id == range.chapterId,
      );
      if (index < 0 || index >= volume.chapterIds.length) return true;
      mapped.add(range.inChapter(volume.chapterIds[index]));
    }
    sourceRanges = canonicalReaderUnderlineRanges(mapped);
  }
  return !state.bookmarksFor(series.id).any((mark) {
    if (mark.isUnderline != entry.bookmark.isUnderline) return false;
    if (mark.annotation != entry.bookmark.annotation) return false;
    if (sourceRanges != null) {
      return listEquals(
        canonicalReaderUnderlineRanges(mark.underlineRanges),
        sourceRanges,
      );
    }
    final target = mark.position;
    return target.chapterId == volume.chapterIds[chapter] &&
        mark.quote == entry.bookmark.quote &&
        target.paragraphIndex == source.paragraphIndex &&
        target.textOffset == source.textOffset &&
        target.offset == source.offset &&
        target.width == source.width &&
        target.fontSize == source.fontSize &&
        target.lineHeight == source.lineHeight;
  });
}).toList();

class BookmarkLibraryPage extends StatefulWidget {
  const BookmarkLibraryPage({
    super.key,
    required this.state,
    required this.repository,
  });
  final LibraryState state;
  final NovelRepository repository;
  @override
  State<BookmarkLibraryPage> createState() => _BookmarkLibraryPageState();
}

typedef _BookmarkEntry = ({int novelId, ReaderBookmark bookmark});

class _BookmarkMarkRow {
  const _BookmarkMarkRow(this.entry, this.order);
  final _BookmarkEntry entry;
  final int order;
}

class _BookmarkLibraryPageState extends State<BookmarkLibraryPage>
    with TickerProviderStateMixin {
  String _query = '';
  String _category = '_book';
  final _search = TextEditingController();
  final _expandedBooks = <int>{};
  bool _searchOpen = false;
  String? _opening;
  final _bookClocks = <int, AnimationController>{};
  final _reflow = LibraryReflowController();
  bool _settlingMotion = false;
  late final _reorder =
      AnimationController(
        vsync: this,
        duration: NovelMotion.enter,
        value: 1,
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed && _reflow.active && mounted) {
          setState(_reflow.finish);
        }
      });

  bool get _reduced =>
      widget.state.reduceMotion || MediaQuery.disableAnimationsOf(context);

  @override
  void initState() {
    super.initState();
    widget.state.appearanceChanges.addListener(_appearanceChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_reduced) _settleMotion();
  }

  @override
  void didUpdateWidget(BookmarkLibraryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      oldWidget.state.appearanceChanges.removeListener(_appearanceChanged);
      widget.state.appearanceChanges.addListener(_appearanceChanged);
    }
  }

  void _appearanceChanged() {
    if (!mounted) return;
    if (_reduced) _settleMotion();
    setState(() {});
  }

  void _settleMotion() {
    _settlingMotion = true;
    _reflow.finish();
    _reorder.stop();
    for (final entry in _bookClocks.entries) {
      entry.value.value = _expandedBooks.contains(entry.key) ? 1 : 0;
    }
    _settlingMotion = false;
  }

  AnimationController _clockFor(int id) => _bookClocks.putIfAbsent(id, () {
    final clock = AnimationController(
      vsync: this,
      duration: NovelMotion.enter,
      reverseDuration: NovelMotion.exit,
    );
    clock.addStatusListener((status) {
      if (status == AnimationStatus.dismissed &&
          !_settlingMotion &&
          !_expandedBooks.contains(id) &&
          mounted) {
        _layoutChange(() {}, duration: NovelMotion.contact);
      }
    });
    return clock;
  });

  void _layoutChange(
    VoidCallback change, {
    Duration duration = NovelMotion.enter,
  }) {
    _reorder.duration = duration;
    if (!_reduced) _reflow.begin(_reorder);
    setState(change);
    if (!_reduced) _reorder.forward(from: 0);
  }

  void _toggleBook(int id) {
    final clock = _clockFor(id);
    final opening = !_expandedBooks.contains(id);
    if (_reduced || _query.trim().isNotEmpty) {
      _settlingMotion = true;
      setState(() {
        opening ? _expandedBooks.add(id) : _expandedBooks.remove(id);
        clock.value = opening ? 1 : 0;
      });
      _settlingMotion = false;
    } else if (opening) {
      _layoutChange(() => _expandedBooks.add(id));
      clock.forward();
    } else {
      setState(() => _expandedBooks.remove(id));
      clock.reverse();
    }
  }

  bool _keepsBookRows(int id) =>
      _expandedBooks.contains(id) ||
      _query.trim().isNotEmpty ||
      (_bookClocks[id]?.value ?? 0) > 0;

  Key _rowKey(Object row) {
    if (row is int) return ValueKey(('bookmark-book-row', row));
    final mark = row as _BookmarkMarkRow;
    return ValueKey((
      'bookmark-entry-row',
      mark.entry.novelId,
      mark.entry.bookmark.id,
    ));
  }

  @override
  void dispose() {
    widget.state.appearanceChanges.removeListener(_appearanceChanged);
    _reflow.dispose();
    _reorder.dispose();
    for (final clock in _bookClocks.values) {
      clock.dispose();
    }
    _search.dispose();
    super.dispose();
  }

  Novel? _known(int id) => widget.repository is OfflineNovelRepository
      ? (widget.repository as OfflineNovelRepository).local?.book(id) ??
            (widget.repository as OfflineNovelRepository).cache
                .book(id)
                ?.novel ??
            widget.state.cachedNovel(id)
      : widget.state.cachedNovel(id);

  Future<void> _open(int id, ReaderBookmark mark) async {
    if (_opening != null) return;
    setState(() => _opening = mark.id);
    try {
      final repository = widget.repository;
      if (isLocalBook(id) &&
          repository is OfflineNovelRepository &&
          repository.local?.book(id) == null) {
        throw const FormatException('本地原书已移除，摘录仍可查看和分享');
      }
      var novel = _known(id) ?? await repository.find(id);
      if (novel == null) throw const FormatException('暂时无法读取原书，请检查本机文件或网络');
      if (novel.chapters.isEmpty) {
        novel = novel.withChapters(await repository.chapters(novel.id));
      }
      final chapter = widget.state.chapterForPosition(novel, mark.position);
      if (chapter == null) throw const FormatException('原章节已变动，摘录仍保留');
      if (!mounted) return;
      await pushNovelPage<void>(
        context,
        ReaderPage(
          novel: novel,
          state: widget.state,
          repository: repository,
          initialChapter: chapter,
          initialBookmark: mark,
        ),
        reduceMotion: widget.state.reduceMotion,
      );
    } catch (error) {
      if (mounted) {
        showNovelFeedback(
          context,
          error is FormatException ? error.message : '暂时无法打开原文，请重试',
        );
      }
    } finally {
      if (mounted) setState(() => _opening = null);
    }
  }

  Future<void> _edit(int id, ReaderBookmark mark) => showReaderAnnotationEditor(
    context,
    state: widget.state,
    novelId: id,
    bookmark: mark,
    rangeContextResolver: (ranges, anchor) =>
        loadOfflineReaderAnnotationContext(
          state: widget.state,
          repository: widget.repository,
          novelId: id,
          ranges: ranges,
          anchor: anchor,
          novel: _known(id),
          locale: Localizations.maybeLocaleOf(context),
        ),
  );

  Future<void> _shareMark(ReaderBookmark mark, Novel? novel) async {
    String? serifFamily;
    try {
      serifFamily = await registeredReadingReportSerif(widget.state.fonts);
    } catch (_) {
      // Optional installed typography never blocks sharing.
    }
    if (!mounted) return;
    await pushNovelPage<void>(
      context,
      QuoteCardPage(
        serifFamily: serifFamily,
        data: QuoteCardData(
          text: mark.quote,
          book: novel?.title ?? '',
          author: novel?.author ?? '',
          chapter: mark.chapterTitle,
          recordedAt:
              mark.createdAt == null || mark.createdOffsetMinutes == null
              ? null
              : mark.createdAt!.toUtc().add(
                  Duration(minutes: mark.createdOffsetMinutes!),
                ),
        ),
      ),
      reduceMotion: widget.state.reduceMotion,
    );
  }

  Future<void> _openMarkMenu(
    BuildContext anchor,
    _BookmarkEntry entry,
    Novel? novel,
  ) async {
    final mark = entry.bookmark;
    final action = await showGlassMenu<String>(
      context: anchor,
      reduceMotion: widget.state.reduceMotion,
      builder: (menu) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (mark.quote.isNotEmpty)
            GlassMenuItem(
              label: '分享摘录图片',
              icon: CupertinoIcons.square_arrow_up,
              order: 0,
              onPressed: () => Navigator.pop(menu, 'share'),
            ),
          GlassMenuItem(
            label: mark.isUnderline ? '分类划线' : '分类书签',
            icon: CupertinoIcons.folder,
            order: 1,
            onPressed: () => Navigator.pop(menu, 'category'),
          ),
          GlassMenuItem(
            label: '查看与编辑批注',
            icon: CupertinoIcons.square_pencil,
            order: 2,
            onPressed: () => Navigator.pop(menu, 'edit'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    switch (action) {
      case 'share':
        await _shareMark(mark, novel);
      case 'category':
        await organizeBookmark(context, widget.state, entry.novelId, mark);
      case 'edit':
        await _edit(entry.novelId, mark);
    }
  }

  /// 书签页操作：导出全部批注（Markdown），先预览再复制或分享。
  Future<void> _openExportMenu(BuildContext anchor) async {
    final action = await showGlassMenu<String>(
      context: anchor,
      reduceMotion: MediaQuery.disableAnimationsOf(context),
      builder: (menu) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GlassMenuItem(
            label: '导出全部批注（Markdown）',
            icon: CupertinoIcons.doc_text,
            onPressed: () => Navigator.pop(menu, 'export'),
          ),
          GlassMenuItem(
            label: '导出全部摘录（Markdown）',
            icon: CupertinoIcons.quote_bubble,
            onPressed: () => Navigator.pop(menu, 'excerpts'),
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    await _exportAll(excerptsOnly: action == 'excerpts');
  }

  Future<void> _exportAll({bool excerptsOnly = false}) async {
    final local = widget.repository is OfflineNovelRepository
        ? (widget.repository as OfflineNovelRepository).local
        : null;
    final groups = <int, List<ReaderBookmark>>{};
    for (final entry in libraryBookmarks(widget.state, books: local)) {
      groups.putIfAbsent(entry.novelId, () => []).add(entry.bookmark);
    }
    final books = [
      for (final group in groups.entries)
        BookMarkExport(
          title: _known(group.key)?.title ?? '书籍 ${group.key}',
          author: _known(group.key)?.author ?? '',
          marks: group.value,
        ),
    ];
    final text = excerptsOnly
        ? exportExcerptsMarkdown(books)
        : exportBookmarksMarkdown(books);
    if (!mounted) return;
    final label = excerptsOnly ? '导出摘录' : '导出批注';
    final result = await showJellySheet<String>(
      context: context,
      reduceMotion: MediaQuery.disableAnimationsOf(context),
      heightFactor: .82,
      builder: (sheet) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ArchiveSection(title: label, code: 'PERSONAL / EXPORT'),
            const SizedBox(height: 8),
            // 预览只给前若干行：整库摘录可能上千行，全量铺开会让「复制 /
            // 存文件 / 分享」三个按钮被挤到屏幕外。导出内容不受影响。
            Expanded(
              child: SingleChildScrollView(
                child: SelectableText(
                  _preview(text),
                  style: const TextStyle(fontSize: 12, height: 1.6),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: GlassTextButton(
                    key: const ValueKey('bookmark-export-copy'),
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: text));
                      if (sheet.mounted) Navigator.pop(sheet, 'copy');
                    },
                    child: const AppText('复制'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: GlassTextButton(
                    key: const ValueKey('bookmark-export-save'),
                    onPressed: () async {
                      final stamp = DateTime.now();
                      final name =
                          '${excerptsOnly ? '阅读摘录' : '阅读批注'}-'
                          '${stamp.year}${stamp.month.toString().padLeft(2, '0')}'
                          '${stamp.day.toString().padLeft(2, '0')}.md';
                      final saved = await LocalPlatform.exportBackup(text, name);
                      if (sheet.mounted) Navigator.pop(sheet, saved ? 'save' : null);
                    },
                    child: const AppText('存文件'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: GlassTextButton(
                    key: const ValueKey('bookmark-export-share'),
                    onPressed: () async {
                      await LocalPlatform.shareText(text);
                      if (sheet.mounted) Navigator.pop(sheet, 'share');
                    },
                    child: const AppText('分享'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (!mounted || result == null) return;
    showNovelFeedback(context, switch (result) {
      'copy' => '${excerptsOnly ? '摘录' : '批注'}已复制',
      'save' => '已保存为 Markdown 文件',
      _ => '已打开分享',
    });
  }

  /// 预览只截前 120 行，超出时补一行提示。
  ///
  /// 导出、复制、分享用的都是完整 [text]，这里只是让预览区不至于被
  /// 上千行摘录撑到按钮看不见。
  static String _preview(String text) {
    const limit = 120;
    final lines = text.split('\n');
    if (lines.length <= limit) return text;
    return '${lines.take(limit).join('\n')}\n'
        '……\n'
        '（共 ${lines.length} 行，预览只显示前 $limit 行；'
        '复制、存文件与分享都是完整内容）\n';
  }

  @override
  Widget build(BuildContext context) => ArchiveFeaturePage(
    title: '书签',
    code: 'PERSONAL / BOOKMARKS',
    actions: [
      GlassMenuAnchor(
        child: Builder(
          builder: (anchor) => GlassIconButton(
            key: const ValueKey('bookmark-export-menu'),
            icon: CupertinoIcons.ellipsis,
            label: '书签操作',
            onPressed: () => _openExportMenu(anchor),
          ),
        ),
      ),
      GlassIconButton(
        key: const ValueKey('bookmark-search-toggle'),
        icon: _searchOpen ? CupertinoIcons.xmark : CupertinoIcons.search,
        label: _searchOpen ? '收起搜索' : '搜索书签',
        onPressed: () {
          if (_searchOpen) {
            FocusScope.of(context).unfocus();
            _search.clear();
          }
          setState(() {
            _searchOpen = !_searchOpen;
            if (!_searchOpen) _query = '';
          });
        },
      ),
    ],
    child: AnimatedBuilder(
      animation: widget.state.bookmarkChanges,
      builder: (context, _) {
        final query = _query.trim().toLowerCase();
        final local = widget.repository is OfflineNovelRepository
            ? (widget.repository as OfflineNovelRepository).local
            : null;
        final entries = libraryBookmarks(widget.state, books: local).where((
          entry,
        ) {
          final book = _known(entry.novelId);
          return (_category == '_all' ||
                  _category == '_book' ||
                  'category:${entry.bookmark.category}' == _category) &&
              (query.isEmpty ||
                  entry.bookmark.quote.toLowerCase().contains(query) ||
                  entry.bookmark.chapterTitle.toLowerCase().contains(query) ||
                  (book?.title.toLowerCase().contains(query) ?? false) ||
                  (book?.author.toLowerCase().contains(query) ?? false) ||
                  entry.bookmark.note.toLowerCase().contains(query));
        }).toList();
        final groups = <int, List<({int novelId, ReaderBookmark bookmark})>>{};
        for (final entry in entries) {
          groups.putIfAbsent(entry.novelId, () => []).add(entry);
        }
        final rows = <Object>[];
        if (_category == '_book') {
          for (final group in groups.entries) {
            rows.add(group.key);
            if (_keepsBookRows(group.key)) {
              rows.addAll([
                for (final (order, entry) in group.value.indexed)
                  _BookmarkMarkRow(entry, order),
              ]);
            }
          }
        } else {
          rows.addAll([
            for (final (order, entry) in entries.indexed)
              _BookmarkMarkRow(entry, order),
          ]);
        }
        final rowIndices = {
          for (final (index, row) in rows.indexed) _rowKey(row): index + 1,
        };
        final contentPadding = featurePadding(context);
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Padding(
              padding: EdgeInsets.only(top: contentPadding.top),
              child: LibraryReflowScope(
                controller: _reflow,
                enabled: !_reduced,
                generation: _reflow.generation,
                active: _reflow.active,
                child: LibraryReflowClip(
                  controller: _reflow,
                  child: ListView.builder(
                    clipBehavior: _reflow.active ? Clip.none : Clip.hardEdge,
                    padding: contentPadding.copyWith(top: 0),
                    itemCount: rows.length + 1,
                    findChildIndexCallback: (key) => rowIndices[key],
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AnimatedOptionSection(
                              expanded: _searchOpen,
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 18),
                                child: AppSearchField(
                                  inputKey: const ValueKey('bookmark-search'),
                                  controller: _search,
                                  autofocus: true,
                                  hint: '搜索摘录、书名或作者',
                                  onChanged: (value) =>
                                      setState(() => _query = value),
                                ),
                              ),
                            ),
                            GlassSettingMenu<String>(
                              icon: CupertinoIcons.folder,
                              label: '书签分类',
                              value: _category,
                              options: {
                                '_book': '按书分类',
                                '_all': '全部书签',
                                'category:': '未分类',
                                for (final e in widget.state.bookmarkEntries)
                                  if (e.bookmark.category.isNotEmpty)
                                    'category:${e.bookmark.category}':
                                        e.bookmark.category,
                              },
                              onChanged: (value) =>
                                  setState(() => _category = value),
                              reduceMotion: widget.state.reduceMotion,
                            ),
                            const SizedBox(height: 12),
                            AppText(
                              '${entries.length} 条记录 · ${groups.length} 本书',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.4,
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 16),
                            if (entries.isEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: ContentNotice(
                                  icon: query.isEmpty
                                      ? CupertinoIcons.bookmark
                                      : CupertinoIcons.search,
                                  title: query.isEmpty ? '还没有书签' : '没有找到匹配的书签',
                                  message: query.isEmpty
                                      ? '长按正文选择喜欢的句子，点「书签」即可收藏。已有的位置书签也会显示在这里。'
                                      : '调整搜索词或书签分类后再试。',
                                  secondaryAction: query.isEmpty
                                      ? null
                                      : GlassTextButton(
                                          compact: true,
                                          onPressed: () {
                                            _search.clear();
                                            setState(() => _query = '');
                                          },
                                          child: const AppText('清除搜索'),
                                        ),
                                ),
                              ),
                          ],
                        );
                      }
                      final row = rows[index - 1];
                      if (row is int) {
                        final book = _known(row), marks = groups[row]!;
                        final expanded =
                            _expandedBooks.contains(row) || query.isNotEmpty;
                        return KeyedSubtree(
                          key: _rowKey(row),
                          child: LibraryReflowPart(
                            id: ('bookmark-book', row),
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 14),
                              child: ContentPanel(
                                key: ValueKey('bookmark-book-$row'),
                                onTap: () => _toggleBook(row),
                                child: ArchivePart(
                                  start: .18,
                                  end: .84,
                                  travel: const Offset(0, 6),
                                  child: Row(
                                    children: [
                                      const ArchiveIcon(
                                        CupertinoIcons.book,
                                        size: 22,
                                      ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            AppText(
                                              book?.title ?? '书籍 $row',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            const SizedBox(height: 6),
                                            AppText(
                                              '${marks.length} 条书签与标记',
                                              style: TextStyle(
                                                fontSize: 12,
                                                height: 1.4,
                                                color: Theme.of(
                                                  context,
                                                ).colorScheme.onSurfaceVariant,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      AnimatedRotation(
                                        turns: expanded ? .25 : 0,
                                        duration: widget.state.reduceMotion
                                            ? Duration.zero
                                            : NovelMotion.contact,
                                        child: const ArchiveIcon(
                                          CupertinoIcons.chevron_right,
                                          size: 14,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }
                      final markRow = row as _BookmarkMarkRow;
                      final entry = markRow.entry;
                      final mark = entry.bookmark;
                      final novel = _known(entry.novelId);
                      final content = Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: ContentPanel(
                          key: ValueKey('my-bookmark-${mark.id}'),
                          onTap: () => _open(entry.novelId, mark),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (mark.quote.isNotEmpty ||
                                        mark.note.isNotEmpty) ...[
                                      ReaderBookmarkExcerpt(mark: mark),
                                      const SizedBox(height: 14),
                                    ],
                                    if (mark.quote.isEmpty &&
                                        mark.note.isEmpty) ...[
                                      AppText(
                                        mark.kindLabel,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                    ],
                                    if (_category != '_book') ...[
                                      AppText(
                                        novel?.title ?? '书籍 ${entry.novelId}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                    ],
                                    AppText(
                                      mark.chapterTitle,
                                      style: TextStyle(
                                        fontSize: 12,
                                        height: 1.4,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                    if (mark.category.isNotEmpty) ...[
                                      const SizedBox(height: 6),
                                      AppText(
                                        '分类 · ${mark.category}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          height: 1.4,
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              GlassMenuAnchor(
                                child: Builder(
                                  builder: (anchor) => CompactRowMenuButton(
                                    key: ValueKey('bookmark-menu-${mark.id}'),
                                    label: '书签 ${mark.id} 更多操作',
                                    onPressed: () =>
                                        _openMarkMenu(anchor, entry, novel),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                      final grouped = _category == '_book' && query.isEmpty;
                      final clock = grouped
                          ? _bookClocks[entry.novelId] ??
                                const AlwaysStoppedAnimation<double>(1)
                          : const AlwaysStoppedAnimation<double>(1);
                      final interactive =
                          !grouped || _expandedBooks.contains(entry.novelId);
                      return KeyedSubtree(
                        key: _rowKey(row),
                        child: LibraryReflowPart(
                          id: ('bookmark-mark', entry.novelId, mark.id),
                          child: IgnorePointer(
                            key: ValueKey((
                              'bookmark-entry-input',
                              entry.novelId,
                              mark.id,
                            )),
                            ignoring: !interactive,
                            child: ExcludeSemantics(
                              excluding: !interactive,
                              child: LoadedContentItem(
                                key: ValueKey((
                                  'bookmark-entry-motion',
                                  entry.novelId,
                                  mark.id,
                                )),
                                animation: _reduced
                                    ? const AlwaysStoppedAnimation<double>(1)
                                    : clock,
                                index: markRow.order,
                                placeholder: null,
                                child: content,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
