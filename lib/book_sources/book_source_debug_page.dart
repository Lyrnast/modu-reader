import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_interactions.dart';
import '../app_ui.dart';
import '../feature_pages.dart';
import 'book_source.dart';
import 'book_source_transport.dart';

/// 一个调试阶段的记录。
class BookSourceDebugStage {
  BookSourceDebugStage({
    required this.name,
    required this.detail,
    required this.elapsed,
    this.error,
  });

  final String name;
  final String detail;
  final Duration elapsed;
  final String? error;

  bool get ok => error == null;

  String get label =>
      '${ok ? '✓' : '✗'} $name · ${elapsed.inMilliseconds} ms';

  @override
  String toString() => '$label\n$detail${error == null ? '' : '\n$error'}';
}

/// 书源调试器：按「搜索 → 详情 → 目录 → 正文」逐段跑一遍并给出耗时与结果。
///
/// 原生解析细节（每条规则的中间值）仍在 Kotlin 引擎里；这里展示的是每段
/// 的入参、返回规模与失败原因，用来判断一个书源到底卡在哪一步。
class BookSourceDebugPage extends StatefulWidget {
  const BookSourceDebugPage({
    super.key,
    required this.source,
    required this.reduceMotion,
    this.transport = const BookSourceTransport(),
  });

  final BookSource source;
  final bool reduceMotion;
  final BookSourceTransport transport;

  @override
  State<BookSourceDebugPage> createState() => _BookSourceDebugPageState();
}

class _BookSourceDebugPageState extends State<BookSourceDebugPage> {
  final _keyword = TextEditingController();
  final _stages = <BookSourceDebugStage>[];
  bool _running = false;

  @override
  void dispose() {
    _keyword.dispose();
    super.dispose();
  }

  String get _effectiveKeyword {
    final input = _keyword.text.trim();
    if (input.isNotEmpty) return input;
    return widget.source.checkKeyword('');
  }

  Future<void> _run() async {
    if (_running) return;
    final keyword = _effectiveKeyword;
    if (keyword.isEmpty) {
      showNovelFeedback(
        context,
        '请先填写关键词，或在书源里配置 checkKeyWord',
        reduceMotion: widget.reduceMotion,
      );
      return;
    }
    setState(() {
      _running = true;
      _stages.clear();
    });
    Future<void> stage(
      String name,
      Future<String> Function() body,
    ) async {
      final watch = Stopwatch()..start();
      try {
        final detail = await body();
        watch.stop();
        if (!mounted) return;
        setState(() {
          _stages.add(
            BookSourceDebugStage(
              name: name,
              detail: detail,
              elapsed: watch.elapsed,
            ),
          );
        });
      } catch (error) {
        watch.stop();
        if (!mounted) return;
        setState(() {
          _stages.add(
            BookSourceDebugStage(
              name: name,
              detail: '',
              elapsed: watch.elapsed,
              error: '$error',
            ),
          );
        });
      }
    }

    String? bookUrl;
    Map<String, Object?>? book;
    String? chapterUrl;
    String? chapterTitle;
    final sourceKey = widget.source.key;

    await stage('搜索', () async {
      final page = await widget.transport.search(
        sourceKey: sourceKey,
        keyword: keyword,
        page: 1,
      );
      if (page.items.isEmpty) {
        throw const FormatException('没有搜到结果');
      }
      final first = page.items.first;
      bookUrl = '${first['bookUrl'] ?? ''}'.trim();
      book = first;
      return '关键词：$keyword\n共 ${page.items.length} 条，'
          '下一页：${page.hasMore ? '有' : '无'}\n'
          '首条：${first['name'] ?? ''} / ${first['author'] ?? ''}\n'
          '${bookUrl ?? ''}';
    });
    if (bookUrl == null || bookUrl!.isEmpty) {
      if (mounted) setState(() => _running = false);
      return;
    }
    await stage('详情', () async {
      final detail = await widget.transport.detail(
        sourceKey: sourceKey,
        bookUrl: bookUrl!,
        book: book ?? const {},
      );
      if (detail == null) throw const FormatException('详情规则没有返回数据');
      return _preview(detail);
    });
    await stage('目录', () async {
      final chapters = await widget.transport.chapters(
        sourceKey: sourceKey,
        bookUrl: bookUrl!,
        book: book ?? const {},
      );
      if (chapters.isEmpty) throw const FormatException('目录为空');
      final first = chapters.first;
      chapterUrl = '${first['url'] ?? first['chapterUrl'] ?? ''}'.trim();
      chapterTitle = '${first['title'] ?? first['name'] ?? ''}'.trim();
      final last = chapters.last;
      return '共 ${chapters.length} 章\n'
          '第一章：${chapterTitle ?? ''}\n${chapterUrl ?? ''}\n'
          '最后一章：${last['title'] ?? last['name'] ?? ''}';
    });
    if (chapterUrl == null || chapterUrl!.isEmpty) {
      if (mounted) setState(() => _running = false);
      return;
    }
    await stage('正文', () async {
      final content = await widget.transport.content(
        sourceKey: sourceKey,
        bookUrl: bookUrl!,
        chapterUrl: chapterUrl!,
        chapterTitle: chapterTitle,
        book: book ?? const {},
      );
      if (content == null || content.trim().isEmpty) {
        throw const FormatException('正文为空');
      }
      final text = content.trim();
      return '${text.length} 字\n\n${text.substring(0, text.length.clamp(0, 400))}';
    });
    if (mounted) setState(() => _running = false);
  }

  String _preview(Map<String, Object?> value) {
    final buffer = StringBuffer();
    for (final entry in value.entries) {
      final text = '${entry.value ?? ''}';
      if (text.length > 160) {
        buffer.write('${entry.key}: ${text.substring(0, 160)}…\n');
      } else {
        buffer.write('${entry.key}: $text\n');
      }
    }
    return buffer.toString().trim();
  }

  Future<void> _copyLog() async {
    final text = StringBuffer()
      ..writeln('书源：${widget.source.name} (${widget.source.key})')
      ..writeln('关键词：$_effectiveKeyword');
    for (final stage in _stages) {
      text
        ..writeln()
        ..writeln(stage);
    }
    await Clipboard.setData(ClipboardData(text: text.toString()));
    if (mounted) {
      showNovelFeedback(context, '调试记录已复制', reduceMotion: widget.reduceMotion);
    }
  }

  @override
  Widget build(BuildContext context) => ArchiveFeaturePage(
    title: '书源调试',
    code: 'SOURCES / DEBUG',
    actions: [
      GlassIconButton(
        icon: CupertinoIcons.doc_on_doc,
        label: '复制调试记录',
        onPressed: _stages.isEmpty ? null : _copyLog,
      ),
    ],
    child: ListView(
      padding: featurePadding(context),
      children: [
        const ArchiveSection(title: '调试目标', code: 'SOURCES / DEBUG TARGET'),
        const SizedBox(height: 8),
        ContentPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppText(
                widget.source.name,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              AppText(
                widget.source.key,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        CupertinoTextField(
          key: const ValueKey('book-source-debug-keyword'),
          controller: _keyword,
          placeholder: '搜索关键词（留空用书源 checkKeyWord）',
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: GlassTextButton(
                key: const ValueKey('book-source-debug-run'),
                onPressed: _running ? null : _run,
                child: AppText(_running ? '正在调试…' : '运行调试'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const ArchiveSection(title: '阶段结果', code: 'SOURCES / DEBUG STAGES'),
        const SizedBox(height: 8),
        if (_stages.isEmpty)
          const ContentNotice(
            icon: CupertinoIcons.wand_stars,
            title: '还没有调试记录',
            message: '运行后会依次显示搜索、详情、目录与正文的耗时和结果。',
          )
        else
          ..._stages.map(
            (stage) => Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: ContentPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppText(
                      stage.label,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    if (stage.detail.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      SelectableText(
                        stage.detail,
                        style: const TextStyle(
                          fontSize: 12,
                          height: 1.5,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ],
                    if (stage.error != null) ...[
                      const SizedBox(height: 6),
                      AppText(
                        stage.error!,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.4,
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
