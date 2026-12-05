import 'dart:async';

import 'package:flutter/cupertino.dart';

import 'app_search_field.dart';
import 'app_ui.dart';
import 'book_search.dart';
import 'catalog.dart';
import 'feature_pages.dart';
import 'library_search_repository.dart';
import 'library_state.dart';
import 'novel_feed_controller.dart';
import 'offline_repository.dart';
import 'pages.dart' show InlineSearchResults;

/// 可编辑的书籍搜索结果页。
///
/// 首页搜索与详情页的作者入口共用同一个 [InlineSearchResults] 和检索链路；
/// 这里只补充搜索框与“书名 / 作者”字段切换，不再维护作者专用页面。
class BookSearchPage extends StatefulWidget {
  const BookSearchPage({
    super.key,
    required this.state,
    required this.repository,
    required this.initialQuery,
    this.initialField = BookSearchField.author,
    this.localOnly = false,
  });

  final LibraryState state;
  final NovelRepository repository;
  final String initialQuery;
  final BookSearchField initialField;
  final bool localOnly;

  @override
  State<BookSearchPage> createState() => _BookSearchPageState();
}

class _BookSearchPageState extends State<BookSearchPage> {
  late final NovelRepository _searchRepository = widget.localOnly
      ? LibrarySearchRepository(
          source: widget.repository,
          state: widget.state,
          local: widget.repository is OfflineNovelRepository
              ? (widget.repository as OfflineNovelRepository).local
              : null,
          localOnly: true,
        )
      : widget.repository;
  late final _feed =
      NovelFeedController(
          _searchRepository,
          search: true,
          mergeSourceResults: !widget.localOnly,
        )
        ..query = widget.initialQuery.trim()
        ..searchField = widget.initialField;
  late final _text = TextEditingController(text: _feed.query);
  final _focus = FocusNode(debugLabel: 'book-search-input');

  @override
  void initState() {
    super.initState();
    unawaited(_feed.loadInitial());
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    _feed.dispose();
    super.dispose();
  }

  void _edited(String value) {
    if (!_text.value.composing.isCollapsed) {
      _feed.cancelScheduledSearch();
      return;
    }
    _feed.scheduleSearch(value);
  }

  Future<void> _selectField(BookSearchField field) async {
    if (_feed.searchField == field) return;
    _focus.unfocus();
    await _feed.selectSearchField(field);
  }

  @override
  Widget build(BuildContext context) => ArchiveFeaturePage(
    title: '搜索',
    code: 'LIBRARY / SEARCH',
    child: Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            22,
            MediaQuery.paddingOf(context).top +
                FrostedHeader.toolbarHeight +
                14,
            22,
            6,
          ),
          child: AppSearchField(
            inputKey: const ValueKey('book-search-input'),
            controller: _text,
            focusNode: _focus,
            hint: '搜索书名或作者',
            onChanged: _edited,
            onSubmitted: (value) {
              _feed.searchFor(value);
              _focus.unfocus();
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 4, 22, 6),
          child: AppControls.segments<BookSearchField>(
            context,
            key: const ValueKey('book-search-tabs'),
            groupValue: _feed.searchField,
            children: {
              BookSearchField.title: Text(appText(context, '书名')),
              BookSearchField.author: Text(appText(context, '作者')),
            },
            onValueChanged: (field) {
              if (field != null) unawaited(_selectField(field));
            },
          ),
        ),
        Expanded(
          child: InlineSearchResults(
            state: widget.state,
            repository: widget.repository,
            feed: _feed,
            onOpenBook: _focus.unfocus,
            emptyQueryTitle: '搜索书名或作者',
            allowBlockedTags: !widget.localOnly,
            topInset: 6,
          ),
        ),
      ],
    ),
  );
}
