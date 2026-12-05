import 'dart:convert';

import 'package:archive/archive.dart';

import 'book_sources/book_source_store.dart';
import 'book_shelf_content_preferences.dart';
import 'dict_rules/dict_rule.dart';
import 'dict_rules/dict_rule_store.dart';
import 'local_library_preferences.dart';
import 'replace_rules/replace_rule_store.dart';
import 'txt_toc_rules/txt_toc_rule_store.dart';

/// 一个 Legado 备份 zip 的导入结果。
class LegadoBackupReport {
  const LegadoBackupReport({
    required this.imported,
    required this.skipped,
    this.failed = const [],
  });

  /// 类别 → 成功写入的条数（新增 + 更新）。
  final Map<String, int> imported;

  /// 备份里存在、但本轮不导入的文件与原因。
  final List<String> skipped;

  /// 尝试导入但被拒绝的条目说明。
  final List<String> failed;

  int get total => imported.values.fold(0, (sum, value) => sum + value);

  /// 面向用户的摘要，可直接放进反馈条或报告页。
  String get summary {
    if (total == 0 && failed.isEmpty) return '备份里没有可导入的规则';
    final parts = [
      for (final entry in imported.entries)
        if (entry.value > 0) '${entry.key} ${entry.value} 条',
    ];
    final text = parts.isEmpty ? '未写入新的规则' : '已导入 ${parts.join('、')}';
    return failed.isEmpty ? text : '$text；${failed.length} 条被跳过';
  }
}

/// Legado 备份里支持的文件名与展示名。顺序即报告顺序。
const legadoBackupFiles = <String, String>{
  'bookSource.json': '书源',
  'replaceRule.json': '替换净化',
  'dictRule.json': '字典规则',
  'txtTocRule.json': 'TXT 目录规则',
  'bookGroup.json': '分组',
};

/// 备份里存在但暂不导入的文件名与原因。
const _unsupportedBackupFiles = <String, String>{
  'bookshelf.json': '书目与阅读进度需要按书源重新匹配，暂不导入',
  'bookmark.json': '书签依赖书目匹配，暂不导入',
  'bookMarking.json': '划线依赖书目匹配，暂不导入',
  'readRecord.json': '阅读记录依赖书目匹配，暂不导入',
  'readRecordDetail.json': '阅读记录明细依赖书目匹配，暂不导入',
  'readRecordSession.json': '阅读时段依赖书目匹配，暂不导入',
  'bookSeries.json': '系列信息依赖书目匹配，暂不导入',
  'rssSources.json': '订阅源请在订阅页导入',
  'rssStar.json': '订阅收藏依赖订阅源匹配，暂不导入',
  'httpTTS.json': '在线语音接口不在此备份导入范围',
  'httpTtsVoices.json': '在线音色不在此备份导入范围',
  'highlightRule.json': '高亮规则尚未在阅读器实现',
  'highlightTagRule.json': '标签高亮规则尚未在阅读器实现',
  'tagGroupRule.json': '分组标签规则尚未在阅读器实现',
  'homepageModules.json': '首页模块不在此备份导入范围',
  'homepageCustomSets.json': '首页自定义不在此备份导入范围',
  'keyboardAssists.json': '键盘辅助不在此备份导入范围',
  'searchHistory.json': '搜索历史不在此备份导入范围',
  'servers.json': 'Web 服务配置不在此备份导入范围',
  'sourceSub.json': '订阅索引不在此备份导入范围',
};

final Map<String, String> _unsupportedLower = {
  for (final entry in _unsupportedBackupFiles.entries)
    entry.key.toLowerCase(): entry.value,
};

/// 读取备份 zip 里实际存在的条目名（小写 basename → 原始条目）。
Map<String, ArchiveFile> legadoBackupEntries(List<int> bytes) {
  final archive = ZipDecoder().decodeBytes(bytes, verify: true);
  final entries = <String, ArchiveFile>{};
  for (final file in archive.files) {
    if (!file.isFile) continue;
    final base = file.name.split('/').last.toLowerCase();
    entries.putIfAbsent(base, () => file);
  }
  return entries;
}

/// 把 Legado 备份 zip 里能安全映射的部分导入到本机规则库。
///
/// 只处理规则类数据（书源、净化、字典、TXT 目录）；书目、进度、书签等依赖
/// 书源匹配的数据会出现在报告的 [LegadoBackupReport.skipped] 里。
Future<LegadoBackupReport> importLegadoBackup({
  required List<int> bytes,
  required BookSourceStore bookSources,
  required ReplaceRuleStore replaceRules,
  required DictRuleStore dictRules,
  required TxtTocRuleStore txtTocRules,
  LocalLibraryPreferences? organization,
}) async {
  final Map<String, ArchiveFile> entries;
  try {
    entries = legadoBackupEntries(bytes);
  } catch (error) {
    throw FormatException('无法读取备份文件：$error');
  }
  final supportedNames = {
    for (final name in legadoBackupFiles.keys) name.toLowerCase(),
  };
  if (!entries.keys.any(supportedNames.contains)) {
    throw const FormatException('备份里没有找到 Legado 规则文件');
  }
  final imported = <String, int>{};
  final skipped = <String>[];
  final failed = <String>[];

  String textOf(ArchiveFile file) =>
      utf8.decode(file.content, allowMalformed: true);

  final bookSourceFile = entries['booksource.json'];
  if (bookSourceFile != null) {
    try {
      final result = await bookSources.importText(textOf(bookSourceFile));
      imported[legadoBackupFiles['bookSource.json']!] = result.total;
      if (result.skipped > 0) {
        failed.add('书源 ${result.skipped} 条格式不符，已跳过');
      }
    } on FormatException catch (error) {
      failed.add('书源导入失败：${error.message}');
    }
  }

  final replaceFile = entries['replacerule.json'];
  if (replaceFile != null) {
    try {
      final result = await replaceRules.importText(textOf(replaceFile));
      imported[legadoBackupFiles['replaceRule.json']!] =
          result.added + result.updated;
      if (result.skipped > 0) {
        failed.add('替换规则 ${result.skipped} 条格式不符，已跳过');
      }
    } on FormatException catch (error) {
      failed.add('替换规则导入失败：${error.message}');
    }
  }

  final tocFile = entries['txttocrule.json'];
  if (tocFile != null) {
    try {
      final result = await txtTocRules.importText(textOf(tocFile));
      imported[legadoBackupFiles['txtTocRule.json']!] =
          result.added + result.updated;
      if (result.skipped > 0) {
        failed.add('TXT 目录规则 ${result.skipped} 条格式不符，已跳过');
      }
    } on FormatException catch (error) {
      failed.add('TXT 目录规则导入失败：${error.message}');
    }
  }

  final dictFile = entries['dictrule.json'];
  if (dictFile != null) {
    var written = 0;
    for (final rule in parseLegadoDictRules(textOf(dictFile))) {
      final error = rule.validationError;
      if (error != null) {
        failed.add('字典规则「${rule.name}」：$error');
        continue;
      }
      try {
        await dictRules.add(rule);
        written++;
      } on FormatException catch (error) {
        failed.add('字典规则「${rule.name}」：${error.message}');
      }
    }
    imported[legadoBackupFiles['dictRule.json']!] = written;
  }

  final groupFile = entries['bookgroup.json'];
  if (groupFile != null) {
    if (organization == null) {
      skipped.add('bookGroup.json：当前还没有可写入的分类库');
    } else {
      try {
        final written = await importLegadoGroups(
          parseLegadoGroups(textOf(groupFile)),
          organization,
        );
        imported[legadoBackupFiles['bookGroup.json']!] = written;
      } on FormatException catch (error) {
        failed.add('分组导入失败：${error.message}');
      }
    }
  }

  for (final entry in entries.entries) {
    if (supportedNames.contains(entry.key)) continue;
    final reason = _unsupportedLower[entry.key];
    if (reason != null) skipped.add('${entry.key}：$reason');
  }
  return LegadoBackupReport(
    imported: Map.unmodifiable(imported),
    skipped: List.unmodifiable(skipped),
    failed: List.unmodifiable(failed),
  );
}

/// 解析 `dictRule.json`：Legado 写成数组，也允许包一层 `dictRules`。
List<DictRule> parseLegadoDictRules(String text) {
  final Object? decoded;
  try {
    decoded = jsonDecode(text.trim().replaceFirst('\uFEFF', ''));
  } on FormatException {
    throw const FormatException('字典规则不是有效的 JSON');
  }
  final List<Object?> values;
  if (decoded is List) {
    values = decoded;
  } else if (decoded is Map) {
    final nested = decoded['dictRules'] ?? decoded['data'];
    values = nested is List ? nested : [decoded];
  } else {
    throw const FormatException('字典规则格式有误');
  }
  final rules = <DictRule>[];
  for (final value in values) {
    if (value is! Map) continue;
    final name = '${value['name'] ?? ''}'.trim();
    final urlRule = '${value['urlRule'] ?? ''}'.trim();
    if (name.isEmpty || urlRule.isEmpty) continue;
    rules.add(
      DictRule(
        name: name,
        urlRule: urlRule,
        showRule: '${value['showRule'] ?? ''}',
        enabled: value['enabled'] != false,
        sortNumber: value['sortNumber'] is num
            ? (value['sortNumber'] as num).toInt()
            : 0,
      ),
    );
  }
  return rules;
}

/// Legado 分组骨架：只保留本机能复现的字段（书名归属随书目导入另议）。
typedef LegadoGroupSkeleton = ({
  int order,
  String name,
  bool show,
  BookShelfContentSort? sort,
  String? cover,
});

/// Legado `BookGroup.bookSort` 索引 → 本机排序；无法映射的（手动/综合等）返回 null。
const _legadoGroupSorts = <int, BookShelfContentSort>{
  1: BookShelfContentSort.recentRead,
  2: BookShelfContentSort.recentAdded,
  3: BookShelfContentSort.title,
};

/// 解析 `bookGroup.json`：只取自定义分组（groupId > 0），按 order 升序。
List<LegadoGroupSkeleton> parseLegadoGroups(String text) {
  final Object? decoded;
  try {
    decoded = jsonDecode(text.trim().replaceFirst('\uFEFF', ''));
  } on FormatException {
    throw const FormatException('分组数据不是有效的 JSON');
  }
  if (decoded is! List) throw const FormatException('分组数据格式有误');
  final groups = <LegadoGroupSkeleton>[];
  for (final value in decoded) {
    if (value is! Map) continue;
    final id = value['groupId'];
    if (id is! num || id <= 0) continue;
    final name = '${value['groupName'] ?? ''}'.trim();
    if (name.isEmpty || name.length > 30) continue;
    if (LocalLibraryPreferences.builtinCategories.values.contains(name)) {
      continue;
    }
    final cover = '${value['cover'] ?? ''}'.trim();
    final sortIndex = value['bookSort'] is num
        ? (value['bookSort'] as num).toInt()
        : -1;
    groups.add((
      order: value['order'] is num ? (value['order'] as num).toInt() : 0,
      name: name,
      show: value['show'] != false,
      sort: _legadoGroupSorts[sortIndex],
      cover: cover.startsWith('http://') || cover.startsWith('https://')
          ? cover
          : null,
    ));
  }
  groups.sort((a, b) => a.order.compareTo(b.order));
  return groups;
}

/// 把分组骨架写成本机分类；已存在的同名分类跳过，返回新增数量。
Future<int> importLegadoGroups(
  List<LegadoGroupSkeleton> groups,
  LocalLibraryPreferences organization,
) async {
  var added = 0;
  for (final group in groups) {
    if (organization.allGroups.values.contains(group.name)) continue;
    final String id;
    try {
      id = await organization.addGroup(group.name);
    } on FormatException {
      // 分类数量上限或名称冲突：跳过这一条，其余继续。
      continue;
    }
    if (group.sort case final sort?) {
      await organization.setCategorySort(id, sort);
    }
    if (group.cover case final cover?) {
      try {
        await organization.setCategoryCover(id, cover);
      } on FormatException {
        // 地址无效时保留无封面分类，不影响分组本身。
      }
    }
    if (!group.show) await organization.setGroupVisible(id, false);
    added++;
  }
  return added;
}
