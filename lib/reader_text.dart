import 'package:flutter/widgets.dart';

import 'reader_rich_content.dart';

// A fixed inline box is not discarded as leading whitespace by SkParagraph's
// justification. One placeholder code unit maps back to zero source characters.
const readerIndentLength = 1;
const readerIndentPlaceholder = '\ufffc';

/// 行内图的默认宽度倍数（相对字号）：没有显式尺寸时按 1.5 倍字宽占位。
const readerInlineImageScale = 1.5;

/// 行内图在排版里占据的尺寸。
///
/// 测量（`ui.ParagraphBuilder`）与渲染（`Text.rich`）必须用同一个尺寸，否则
/// 行宽、分页和锚点都会漂移，所以这里统一由字号与图片自身的宽高比推出。
Size readerInlineImageSize(ReaderInlineImage image, double fontSize) {
  final width = image.width ?? fontSize * readerInlineImageScale;
  final height = image.height ?? width * .75;
  return Size(width, height);
}

/// Builds source text with geometry-only indentation and optional continuation.
/// A continuation occupies the clipped next line, so a page edge is not treated
/// as a paragraph ending by justification; it never enters copied source text.
TextSpan readerParagraphSpan({
  required List<InlineSpan> children,
  required TextStyle style,
  required int indent,
  double? continuationWidth,
}) => TextSpan(
  style: style,
  children: [
    if (indent > 0)
      WidgetSpan(
        alignment: PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        child: ExcludeSemantics(
          // Text.rich scales inline widgets with its TextScaler already.
          child: SizedBox(width: (style.fontSize ?? 19) * indent, height: 0),
        ),
      ),
    ...children,
    if (continuationWidth != null)
      WidgetSpan(
        child: ExcludeSemantics(
          child: SelectionContainer.disabled(
            // A geometry-only next line keeps a page break a soft wrap. It
            // contributes no selectable text and is clipped by the fragment.
            child: SizedBox(width: continuationWidth, height: 0),
          ),
        ),
      ),
  ],
);

/// 行内图占位符的尺寸。
///
/// [images] 必须与 span 树里 `WidgetSpan` 的出现顺序一致：先缩进，再按段落内
/// 顺序排列的每张图。
List<PlaceholderDimensions> readerIndentDimensions(
  int indent,
  double font, [
  List<Size> images = const [],
]) => [
  if (indent > 0)
    PlaceholderDimensions(
      size: Size(font * indent, 0),
      alignment: PlaceholderAlignment.baseline,
      baseline: TextBaseline.alphabetic,
      baselineOffset: 0,
    ),
  for (final size in images)
    PlaceholderDimensions(
      size: size,
      alignment: PlaceholderAlignment.middle,
    ),
];
