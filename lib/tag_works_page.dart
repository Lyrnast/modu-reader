import 'dart:async';

import 'package:flutter/cupertino.dart';

import 'app_ui.dart';
import 'blocked_tags_controls.dart';
import 'book_collection_layout.dart';
import 'book_search.dart';
import 'catalog.dart';
import 'feature_pages.dart' show ArchiveFeaturePage;
import 'library_state.dart';
import 'novel_feed_controller.dart';
import 'pages.dart' show NovelRow, FeedRefresh, FeedFooter, openDetail;

class TagWorksPage extends StatefulWidget {
  const TagWorksPage({
    super.key,
    required this.tag,
    required this.repository,
    required this.state,
  });

  final String tag;
  final NovelRepository repository;
  final LibraryState state;

  @override
  State<TagWorksPage> createState() => _TagWorksPageState();
}

class _TagWorksPageState extends State<TagWorksPage> {
  late final _feed =
      NovelFeedController(widget.repository, search: true, initialItems: 20)
        ..query = widget.tag
        ..searchField = BookSearchField.tags;

  @override
  void initState() {
    super.initState();
    widget.state.blockedTagsChanges.addListener(_blockedTagsChanged);
    _blockedTagsChanged();
    unawaited(_feed.loadInitial());
  }

  void _blockedTagsChanged() => _feed.setBlockedTags(widget.state.blockedTags);

  @override
  void dispose() {
    widget.state.blockedTagsChanges.removeListener(_blockedTagsChanged);
    _feed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ArchiveFeaturePage(
    title: '标签书单',
    code: 'TAGS / CATALOGUE',
    child: AnimatedBuilder(
      animation: _feed,
      builder: (context, _) {
        if (_feed.items.isEmpty && _feed.error != null) {
          return ContentNotice(
            icon: CupertinoIcons.wifi_exclamationmark,
            title: '书籍加载失败',
            message: _feed.failureMessage,
            onRetry: _feed.retry,
            secondaryAction: BlockedTagsButton(
              state: widget.state,
              feed: _feed,
            ),
          );
        }
        return LoadedContentSequence(
          generation: _feed.resultReplacesRetained
              ? null
              : _feed.resultRevision,
          firstIndex: _feed.resultStartIndex == 0
              ? 0
              : _feed.resultStartIndex + 1,
          child: NotificationListener<ScrollNotification>(
            onNotification: (notice) {
              if (notice.depth == 0 &&
                  _feed.items.isNotEmpty &&
                  notice.metrics.extentAfter < 400 &&
                  !_feed.loading &&
                  _feed.hasMore &&
                  _feed.error == null) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _feed.loadMore();
                });
              }
              return false;
            },
            child: FeedRefresh(
              feed: _feed,
              child: CustomScrollView(
                key: PageStorageKey('tag-works-${widget.tag}'),
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      24,
                      MediaQuery.paddingOf(context).top +
                          FrostedHeader.toolbarHeight +
                          20,
                      24,
                      18,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          sectionHeader(
                            context,
                            widget.tag,
                            _feed.tagProgressLabel ??
                                (_feed.hasBlockedTags ||
                                        _feed.totalItems == null
                                    ? '已显示 ${_feed.items.length} 本书'
                                    : '${_feed.totalItems} 本书'),
                            code: 'TAGS / WORKS',
                          ),
                          BlockedTagsButton(
                            key: const ValueKey('tag-blocked-tags-manage'),
                            state: widget.state,
                            feed: _feed,
                            compact: true,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_feed.items.isEmpty && _feed.loading)
                    const SliverPadding(
                      padding: EdgeInsets.symmetric(horizontal: 24),
                      sliver: SliverToBoxAdapter(
                        child: BookCollectionSkeleton(rows: 5),
                      ),
                    ),
                  if (_feed.items.isEmpty && !_feed.loading)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: ContentNotice(
                        icon: CupertinoIcons.book,
                        title: _feed.blockedItemCount > 0
                            ? '当前书籍已被标签屏蔽'
                            : '暂未找到这个标签的书籍',
                        secondaryAction: _feed.blockedItemCount == 0
                            ? null
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  BlockedTagsButton(
                                    state: widget.state,
                                    feed: _feed,
                                    label: '管理屏蔽标签',
                                  ),
                                  if (_feed.hasMore)
                                    GlassTextButton(
                                      key: const ValueKey(
                                        'tag-blocked-tags-more',
                                      ),
                                      onPressed: _feed.loadMore,
                                      child: const AppText('继续加载'),
                                    ),
                                ],
                              ),
                      ),
                    ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    sliver: BookCollectionSliver(
                      itemCount: _feed.items.length,
                      itemBuilder: (context, i) {
                        final book = _feed.items[i],
                            tag = CoverHeroTag(context, book.id);
                        return LoadedContentItem(
                          key: ValueKey(book.id),
                          index: i + 1,
                          placeholder: const BookRowSkeleton(),
                          child: NovelRow(
                            novel: book,
                            coverHeroTag: tag,
                            onTap: () => openDetail(
                              context,
                              book,
                              widget.state,
                              widget.repository,
                              coverHeroTag: tag,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.only(
                      bottom: MediaQuery.paddingOf(context).bottom + 32,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: _feed.items.isEmpty && _feed.blockedItemCount > 0
                          ? const SizedBox.shrink()
                          : FeedFooter(feed: _feed),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}
