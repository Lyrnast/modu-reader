/// 正文标点挤压：把连续重复的全角标点压成一个可见字符。
///
/// 只做「显示层」替换，长度保持不变——多余标点换成零宽空格（U+200B），所以
/// 阅读锚点、书签、批注和查找偏移都不用重算。`……` 与 `——` 这类本身由两个
/// 字符组成的标点不在处理集合里，保持原样；不同标点相邻（如 `，。`）也不动。
library;

/// 可以挤压的全角标点（不含 `…` 与 `—`）。
const readerCompressiblePunctuation = '，。、；：！？';

const zeroWidthSpace = '\u200B';

final Set<int> _compressible = readerCompressiblePunctuation.runes.toSet();

/// 连续重复的同一标点只保留第一个，其余替换为零宽空格。
String compressReaderPunctuation(String text) {
  if (text.length < 2) return text;
  final buffer = StringBuffer(text[0]);
  var last = _compressible.contains(text.codeUnitAt(0))
      ? text.codeUnitAt(0)
      : -1;
  var changed = false;
  for (var index = 1; index < text.length; index++) {
    final unit = text.codeUnitAt(index);
    if (unit == last) {
      buffer.write(zeroWidthSpace);
      changed = true;
      continue;
    }
    last = _compressible.contains(unit) ? unit : -1;
    buffer.writeCharCode(unit);
  }
  return changed ? buffer.toString() : text;
}
