// 阅读器为读屏软件生成的语义文本。
//
// 正文是自绘的，读屏拿不到文字，需要单独提供一份干净的可朗读文本：去掉
// HTML 注释、插图标记和排版控制字符，但保留标点与段落内换行以外的空白折叠。

/// 匹配 HTML 注释（含插图尺寸标记 `<!--epub-image:...-->`）。
final _semanticComment = RegExp(r'<!--[\s\S]*?-->');

/// 段落里单独占位的插图标记。
final _semanticIllustration = RegExp(r'\[插图\]');

/// 连续的空白（含全角空格与零宽字符），折叠成一个空格。
final _semanticSpace = RegExp(r'[\s\u00A0\u200B-\u200D\uFEFF]+');

/// 几个只影响排版的零宽标记：标点挤压留下的 U+200B、段内换行符。
const _semanticInvisible = {'\u200B', '\u200C', '\u200D', '\uFEFF'};

/// 把一个正文段落转成读屏可用的文本；没有实质内容时返回 null。
String? readerSpokenParagraph(String paragraph) {
  var text = paragraph
      .replaceAll(_semanticComment, '')
      .replaceAll(_semanticIllustration, '');
  final buffer = StringBuffer();
  for (final rune in text.runes) {
    final char = String.fromCharCode(rune);
    if (_semanticInvisible.contains(char)) {
      buffer.write(' ');
    } else {
      buffer.write(char);
    }
  }
  text = buffer.toString().replaceAll(_semanticSpace, ' ').trim();
  return text.isEmpty ? null : text;
}

/// 章节标题的语义标签，拼上「第几章 / 共几章」让读屏先报位置。
String readerSpokenChapter({
  required String title,
  required int index,
  required int count,
}) {
  final name = title.trim().isEmpty ? '未命名章节' : title.trim();
  if (count <= 0 || index < 0 || index >= count) return name;
  return '$name，第 ${index + 1} 章，共 $count 章';
}

/// 进度语义：读屏念百分比比念页码更容易理解。
String readerSpokenProgress({required double fraction, required int chapter}) {
  final percent = (fraction.clamp(0.0, 1.0) * 100).round();
  return '第 ${chapter + 1} 章，全书 $percent%';
}
