import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'app_interactions.dart';
import 'app_ui.dart';
import 'local_library_preferences.dart';
import 'personal_covers.dart';

/// 书架分类选择器只列出已启用分类，新增与整理统一放在分类管理页。
Future<void> showBookCategories(
  BuildContext context,
  LocalLibraryPreferences organization, {
  bool shelf = false,
  String? selectedCategory,
  Map<String, int>? counts,
  bool reduceMotion = false,
}) async {
  final selected =
      selectedCategory ??
      (shelf ? organization.shelfSelected : organization.selected);
  final options = organization.pickerCategories(counts: counts);
  final result = await showJellySheet<String>(
    context: context,
    reduceMotion: reduceMotion,
    maxHeight: MediaQuery.sizeOf(context).height * .72,
    builder: (sheet) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const ArchiveSection(title: '书籍分类', code: 'LIBRARY / CATEGORIES'),
          const SizedBox(height: 16),
          for (final entry in options.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: GlassTextButton(
                selected: entry.key == selected,
                onPressed: () => Navigator.pop(sheet, entry.key),
                child: AppText(
                  counts == null
                      ? entry.value
                      : '${entry.value} · ${counts[entry.key] ?? 0} 本',
                ),
              ),
            ),
        ],
      ),
    ),
  );
  if (!context.mounted || result == null) return;
  try {
    if (shelf) {
      await organization.select(result, shelf: true);
    } else {
      await organization.selectLocalCategory(result);
    }
  } catch (e) {
    if (context.mounted) {
      showNovelFeedback(
        context,
        e is FormatException ? e.message : '分类保存失败，请重试',
      );
    }
  }
}

/// 分类封面：支持图片地址与 `wenku-cover:` 本机图片，缺图时回退到占位图标。
class CategoryCoverImage extends StatelessWidget {
  const CategoryCoverImage({
    super.key,
    required this.cover,
    this.bytes,
    this.width = 30,
    this.height = 42,
    this.radius = 6,
  });

  final String? cover;

  /// 刚选中的本机图片，优先于磁盘读取。
  final Uint8List? bytes;
  final double width, height, radius;

  Widget _clip(Widget child) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: SizedBox(width: width, height: height, child: child),
  );

  Widget _placeholder(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .06),
    ),
    child: Center(
      child: ArchiveIcon(
        CupertinoIcons.folder,
        size: 14,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final value = cover;
    if (value == null || value.isEmpty) return _placeholder(context);
    final key = PersonalCovers.keyOf(value);
    if (key != null) {
      final cached = bytes ?? PersonalCovers.shared.peek(key);
      if (cached != null) {
        return _clip(Image.memory(cached, fit: BoxFit.cover));
      }
      return FutureBuilder<Uint8List>(
        future: PersonalCovers.shared.read(key),
        builder: (context, snapshot) => snapshot.hasData
            ? _clip(Image.memory(snapshot.data!, fit: BoxFit.cover))
            : _placeholder(context),
      );
    }
    return _clip(
      Image.network(
        value,
        fit: BoxFit.cover,
        errorBuilder: (context, _, _) => _placeholder(context),
      ),
    );
  }
}

Future<String?> chooseBookCategory(
  BuildContext context,
  LocalLibraryPreferences organization, {
  int? bookId,
  Iterable<int>? bookIds,
  Map<String, int>? counts,
  bool reduceMotion = false,
}) async {
  final ids = bookIds?.toSet() ?? {?bookId};
  final current = ids.map(organization.groupOf).toSet();
  final result = await showJellySheet<String>(
    context: context,
    reduceMotion: reduceMotion,
    heightFactor: .6,
    builder: (sheet) => ListView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      children: [
        const ArchiveSection(title: '移至分类', code: 'LIBRARY / ORGANIZE'),
        const SizedBox(height: 16),
        for (final entry in organization.allBookCategories.entries)
          GlassTextButton(
            selected: current.length == 1 && current.single == entry.key,
            onPressed: () => Navigator.pop(sheet, entry.key),
            child: AppText(
              counts == null
                  ? entry.value
                  : '${entry.value} · ${counts[entry.key] ?? 0} 本',
            ),
          ),
      ],
    ),
  );
  return result;
}

class BookCategoryNameSheet extends StatefulWidget {
  const BookCategoryNameSheet({super.key, required this.organization, this.id});
  final LocalLibraryPreferences organization;
  final String? id;
  @override
  State<BookCategoryNameSheet> createState() => _BookCategoryNameSheetState();
}

class _BookCategoryNameSheetState extends State<BookCategoryNameSheet> {
  late final text = TextEditingController(
    text: widget.id == null ? '' : widget.organization.allGroups[widget.id],
  );
  bool busy = false;
  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> save() async {
    setState(() => busy = true);
    try {
      if (widget.id == null) {
        await widget.organization.addGroup(text.text);
      } else {
        await widget.organization.renameGroup(widget.id!, text.text);
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => busy = false);
        showNovelFeedback(context, e is FormatException ? e.message : '分类保存失败');
      }
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ArchiveSection(
          title: widget.id == null ? '新建分类' : '重命名分类',
          code: 'LIBRARY / CATEGORY',
        ),
        const SizedBox(height: 20),
        CupertinoTextField(
          onTap: () => AppHaptics.play(context, HapticCue.selection),
          onSubmitted: (_) => AppHaptics.play(context, HapticCue.action),
          controller: text,
          enabled: !busy,
          placeholder: appText(context, '分类名称'),
          maxLength: 30,
          padding: const EdgeInsets.all(16),
          style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
        ),
        const SizedBox(height: 18),
        GlassPillButton(
          icon: CupertinoIcons.checkmark,
          label: '保存分类',
          onPressed: busy ? null : save,
        ),
      ],
    ),
  );
}
