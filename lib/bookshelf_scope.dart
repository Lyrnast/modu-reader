import 'library_state.dart';
import 'offline_repository.dart';
import 'local_library_preferences.dart';
import 'catalog.dart';
import 'pending_book.dart';

/// The shelf contains saved books and, when merged, imported originals.
/// Cached trial chapters provide offline availability, never membership.
Set<int> bookshelfIds(
  LibraryState state,
  OfflineNovelRepository? offline, {
  bool readableOnly = false,
  bool filterSource = true,
  bool filterCategory = true,
}) =>
    {
          for (final id in state.shelf)
            if (!readableOnly || offline?.availableOffline(id) == true) id,
          if (state.combinedShelf)
            ...?offline?.local?.books.map((book) => book.id),
        }
        .where(
          (id) =>
              state.localBookVisible(id) &&
              (!filterSource || bookshelfMatchesSource(id, state, offline)) &&
              (!filterCategory ||
                  bookshelfMatchesCategory(
                    id,
                    state,
                    book:
                        offline?.local?.book(id) ??
                        offline?.cache.book(id)?.novel,
                  )),
        )
        .toSet();

bool bookshelfMatchesCategory(
  int id,
  LibraryState state, {
  Novel? book,
  String? category,
}) {
  final selected = category ?? state.organization.shelfSelected;
  if (LocalLibraryPreferences.categoryTag(selected) case final tag?) {
    return state.bookOverrides.tagsOf(id).contains(tag);
  }
  if (LocalLibraryPreferences.categoryAuthor(selected) case final author?) {
    return LocalLibraryPreferences.authorName(
          (book ?? state.cachedNovel(id))?.author ?? '',
        ) ==
        author;
  }
  if (selected == LocalLibraryPreferences.all) return true;
  final assigned = state.organization.groupOf(id);
  if (LocalLibraryPreferences.isReadingFilter(assigned)) {
    return assigned == selected;
  }
  switch (selected) {
    case LocalLibraryPreferences.unread:
      return !state.hasRead(id);
    case LocalLibraryPreferences.reading:
      return state.hasRead(id) && !_finishedCategory(id, state, book);
    case LocalLibraryPreferences.finished:
      return _finishedCategory(id, state, book);
  }
  return assigned == selected;
}

bool _finishedCategory(int id, LibraryState state, Novel? book) {
  final target = book ?? state.cachedNovel(id);
  return target != null && state.finishedReading(target);
}

/// 内置分类与自定义分组的本数统计，供分类管理页显示。
Map<String, int> countShelfCategories(
  Iterable<int> ids,
  LibraryState state, {
  Novel? Function(int id)? bookOf,
}) {
  final counts = <String, int>{
    for (final id in LocalLibraryPreferences.builtinCategories.keys) id: 0,
  };
  for (final id in ids) {
    final book = bookOf?.call(id) ?? state.cachedNovel(id);
    for (final category in LocalLibraryPreferences.builtinCategories.keys) {
      // 未分类由下方按归类统计，避免重复计数。
      if (category == LocalLibraryPreferences.unfiled) continue;
      if (bookshelfMatchesCategory(id, state, book: book, category: category)) {
        counts[category] = counts[category]! + 1;
      }
    }
    final group = state.organization.groupOf(id);
    if (group == LocalLibraryPreferences.unfiled) {
      counts[group] = (counts[group] ?? 0) + 1;
    } else if (!LocalLibraryPreferences.isBuiltin(group)) {
      counts[group] = (counts[group] ?? 0) + 1;
    }
  }
  return counts;
}

bool bookshelfMatchesSource(
  int id,
  LibraryState state,
  OfflineNovelRepository? offline, {
  String? source,
}) {
  if (!state.combinedShelf) return true;
  final selected = source ?? state.shelfSourceFilter;
  if (isPendingBook(id)) return selected == 'all';
  final local = offline?.local?.book(id) != null;
  return switch (selected) {
    'local' => local,
    'cached' => !local && offline?.availableOffline(id) == true,
    'online' => !local && state.contains(id),
    _ => true,
  };
}

String bookshelfSource(int id, OfflineNovelRepository? offline) {
  if (isPendingBook(id)) return '待匹配';
  if (offline?.local?.book(id) != null) return '本地';
  return offline?.availableOffline(id) == true ? '缓存' : '在线';
}
