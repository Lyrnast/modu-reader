import 'package:xml/xml.dart';

import 'subscription_feed.dart';

/// 一个 OPML 订阅条目。分组为空表示顶层。
typedef OpmlOutline = ({Uri uri, String title, String group});

typedef OpmlImport = ({
  List<OpmlOutline> sources,
  List<({String name, String reason})> skipped,
});

/// 解析 OPML 1.0/2.0 订阅列表。
///
/// 只认带 `xmlUrl` 的 `<outline>`：OPML 里还混着纯分组节点和带 `htmlUrl`
/// 的网页书签，前者没有地址、后者不是订阅，都跳过并记原因。嵌套的
/// `<outline>` 用父节点 `text`/`title` 作为分组名，这样从 Feedly、
/// NetNewsWire 导出的多层结构不会全部摊平到顶层。
///
/// 用 [existing] 去重：调用方传已订阅地址，重复项记为跳过而不是报错。
OpmlImport parseOpml(String text, Iterable<Uri> existing) {
  final XmlDocument document;
  try {
    document = XmlDocument.parse(text.replaceFirst('\uFEFF', '').trim());
  } on XmlException {
    throw const FormatException('请选择 OPML 订阅文件（.opml 或 .xml）');
  }
  final body = document.findAllElements('body').firstOrNull;
  if (body == null) throw const FormatException('这不是有效的 OPML 文件：缺少 body');

  final seen = existing.toSet();
  final sources = <OpmlOutline>[];
  final skipped = <({String name, String reason})>[];

  void walk(XmlElement parent, String group, int depth) {
    // 恶意或损坏的文件可能把 outline 嵌得极深，深度上限之外的节点直接忽略。
    if (depth > 8) return;
    for (final outline in parent.childElements.where(
      (element) => element.name.local == 'outline',
    )) {
      final label = _text(outline);
      final rawUrl = _attr(outline, 'xmlUrl');
      final nested = outline.childElements
          .where((element) => element.name.local == 'outline')
          .toList();
      if (rawUrl.isEmpty) {
        // 纯分组节点：自己没有地址，但子节点可能有，继续往下走。
        if (nested.isNotEmpty) walk(outline, label.isEmpty ? group : label, depth + 1);
        continue;
      }
      final uri = subscriptionUri(rawUrl);
      final name = label.isEmpty ? (uri?.host ?? '未命名订阅') : label;
      final String? reason;
      if (uri == null) {
        reason = '订阅地址无效';
      } else if (seen.contains(uri)) {
        reason = '订阅地址重复';
      } else {
        reason = null;
      }
      if (reason != null) {
        skipped.add((name: name, reason: reason));
      } else {
        seen.add(uri!);
        sources.add((uri: uri, title: name, group: group));
      }
      if (nested.isNotEmpty) walk(outline, group, depth + 1);
    }
  }

  walk(body, '', 0);
  if (sources.isEmpty && skipped.isEmpty) {
    throw const FormatException('文件中没有 OPML 订阅条目');
  }
  return (sources: sources, skipped: skipped);
}

/// 把订阅列表导出成 OPML 2.0，按 [groupOf] 返回的分组归到 `<outline>` 下。
///
/// 分组为空的书源放顶层。分组顺序按首次出现顺序，同组内保持传入顺序。
String exportOpml(
  List<({Uri uri, String title})> sources, {
  String Function(Uri uri)? groupOf,
  String? title,
  DateTime? now,
}) {
  final buffer = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<opml version="2.0">')
    ..writeln('  <head>');
  final name = title?.trim();
  if (name != null && name.isNotEmpty) {
    buffer.writeln('    <title>${_escape(name)}</title>');
  }
  buffer
    ..writeln('    <dateCreated>${_rfc822(now ?? DateTime.now())}</dateCreated>')
    ..writeln('  </head>')
    ..writeln('  <body>');

  final byGroup = <String, List<({Uri uri, String title})>>{};
  for (final source in sources) {
    byGroup
        .putIfAbsent(groupOf?.call(source.uri).trim() ?? '', () => [])
        .add(source);
  }
  // 空分组（顶层）先写，避免顶层和第一个具名分组混在一起。
  final groups = byGroup.keys.toList()
    ..sort((a, b) => a.isEmpty ? -1 : (b.isEmpty ? 1 : a.compareTo(b)));

  void writeSource(({Uri uri, String title}) source, String indent) {
    final label = source.title.trim().isEmpty
        ? source.uri.host
        : source.title.trim();
    buffer.writeln(
      '$indent<outline type="rss" text="${_escape(label)}"'
      ' title="${_escape(label)}"'
      ' xmlUrl="${_escape(source.uri.toString())}" />',
    );
  }

  for (final group in groups) {
    final entries = byGroup[group]!;
    if (group.isEmpty) {
      for (final source in entries) {
        writeSource(source, '    ');
      }
      continue;
    }
    buffer.writeln('    <outline text="${_escape(group)}" title="${_escape(group)}">');
    for (final source in entries) {
      writeSource(source, '      ');
    }
    buffer.writeln('    </outline>');
  }
  buffer
    ..writeln('  </body>')
    ..writeln('</opml>');
  return buffer.toString();
}

String _attr(XmlElement element, String name) {
  for (final attribute in element.attributes) {
    // OPML 的属性名大小写不统一（xmlUrl / xmlurl / xmlURL 都在流通）。
    if (attribute.name.local.toLowerCase() == name.toLowerCase()) {
      return attribute.value.trim();
    }
  }
  return '';
}

String _text(XmlElement element) {
  final title = _attr(element, 'title');
  if (title.isNotEmpty) return title;
  return _attr(element, 'text');
}

String _escape(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String _rfc822(DateTime value) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final utc = value.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${days[utc.weekday - 1]}, ${two(utc.day)} ${months[utc.month - 1]} '
      '${utc.year} ${two(utc.hour)}:${two(utc.minute)}:${two(utc.second)} GMT';
}
