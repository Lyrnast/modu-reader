/// 预下载的章序计算（纯数据，便于单测）。
library;

/// 切章后要预抓正文的章序：先向后 [ahead] 章，再向前 [behind] 章。
///
/// 跳过当前章与越界章；结果按「离当前章由近到远」排列，便于调用方按并发上限
/// 截取前几项。
List<int> preDownloadTargets({
  required int chapter,
  required int chapterCount,
  required int ahead,
  required int behind,
}) {
  if (chapterCount <= 0) return const [];
  final forward = ahead < 0 ? 0 : ahead;
  final backward = behind < 0 ? 0 : behind;
  final targets = <int>[];
  for (var offset = 1; offset <= forward; offset++) {
    final index = chapter + offset;
    if (index < chapterCount) targets.add(index);
  }
  for (var offset = 1; offset <= backward; offset++) {
    final index = chapter - offset;
    if (index >= 0) targets.add(index);
  }
  return targets;
}
