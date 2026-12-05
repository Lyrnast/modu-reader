import 'package:flutter/material.dart';

import 'app_ui.dart';
import 'library_state.dart';

/// 批量写入标签与备注；留空表示清空该类内容。
///
/// 返回 `null` 表示取消；否则给出成功与失败的本书，由调用方决定提示文案。
Future<({int updated, int failed})?> showBookTagsSheet(
  BuildContext context, {
  required LibraryState library,
  required Iterable<int> ids,
  bool reduceMotion = false,
}) async {
  final targets = ids.toList();
  if (targets.isEmpty) return null;
  final tags = TextEditingController();
  final remark = TextEditingController();
  final result = await showJellySheet<(String, String)>(
    context: context,
    reduceMotion: reduceMotion,
    heightFactor: .5,
    builder: (sheet) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ArchiveSection(
            title: '批量设置（${targets.length} 本）',
            code: 'LIBRARY / BATCH TAGS',
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('batch-tags-field'),
            controller: tags,
            style: const TextStyle(fontSize: 14),
            decoration: const InputDecoration(
              isDense: true,
              labelText: '标签',
              hintText: '用顿号或逗号分隔；留空表示清除',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('batch-remark-field'),
            controller: remark,
            maxLines: 3,
            style: const TextStyle(fontSize: 14),
            decoration: const InputDecoration(
              isDense: true,
              labelText: '备注',
              hintText: '留空表示清除',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          GlassTextButton(
            key: const ValueKey('batch-tags-save'),
            onPressed: () => Navigator.pop(sheet, (tags.text, remark.text)),
            child: const AppText('应用到所选书籍'),
          ),
        ],
      ),
    ),
  );
  tags.dispose();
  remark.dispose();
  if (result == null) return null;
  final (rawTags, rawRemark) = result;
  final parsed = [
    for (final tag in rawTags.split(RegExp(r'[、,，;；]')))
      if (tag.trim().isNotEmpty) tag.trim(),
  ];
  var failed = 0;
  for (final id in targets) {
    final current = library.bookOverrides.overrideFor(id);
    try {
      await library.setBookOverride(
        id,
        current.copyWith(tags: parsed, remark: rawRemark.trim()),
      );
    } on FormatException {
      failed++;
    }
  }
  return (updated: targets.length - failed, failed: failed);
}
