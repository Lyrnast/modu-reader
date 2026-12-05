import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'book_sources/book_source_store.dart';
import 'dict_rules/dict_rule_store.dart';
import 'replace_rules/replace_rule_store.dart';
import 'txt_toc_rules/txt_toc_rule_store.dart';

/// 把本机规则导出成 Legado 能直接导入的备份 zip。
///
/// 只导出规则类数据（书源、替换净化、字典规则、TXT 目录规则），文件名与
/// Legado `Backup.kt` 一致；书目、进度、书签依赖书源匹配，不在导出范围。
class LegadoBackupArchive {
  const LegadoBackupArchive(this.files);

  /// 文件名 → JSON 文本，顺序即写入顺序。
  final Map<String, String> files;

  int get totalEntries => files.length;

  /// 打包成 zip 字节；调用方负责写文件或分享。
  Uint8List encode() {
    final archive = Archive();
    for (final entry in files.entries) {
      final bytes = utf8.encode(entry.value);
      archive.addFile(ArchiveFile(entry.key, bytes.length, bytes));
    }
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }
}

/// 生成导出内容；没有任何规则时返回空文件表。
Future<LegadoBackupArchive> buildLegadoBackup({
  required BookSourceStore bookSources,
  required ReplaceRuleStore replaceRules,
  required DictRuleStore dictRules,
  required TxtTocRuleStore txtTocRules,
}) async {
  await bookSources.load();
  await replaceRules.load();
  await dictRules.load();
  await txtTocRules.load();
  final files = <String, String>{};
  if (bookSources.sources.isNotEmpty) {
    files['bookSource.json'] = bookSources.exportJson();
  }
  if (replaceRules.rules.isNotEmpty) {
    files['replaceRule.json'] = replaceRules.exportJson();
  }
  if (dictRules.rules.isNotEmpty) {
    files['dictRule.json'] = dictRules.exportJson();
  }
  if (txtTocRules.rules.isNotEmpty) {
    files['txtTocRule.json'] = txtTocRules.exportJson();
  }
  return LegadoBackupArchive(Map.unmodifiable(files));
}
