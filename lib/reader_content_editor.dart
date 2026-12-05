import 'package:flutter/material.dart';

import 'app_ui.dart';

/// 编辑当前章节的正文。
///
/// 只在章节已经缓存时可用：联网书的正文以缓存为准。编辑的是**纯文本段落**，
/// 保存后本章的富文本标记（注音、强调、脚注）会失效——段落结构变了，原来的
/// 字符区间全部作废。
class ReaderContentEditor extends StatefulWidget {
  const ReaderContentEditor({
    super.key,
    required this.chapterTitle,
    required this.paragraphs,
    this.maxLength = 200000,
  });

  final String chapterTitle;
  final List<String> paragraphs;
  final int maxLength;

  @override
  State<ReaderContentEditor> createState() => _ReaderContentEditorState();
}

class _ReaderContentEditorState extends State<ReaderContentEditor> {
  late final _controller = TextEditingController(
    text: widget.paragraphs.join('\n\n'),
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      setState(() => _error = '正文不能为空');
      return;
    }
    final paragraphs = [
      for (final part in text.split(RegExp(r'\n\s*\n')))
        if (part.trim().isNotEmpty) part.trim(),
    ];
    if (paragraphs.isEmpty) {
      setState(() => _error = '正文不能为空');
      return;
    }
    Navigator.pop(context, paragraphs);
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        8,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ArchiveSection(
            title: widget.chapterTitle,
            code: 'READER / EDIT CONTENT',
          ),
          const SizedBox(height: 8),
          AppText(
            '空行分段。保存后本章的注音、强调和脚注标记会失效，只保留纯文本。',
            style: TextStyle(fontSize: 12, height: 1.5, color: muted),
          ),
          const SizedBox(height: 12),
          Flexible(
            child: TextField(
              key: const ValueKey('reader-content-editor-field'),
              controller: _controller,
              maxLines: null,
              expands: true,
              maxLength: widget.maxLength,
              textAlignVertical: TextAlignVertical.top,
              style: const TextStyle(fontSize: 14, height: 1.6),
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                errorText: _error,
                counterStyle: const TextStyle(fontSize: 11),
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: GlassTextButton(
                  key: const ValueKey('reader-content-editor-cancel'),
                  onPressed: () => Navigator.pop(context),
                  child: const AppText('取消'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: GlassTextButton(
                  key: const ValueKey('reader-content-editor-save'),
                  onPressed: _save,
                  child: const AppText('保存'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 把编辑结果拆成段落列表；空行与纯空白段落会被丢弃。
List<String> readerEditedParagraphs(String text) => [
  for (final part in text.split(RegExp(r'\n\s*\n')))
    if (part.trim().isNotEmpty) part.trim(),
];
