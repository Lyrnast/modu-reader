import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 正文简繁显示方式，与 Legado 的 `chineseConverterType` 对齐。
///
/// [follow] 沿用界面语言的既有行为（由 `ChineseText` 按区域转换）；两个显式
/// 选项绕过界面语言，只按所选方向转换一次。只影响阅读页显示：缓存正文、原始
/// 文件、阅读坐标、书签摘录仍按原文保存。
enum ReaderChineseConversion {
  follow('跟随界面语言', '跟随语言'),
  toSimplified('繁体 → 简体', '转简体'),
  toTraditional('简体 → 繁体', '转繁体');

  const ReaderChineseConversion(this.label, this.shortLabel);

  /// 设置项里的完整说明。
  final String label;

  /// 分段选择器里的短标签。
  final String shortLabel;

  /// 显式转换：阅读页不再叠加界面语言的区域转换。
  bool get explicit => this != follow;

  /// 旧记录里 Legado 使用 0/1/2，避免迁移时丢字段。
  static ReaderChineseConversion fromLegacyValue(Object? value) {
    if (value is String) {
      return values.firstWhere(
        (item) => item.name == value,
        orElse: () => follow,
      );
    }
    if (value is int) {
      return switch (value) {
        1 => toSimplified,
        2 => toTraditional,
        _ => follow,
      };
    }
    return follow;
  }

  /// Legado 的 0 不转换 / 1 繁转简 / 2 简转繁。
  int get legacyValue => switch (this) {
    follow => 0,
    toSimplified => 1,
    toTraditional => 2,
  };
}

/// 一张转换表：先按词组最长匹配，再退回单字映射。
///
/// 所有映射都保证字长不变（词组配对等长、单字一对一），因此转换后的字符
/// 偏移与原文完全一致，阅读锚点、书签位置和批注范围都不需要重算。
@immutable
class ChineseConversionTables {
  ChineseConversionTables({
    required Map<String, String> phrases,
    required Map<String, String> characters,
  }) : phrases = Map.unmodifiable(phrases),
       characters = Map.unmodifiable(characters),
       _longestByHead = _measure(phrases);

  final Map<String, String> phrases;
  final Map<String, String> characters;

  /// 以首字符查表，避免每个位置都对整张词组表做长度探测。
  final Map<int, int> _longestByHead;

  static Map<int, int> _measure(Map<String, String> phrases) {
    final longest = <int, int>{};
    for (final key in phrases.keys) {
      final head = key.codeUnitAt(0);
      final size = key.length;
      if ((longest[head] ?? 0) < size) longest[head] = size;
    }
    return longest;
  }

  String convert(String text) {
    if (text.isEmpty || (phrases.isEmpty && characters.isEmpty)) return text;
    final buffer = StringBuffer();
    var index = 0;
    final length = text.length;
    while (index < length) {
      final matched = _matchPhrase(text, index, length);
      if (matched != null) {
        buffer.write(phrases[matched]!);
        index += matched.length;
        continue;
      }
      final unit =
          _isHighSurrogate(text.codeUnitAt(index)) && index + 1 < length
          ? 2
          : 1;
      final character = text.substring(index, index + unit);
      buffer.write(characters[character] ?? character);
      index += unit;
    }
    return buffer.toString();
  }

  String? _matchPhrase(String text, int start, int end) {
    final longest = _longestByHead[text.codeUnitAt(start)] ?? 0;
    if (longest < 2) return null;
    final limit = start + longest;
    for (var size = (limit > end ? end : limit) - start; size > 1; size--) {
      final candidate = text.substring(start, start + size);
      if (phrases.containsKey(candidate)) return candidate;
    }
    return null;
  }

  static bool _isHighSurrogate(int unit) => unit >= 0xD800 && unit <= 0xDBFF;
}

/// 简繁转换表的加载与缓存。
///
/// 表来自 `assets/chinese_conversion/`，由 `tools/build_chinese_dictionary.py`
/// 从 OpenCC 的单字与词组数据生成；只保留等长映射，见生成脚本注释。
class ChineseConversion {
  ChineseConversion._();

  static const _assetRoot = 'assets/chinese_conversion';
  static final Map<ReaderChineseConversion, ChineseConversionTables> _tables =
      {};
  static final Map<ReaderChineseConversion, Future<void>> _loads = {};

  /// 已经可以同步转换的模式。
  static bool isReady(ReaderChineseConversion mode) =>
      !mode.explicit || _tables.containsKey(mode);

  /// 预加载指定模式；失败时不抛出，[apply] 会退回原文。
  static Future<void> ensure(ReaderChineseConversion mode) {
    if (isReady(mode)) return Future.value();
    return _loads.putIfAbsent(mode, () async {
      try {
        final prefix = switch (mode) {
          ReaderChineseConversion.follow => null,
          ReaderChineseConversion.toSimplified => 'ts',
          ReaderChineseConversion.toTraditional => 'st',
        };
        if (prefix == null) return;
        final loaded = await Future.wait([
          _readTable('${prefix}_chars'),
          _readTable('${prefix}_phrases'),
        ]);
        _tables[mode] = ChineseConversionTables(
          characters: loaded[0],
          phrases: loaded[1],
        );
      } catch (error) {
        debugPrint('[chinese-conversion] 转换表加载失败：$error');
      } finally {
        _loads.remove(mode);
      }
    });
  }

  /// 同步转换；[ReaderChineseConversion.follow] 与表未加载时原样返回。
  static String apply(String text, ReaderChineseConversion mode) {
    if (!mode.explicit || text.isEmpty) return text;
    return _tables[mode]?.convert(text) ?? text;
  }

  static Future<Map<String, String>> _readTable(String name) async {
    final raw = await rootBundle.loadString('$_assetRoot/$name.json');
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw FormatException('转换表格式有误：$name');
    }
    return {
      for (final entry in decoded.entries)
        if (entry.key is String && entry.value is String)
          entry.key as String: entry.value as String,
    };
  }

  @visibleForTesting
  static void installTables(
    ReaderChineseConversion mode,
    ChineseConversionTables tables,
  ) => _tables[mode] = tables;

  @visibleForTesting
  static void resetTables() {
    _tables.clear();
    _loads.clear();
  }
}
