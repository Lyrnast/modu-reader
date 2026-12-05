import 'dart:convert';

import 'subscription_feed.dart';

typedef SubscriptionImport = ({
  List<({Uri uri, String title, String group, Map<String, dynamic> config})>
  sources,
  List<({String name, String reason})> skipped,
});

SubscriptionImport parseLegadoSubscriptions(
  String text,
  Iterable<Uri> existing,
) {
  final Object? document;
  try {
    document = jsonDecode(text.replaceFirst('\uFEFF', '').trim());
  } on FormatException {
    throw const FormatException('请选择 Legado 导出的订阅源 JSON 文件');
  }

  if (document case {'sourceUrls': List<Object?> _}) {
    throw const FormatException('请选择实际的订阅源导出文件，而非远程订阅源索引');
  }
  if (document is Map<String, dynamic> &&
      !document.containsKey('sourceUrl') &&
      !document.containsKey('sourceUrls')) {
    throw const FormatException('未检测到 Legado 订阅源数据');
  }
  final List<Object?> entries = switch (document) {
    List<Object?> entries => entries,
    {'sourceUrl': _} => [document],
    _ => throw const FormatException('文件中没有 Legado 订阅源'),
  };
  if (entries.isEmpty) throw const FormatException('文件中没有 Legado 订阅源');

  final seen = existing.toSet();
  final sources =
      <({Uri uri, String title, String group, Map<String, dynamic> config})>[];
  final skipped = <({String name, String reason})>[];
  for (final (index, entry) in entries.indexed) {
    final source = entry is Map<String, dynamic>
        ? entry
        : const <String, dynamic>{};
    final address = source['sourceUrl'];
    final rawName = source['sourceName'];
    final uri = address is String
        ? subscriptionUri(address.split(RegExp(r'\s*,\s*(?=\{)')).first)
        : null;
    final name = rawName is String && rawName.trim().isNotEmpty
        ? rawName.trim()
        : uri?.host ?? '第 ${index + 1} 条订阅源';
    final reason = switch (source) {
      {'enabled': false} => '在 Legado 中已停用',
      _ when uri == null => '订阅地址无效',
      _ when seen.contains(uri) => '订阅地址重复',
      _ => null,
    };
    if (reason == null) {
      seen.add(uri!);
      final group = source['sourceGroup'] is String
          ? (source['sourceGroup'] as String).trim()
          : '';
      sources.add((uri: uri, title: name, group: group, config: source));
    } else {
      skipped.add((name: name, reason: reason));
    }
  }
  return (sources: sources, skipped: skipped);
}

bool usesLegadoSubscriptionEngine(Map<String, dynamic> source) =>
    const [
      'ruleArticles',
      'ruleTitle',
      'ruleDescription',
      'ruleImage',
      'ruleLink',
      'rulePubDate',
      'ruleContent',
      'ruleNextPage',
      'searchUrl',
      'loginUrl',
      'loginUi',
      'coverDecodeJs',
      'sourceRegex',
      'contentWhitelist',
      'contentBlacklist',
      'shouldOverrideUrlLoading',
      'style',
      'injectJs',
      'preloadJs',
      'startHtml',
      'startStyle',
      'startJs',
      'enableJs',
      'loadWithBaseUrl',
      'header',
      'charset',
      'loginCheckJs',
    ].any((key) => '${source[key] ?? ''}'.trim().isNotEmpty) ||
    '${source['sourceUrl'] ?? ''}'.contains(RegExp(r'\s*,\s*\{')) ||
    '${source['sortUrl'] ?? ''}'.trimLeft().startsWith('@js:') ||
    '${source['sortUrl'] ?? ''}'.trimLeft().toLowerCase().startsWith('<js>');

/// 网页型订阅源：Legado 的 `singleUrl` 表示「这个地址本身就是一个网页」，
/// 阅读会直接当单页渲染，不按文章列表解析。这类源没有 `ruleArticles`，
/// 交给 RSS 解析会得到「订阅地址未返回有效的 RSS 或 Atom 内容」。
bool isWebSubscriptionSource(Map<String, dynamic> source) {
  final single =
      source['singleUrl'] == true || '${source['singleUrl'] ?? ''}'.trim() == 'true';
  if (!single) return false;
  return '${source['ruleArticles'] ?? ''}'.trim().isEmpty &&
      '${source['ruleNextPage'] ?? ''}'.trim().isEmpty;
}

/// 订阅源实际要打开的地址：`sourceUrl` 可能带 Legado 的 `url,{json}` 形式。
String subscriptionAddress(
  Map<String, dynamic>? source,
  Uri fallback, {
  String? override,
}) {
  final raw = (override ?? source?['sourceUrl'] ?? '').toString();
  final address = raw.split(RegExp(r'\s*,\s*(?=\{)')).first.trim();
  return address.isEmpty ? fallback.toString() : address;
}

List<({String title, String url})> legadoSubscriptionCategories(String value) {
  if (RegExp(
    r'^(?:@js:|<js>)',
    caseSensitive: false,
  ).hasMatch(value.trimLeft())) {
    return const [];
  }
  return [
    for (final part in value.split(RegExp(r'(?:&&|\r?\n)+')))
      if (part.indexOf('::') case final separator when separator >= 0)
        if (part.substring(separator + 2).trim() case final url
            when url.isNotEmpty)
          (title: part.substring(0, separator).trim(), url: url),
  ];
}
