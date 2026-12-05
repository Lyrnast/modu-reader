import 'package:flutter/cupertino.dart';

import 'app_interactions.dart';
import 'app_ui.dart';
import 'book_list_import_page.dart';
import 'bookmark_library_page.dart';
import 'book_sources/book_sources_page.dart';
import 'reading_statistics_page.dart';
import 'catalog.dart';
import 'dock_layout.dart';
import 'feature_pages.dart';
import 'library_state.dart';
import 'offline_repository.dart';
import 'pages.dart' show SettingsPage, openDetail;
import 'subscription_page.dart';
import 'ui_notifiers.dart';
import 'updates/app_updates.dart';
import 'updates/update_page.dart';

class MyPage extends StatelessWidget {
  const MyPage({
    super.key,
    required this.state,
    required this.repository,
    this.showHeader = true,
  });
  final LibraryState state;
  final NovelRepository repository;
  final bool showHeader;

  Widget buildHeader(BuildContext context) => const Align(
    alignment: Alignment.centerLeft,
    child: ArchiveMasthead(title: '我的', code: 'PERSONAL / PROFILE'),
  );

  @override
  Widget build(BuildContext context) {
    final updates = AppUpdatesScope.maybeOf(context);
    return GlassHeaderLayout(
      showHeader: showHeader,
      header: buildHeader(context),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            key: const PageStorageKey('my-page'),
            padding: featurePadding(
              context,
            ).copyWith(bottom: DockLayout.scrollPaddingOf(context)),
            children: [
              FeatureEntry(
                key: const ValueKey('my-statistics'),
                title: '统计',
                subtitle: '阅读记录、藏书与书签',
                icon: CupertinoIcons.chart_bar,
                onTap: () => pushNovelPage<void>(
                  context,
                  ReadingStatisticsPage(state: state, repository: repository),
                  reduceMotion: state.reduceMotion,
                ),
              ),
              const SizedBox(height: 14),
              ActiveListenableBuilder(
                listenable: state.bookmarkChanges,
                builder: (context) {
                  final count = libraryBookmarks(
                    state,
                    books: repository is OfflineNovelRepository
                        ? (repository as OfflineNovelRepository).local
                        : null,
                  ).length;
                  return FeatureEntry(
                    key: const ValueKey('my-bookmarks'),
                    title: '书签',
                    subtitle: count == 0 ? '收藏喜欢的句子与阅读位置' : '$count 条书签与摘录',
                    icon: CupertinoIcons.bookmark,
                    onTap: () => pushNovelPage<void>(
                      context,
                      BookmarkLibraryPage(state: state, repository: repository),
                      reduceMotion: state.reduceMotion,
                    ),
                  );
                },
              ),
              const SizedBox(height: 14),
              if (repository is OfflineNovelRepository &&
                  (repository as OfflineNovelRepository).bookSources != null)
                ActiveListenableBuilder(
                  listenable: (repository as OfflineNovelRepository)
                      .bookSources!
                      .changes,
                  builder: (context) {
                    final sources =
                        (repository as OfflineNovelRepository).bookSources!;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: FeatureEntry(
                        key: const ValueKey('my-book-sources'),
                        title: '书源',
                        subtitle: sources.sources.isEmpty
                            ? '导入阅读（Legado）格式的书源'
                            : '${sources.sources.length} 个书源 · ${sources.enabledCount} 个已启用',
                        icon: CupertinoIcons.link,
                        onTap: () => pushNovelPage<void>(
                          context,
                          BookSourcesPage(
                            library: sources,
                            books: state.knownNovels,
                            repository: repository,
                            onSourceSwitched: (previous, switched) =>
                                state.applySourceSwitch(previous, switched),
                            onOpenBook: (page, book) =>
                                openDetail(page, book, state, repository),
                          ),
                          reduceMotion: state.reduceMotion,
                        ),
                      ),
                    );
                  },
                ),
              FeatureEntry(
                key: const ValueKey('my-subscriptions'),
                title: '订阅',
                subtitle: '管理 RSS 和 Atom 订阅源',
                icon: CupertinoIcons.antenna_radiowaves_left_right,
                onTap: () => pushNovelPage<void>(
                  context,
                  SubscriptionPage(
                    reduceMotion: state.reduceMotion,
                    repository: repository,
                  ),
                  reduceMotion: state.reduceMotion,
                ),
              ),
              const SizedBox(height: 14),
              FeatureEntry(
                key: const ValueKey('my-import-book-list'),
                title: '导入书籍列表',
                subtitle: '支持 Legado / legado_md3 导出的书架 JSON',
                icon: CupertinoIcons.list_bullet,
                onTap: () => pushNovelPage<void>(
                  context,
                  BookListImportPage(state: state, repository: repository),
                  reduceMotion: state.reduceMotion,
                ),
              ),
              const SizedBox(height: 14),
              FeatureEntry(
                key: const ValueKey('my-settings'),
                title: '设置',
                subtitle: '阅读、外观、性能与本地数据',
                icon: CupertinoIcons.settings,
                onTap: () => pushNovelPage<void>(
                  context,
                  ArchiveFeaturePage(
                    title: '设置',
                    code: 'SYSTEM / PREFERENCES',
                    child: SettingsPage(
                      state: state,
                      repository: repository,
                      showHeader: false,
                    ),
                  ),
                  reduceMotion: state.reduceMotion,
                ),
              ),
              const SizedBox(height: 14),
              FeatureEntry(
                key: const ValueKey('my-about'),
                title: '关于',
                subtitle:
                    '版本 ${updates?.installed?.version ?? currentAppVersion}${updates?.available == true ? ' · 有新版本' : ''}',
                icon: CupertinoIcons.info_circle,
                onTap: () => pushNovelPage<void>(
                  context,
                  AppUpdatePage(updates: updates),
                  reduceMotion: state.reduceMotion,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
