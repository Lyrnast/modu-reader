import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'app_interactions.dart';
import 'app_ui.dart';
import 'book_categories.dart';
import 'book_category_edit_sheet.dart';
import 'feature_pages.dart';
import 'local_library_preferences.dart';

/// 分类的集中管理页：点行进入编辑面板，行尾开关控制是否在书架出现。
Future<void> openBookGroupManager(
  BuildContext context, {
  required LocalLibraryPreferences organization,
  required bool reduceMotion,
  Iterable<int> bookIds = const [],
  Map<String, int> Function()? categoryCounts,
}) => pushNovelPage<void>(
  context,
  BookGroupManagerPage(
    organization: organization,
    reduceMotion: reduceMotion,
    bookIds: bookIds,
    categoryCounts: categoryCounts,
  ),
  reduceMotion: reduceMotion,
);

class BookGroupManagerPage extends StatefulWidget {
  const BookGroupManagerPage({
    super.key,
    required this.organization,
    this.reduceMotion = false,
    this.bookIds = const [],
    this.categoryCounts,
  });

  final LocalLibraryPreferences organization;
  final bool reduceMotion;
  final Iterable<int> bookIds;
  final Map<String, int> Function()? categoryCounts;

  @override
  State<BookGroupManagerPage> createState() => _BookGroupManagerPageState();
}

class _BookGroupManagerPageState extends State<BookGroupManagerPage> {
  LocalLibraryPreferences get _organization => widget.organization;

  Map<String, int> _counts() {
    final counts = <String, int>{};
    for (final id in widget.bookIds) {
      final group = _organization.groupOf(id);
      counts[group] = (counts[group] ?? 0) + 1;
    }
    return counts;
  }

  void _feedback(String message, {bool error = false}) {
    if (!mounted) return;
    showNovelFeedback(
      context,
      message,
      haptic: error ? HapticCue.error : null,
      reduceMotion: widget.reduceMotion,
    );
  }

  Future<void> _openEditor([String? id]) async {
    final changed = await showBookCategoryEditor(
      context,
      organization: _organization,
      id: id,
      reduceMotion: widget.reduceMotion,
    );
    if (changed) _feedback(id == null ? '已新建分类' : '已保存分类');
  }

  Future<void> _delete(String id, String name, int count) async {
    final confirmed = await confirmNovelAction(
      context,
      title: '删除分类？',
      message: count <= 0
          ? '「$name」将从本机分类中移除。书籍和阅读进度会保留，无需重新导入。'
          : '「$name」将从本机分类中移除，其中 $count 本书会回到未分类。'
                '书籍和阅读进度会保留，无需重新导入。',
      confirmLabel: '删除分类',
      reduceMotion: widget.reduceMotion,
    );
    if (!confirmed || !mounted) return;
    await _guard(() => _organization.removeGroup(id), '已删除分类');
  }

  Future<void> _guard(Future<void> Function() action, String message) async {
    try {
      await action();
      _feedback(message);
    } catch (error) {
      _feedback(
        error is FormatException ? error.message : '分类保存失败，请重试',
        error: true,
      );
    }
  }

  /// [to] is the final index after the item was removed, as delivered by
  /// [ReorderableListView.onReorderItem].
  Future<void> _reorder(List<String> ids, int from, int to) async {
    if (to < 0 || to >= ids.length || from == to) return;
    final order = [...ids];
    order.insert(to, order.removeAt(from));
    await _guard(() => _organization.setCategoryOrder(order), '已调整分类顺序');
  }

  Future<void> _toggle(String id, String name, bool enabled) async {
    final builtin = LocalLibraryPreferences.isBuiltin(id);
    await _guard(
      () => builtin
          ? _organization.setBuiltinEnabled(id, enabled)
          : _organization.setGroupVisible(id, enabled),
      enabled ? '已启用「$name」' : '已停用「$name」',
    );
  }

  Future<void> _openActions(BuildContext anchor) async {
    final action = await showGlassMenu<String>(
      context: anchor,
      reduceMotion: widget.reduceMotion,
      builder: (menu) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GlassMenuItem(
            label: '新建分类',
            icon: CupertinoIcons.add,
            onPressed: () => Navigator.pop(menu, 'new'),
          ),
        ],
      ),
    );
    if (!mounted || action != 'new') return;
    await _openEditor();
  }

  Future<void> _openGroupMenu(
    BuildContext anchor,
    String id,
    String name,
    int count,
  ) async {
    final action = await showGlassMenu<String>(
      context: anchor,
      reduceMotion: widget.reduceMotion,
      builder: (menu) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GlassMenuItem(
            label: '编辑分类',
            icon: CupertinoIcons.pencil,
            onPressed: () => Navigator.pop(menu, 'edit'),
          ),
          GlassMenuItem(
            order: 1,
            label: '删除分类',
            icon: CupertinoIcons.trash,
            onPressed: () => Navigator.pop(menu, 'delete'),
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'edit':
        await _openEditor(id);
      case 'delete':
        await _delete(id, name, count);
    }
  }

  @override
  Widget build(BuildContext context) => ArchiveFeaturePage(
    title: '分类管理',
    code: 'LIBRARY / CATEGORIES',
    actions: [
      GlassMenuAnchor(
        child: Builder(
          builder: (anchor) => GlassIconButton(
            key: const ValueKey('group-manager-actions'),
            icon: CupertinoIcons.ellipsis,
            label: '分类操作',
            onPressed: () => _openActions(anchor),
          ),
        ),
      ),
    ],
    child: AnimatedBuilder(
      animation: _organization,
      builder: (context, _) {
        final counts = {
          ..._counts(),
          LocalLibraryPreferences.all: widget.bookIds.length,
          ...?widget.categoryCounts?.call(),
        };
        final ids = _organization.orderedCategories.skip(1).toList();
        return ReorderableListView.builder(
          key: const ValueKey('group-manager-list'),
          padding: featurePadding(context),
          header: _groupRow(
            context,
            LocalLibraryPreferences.all,
            counts[LocalLibraryPreferences.all] ?? 0,
          ),
          buildDefaultDragHandles: false,
          itemCount: ids.length,
          onReorderItem: (from, to) => _reorder(ids, from, to),
          proxyDecorator: (child, _, _) =>
              Material(type: MaterialType.transparency, child: child),
          itemBuilder: (context, index) {
            final id = ids[index];
            return _groupRow(context, id, counts[id] ?? 0, index: index);
          },
        );
      },
    ),
  );

  Widget _groupRow(BuildContext context, String id, int count, {int? index}) {
    final name = _organization.nameOf(id);
    final builtin = LocalLibraryPreferences.isBuiltin(id);
    final editable = !builtin;
    final enabled = _organization.isCategoryEnabled(id);
    final cover = editable ? _organization.categoryCover(id) : null;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final sort = editable ? _organization.categorySort(id) : null;
    return Padding(
      key: ValueKey('group-row-$id'),
      padding: const EdgeInsets.only(bottom: 14),
      child: GlassMenuAnchor(
        child: Builder(
          builder: (anchor) => ContentPanel(
            onTap: () => _openEditor(id),
            child: Row(
              children: [
                if (index != null)
                  ArchiveReorderHandle(
                    key: ValueKey('group-drag-$id'),
                    index: index,
                    label: '拖动调整「$name」的顺序',
                  ),
                if (cover != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: CategoryCoverImage(
                      key: ValueKey('group-cover-$id'),
                      cover: cover,
                    ),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppText(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 5),
                      AppText(
                        [
                          enabled ? '$count 本' : '$count 本 · 已停用',
                          if (sort != null)
                            '默认排序 · ${categorySortLabels[sort]}',
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.4,
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                AppControls.toggle(
                  context,
                  key: ValueKey('group-toggle-$id'),
                  value: enabled,
                  onChanged: (value) => _toggle(id, name, value),
                ),
                if (!builtin) ...[
                  const SizedBox(width: 2),
                  GlassMenuAnchor(
                    child: Builder(
                      builder: (anchor) => CompactRowMenuButton(
                        key: ValueKey('group-menu-$id'),
                        label: '$name 分类操作',
                        onPressed: () =>
                            _openGroupMenu(anchor, id, name, count),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
