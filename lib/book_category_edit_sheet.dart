import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'app_interactions.dart';
import 'app_ui.dart';
import 'book_categories.dart';
import 'book_documents.dart';
import 'book_shelf_content_preferences.dart';
import 'local_library_preferences.dart';
import 'personal_covers.dart';
import 'personal_images.dart';

/// 分类默认排序的可选项；顺序即菜单展示顺序。
const categorySortLabels = <BookShelfContentSort, String>{
  BookShelfContentSort.original: '原始顺序',
  BookShelfContentSort.recentRead: '最近阅读',
  BookShelfContentSort.recentAdded: '最近添加',
  BookShelfContentSort.title: '书名',
};

/// 打开分类编辑面板：新建、改名、封面、默认排序与显示开关都在这一层完成。
Future<bool> showBookCategoryEditor(
  BuildContext context, {
  required LocalLibraryPreferences organization,
  String? id,
  bool reduceMotion = false,
}) async =>
    await showJellySheet<bool>(
      context: context,
      reduceMotion: reduceMotion,
      heightFactor: .86,
      builder: (_) =>
          BookCategoryEditorSheet(organization: organization, id: id),
    ) ??
    false;

class BookCategoryEditorSheet extends StatefulWidget {
  const BookCategoryEditorSheet({
    super.key,
    required this.organization,
    this.id,
  });

  final LocalLibraryPreferences organization;
  final String? id;

  @override
  State<BookCategoryEditorSheet> createState() =>
      _BookCategoryEditorSheetState();
}

class _BookCategoryEditorSheetState extends State<BookCategoryEditorSheet> {
  LocalLibraryPreferences get _organization => widget.organization;
  bool get _creating => widget.id == null;
  bool get _builtin =>
      widget.id != null && LocalLibraryPreferences.isBuiltin(widget.id!);

  late final TextEditingController _name = TextEditingController(
    text: _creating ? '' : _organization.nameOf(widget.id!),
  );
  late String? _cover = _creating
      ? null
      : _organization.categoryCover(widget.id!);
  Uint8List? _localBytes;
  late BookShelfContentSort? _sort = _creating
      ? null
      : _organization.categorySort(widget.id!);
  late bool _enabled = _creating
      ? true
      : _organization.isCategoryEnabled(widget.id!);
  bool _busy = false;

  bool get _reduceMotion => MediaQuery.disableAnimationsOf(context);

  @override
  void initState() {
    super.initState();
    final cover = _cover;
    if (cover != null && PersonalCovers.keyOf(cover) != null) {
      _localBytes = PersonalCovers.shared.peek(PersonalCovers.keyOf(cover)!);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _feedback(String message) {
    if (!mounted) return;
    showNovelFeedback(context, message);
  }

  String get _title => _creating
      ? '新建分类'
      : _builtin
      ? '「${_organization.nameOf(widget.id!)}」'
      : '编辑分类';

  Future<void> _openCoverMenu(BuildContext anchor) async {
    final action = await showGlassMenu<String>(
      context: anchor,
      reduceMotion: _reduceMotion,
      builder: (menu) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GlassMenuItem(
            label: '从相册选择',
            icon: CupertinoIcons.photo,
            onPressed: () => Navigator.pop(menu, 'pick'),
          ),
          GlassMenuItem(
            order: 1,
            label: '使用图片地址',
            icon: CupertinoIcons.link,
            onPressed: () => Navigator.pop(menu, 'url'),
          ),
          if (_cover != null)
            GlassMenuItem(
              order: 2,
              label: '清除封面',
              icon: CupertinoIcons.trash,
              onPressed: () => Navigator.pop(menu, 'clear'),
            ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'pick':
        await _pickLocalCover();
      case 'url':
        await _useCoverUrl();
      case 'clear':
        setState(() {
          _cover = null;
          _localBytes = null;
        });
    }
  }

  Future<void> _pickLocalCover() async {
    final documents = BookDocuments();
    final selection = await documents.pickImage();
    if (selection == null) return;
    try {
      final bytes = await preparePersonalImage(selection.path!, cover: true);
      final key = await PersonalCovers.shared.save(bytes);
      if (!mounted) return;
      setState(() {
        _cover = PersonalCovers.urlOf(key);
        _localBytes = bytes;
      });
    } catch (_) {
      _feedback('图片读取失败，请换一张');
    } finally {
      await documents.releaseBooks([selection]);
    }
  }

  Future<void> _useCoverUrl() async {
    var value = _cover?.startsWith('http') == true ? _cover! : '';
    final result = await showJellySheet<String>(
      context: context,
      reduceMotion: _reduceMotion,
      builder: (sheet) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        children: [
          const ArchiveSection(title: '图片地址', code: 'LIBRARY / COVER'),
          const SizedBox(height: 16),
          TextField(
            autofocus: true,
            maxLength: 2048,
            keyboardType: TextInputType.url,
            controller: TextEditingController(text: value),
            decoration: const InputDecoration(labelText: 'HTTP 或 HTTPS 图片地址'),
            onChanged: (text) => value = text.trim(),
          ),
          GlassTextButton(
            onPressed: () {
              final text = value;
              if (!text.startsWith('http://') && !text.startsWith('https://')) {
                _feedback('需要 http(s) 图片地址');
                return;
              }
              Navigator.pop(sheet, text);
            },
            child: const AppText('使用这张图片'),
          ),
        ],
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _cover = result;
      _localBytes = null;
    });
  }

  Future<void> _chooseSort(BuildContext anchor) async {
    final current = _sort;
    final action = await showGlassMenu<String>(
      context: anchor,
      reduceMotion: _reduceMotion,
      builder: (menu) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GlassMenuItem(
            label: '跟随书架',
            selected: current == null,
            icon: CupertinoIcons.arrow_uturn_left,
            onPressed: () => Navigator.pop(menu, 'follow'),
          ),
          for (final (index, entry) in categorySortLabels.entries.indexed)
            GlassMenuItem(
              order: index + 1,
              label: entry.value,
              selected: current == entry.key,
              icon: CupertinoIcons.sort_down,
              onPressed: () => Navigator.pop(menu, entry.key.name),
            ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    setState(() {
      _sort = action == 'follow'
          ? null
          : BookShelfContentSort.values.firstWhere(
              (sort) => sort.name == action,
              orElse: () => BookShelfContentSort.recentRead,
            );
    });
  }

  Future<void> _save() async {
    if (_builtin) {
      try {
        await _organization.setBuiltinEnabled(widget.id!, _enabled);
        if (mounted) Navigator.pop(context, true);
      } catch (error) {
        _fail(error);
      }
      return;
    }
    final name = _name.text.trim();
    if (name.isEmpty || name.length > 30) {
      _feedback('分类名称需要 1～30 个字');
      return;
    }
    setState(() => _busy = true);
    try {
      var id = widget.id;
      if (id == null) {
        id = await _organization.addGroup(name);
      } else if (_organization.nameOf(id) != name) {
        await _organization.renameGroup(id, name);
      }
      if ((_organization.categoryCover(id) ?? '') != (_cover ?? '')) {
        await _organization.setCategoryCover(id, _cover);
      }
      if (_organization.categorySort(id) != _sort) {
        await _organization.setCategorySort(id, _sort);
      }
      if (_organization.isGroupVisible(id) != _enabled) {
        await _organization.setGroupVisible(id, _enabled);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      _fail(error);
    }
  }

  void _fail(Object error) {
    if (!mounted) return;
    setState(() => _busy = false);
    _feedback(error is FormatException ? error.message : '分类保存失败，请重试');
  }

  Widget _coverRow(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      children: [
        CategoryCoverImage(
          key: const ValueKey('category-editor-cover'),
          cover: _cover,
          bytes: _localBytes,
          width: 48,
          height: 64,
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              AppText(
                _cover == null ? '未设置封面' : '已设置封面',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              AppText(
                _cover == null ? '未设置时显示分类图标' : '可换成本机图片或图片地址',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, height: 1.3, color: muted),
              ),
            ],
          ),
        ),
        GlassMenuAnchor(
          child: Builder(
            builder: (anchor) => GlassTextButton(
              key: const ValueKey('category-editor-cover-action'),
              compact: true,
              onPressed: _busy ? null : () => _openCoverMenu(anchor),
              child: const AppText('更换'),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ArchiveSection(title: _title, code: 'LIBRARY / CATEGORY'),
        const SizedBox(height: 18),
        if (!_builtin) ...[
          CupertinoTextField(
            key: const ValueKey('category-editor-name'),
            controller: _name,
            enabled: !_busy,
            placeholder: '分类名称',
            maxLength: 30,
            padding: const EdgeInsets.all(14),
          ),
          const SizedBox(height: 6),
        ],
        if (!_builtin) ...[
          _coverRow(context),
          const SizedBox(height: 10),
          GlassMenuAnchor(
            child: Builder(
              builder: (anchor) => GlassTextButton(
                key: const ValueKey('category-editor-sort'),
                onPressed: _busy ? null : () => _chooseSort(anchor),
                child: Row(
                  children: [
                    Expanded(
                      child: AppText(
                        _sort == null
                            ? '默认排序 · 跟随书架'
                            : '默认排序 · ${categorySortLabels[_sort]}',
                      ),
                    ),
                    const ArchiveIcon(CupertinoIcons.chevron_down, size: 12),
                  ],
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AppText(
                    '在书架中显示',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  AppText(
                    '关闭后分类不再出现在筛选与整理入口，书籍不受影响',
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.3,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            AppControls.toggle(
              context,
              key: const ValueKey('category-editor-enabled'),
              value: _enabled,
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _enabled = value),
            ),
          ],
        ),
        const SizedBox(height: 22),
        GlassPillButton(
          key: const ValueKey('category-editor-save'),
          icon: CupertinoIcons.checkmark,
          label: _creating ? '新建分类' : '保存分类',
          loading: _busy,
          onPressed: _busy ? null : _save,
        ),
      ],
    ),
  );
}
