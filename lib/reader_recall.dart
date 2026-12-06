import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'app_ui.dart';
import 'catalog.dart';
import 'local_books.dart';
import 'offline_repository.dart';
import 'reader_content.dart' show ReaderContent, readerIllustrationUrl;
import 'reader_find.dart';
import 'reader_recall_index.dart';

/// 一处更早的命中。段落索引与段内 UTF-16 偏移都对应阅读器实际显示的正文
/// （与 [ReaderHighlightText] 的坐标一致），因此可以直接交给现有的定位与高亮。
class RecallHit {
  const RecallHit({
    required this.chapter,
    required this.paragraph,
    required this.start,
    required this.end,
    required this.lead,
    required this.match,
    required this.trail,
  });

  final int chapter;
  final int paragraph;
  final int start;
  final int end;

  /// 命中之前、命中之后各截一小段，只用于显示。
  final String lead;
  final String match;
  final String trail;

  ReaderMatch get location =>
      ReaderMatch(paragraph, start, end, chapter: chapter);

  String get key => '$chapter:$paragraph:$start';
}

class RecallResult {
  const RecallResult(
    this.hits,
    this.scanned,
    this.missing,
    this.failed, {
    this.truncated = false,
    this.lowest = 0,
  });

  /// 本轮累计命中，按章节由近及远、段内由前到后排列。
  final List<RecallHit> hits;
  final int scanned;
  final int missing;
  final int failed;

  /// 命中数达到上限，不再继续往前。
  final bool truncated;

  /// 本轮已扫描到的最低章节索引。
  final int lowest;
}

class _LoadedChapter {
  const _LoadedChapter(
    this.paragraphs, {
    this.missing = false,
    this.failed = false,
  });
  final List<String>? paragraphs;
  final bool missing;
  final bool failed;
}

/// 在 [boundaryOffset] 之前找命中。命中必须完整落在读者已读到的位置之前，
/// 否则后文会被提前露出来。
List<RecallHit> _scanParagraphs(
  List<String> paragraphs,
  RegExp pattern,
  int chapter, {
  int? boundaryParagraph,
  int? boundaryOffset,
}) {
  final hits = <RecallHit>[];
  for (var index = 0; index < paragraphs.length; index++) {
    if (boundaryParagraph != null && index > boundaryParagraph) break;
    final text = paragraphs[index];
    if (readerIllustrationUrl(text) != null) continue;
    final limit = boundaryParagraph != null && index == boundaryParagraph
        ? (boundaryOffset ?? 0).clamp(0, text.length)
        : text.length;
    for (final match in pattern.allMatches(text)) {
      if (match.end > limit) break;
      hits.add(
        RecallHit(
          chapter: chapter,
          paragraph: index,
          start: match.start,
          end: match.end,
          lead: text.substring(math.max(0, match.start - 72), match.start),
          match: text.substring(match.start, match.end),
          trail: text.substring(match.end, math.min(text.length, match.end + 24)),
        ),
      );
    }
  }
  return hits;
}

Future<_LoadedChapter> _loadChapter(
  Novel novel,
  NovelRepository repository,
  int index, {
  required bool network,
  String Function(String text)? transform,
  Locale? locale,
}) async {
  try {
    String? body;
    if (repository is OfflineNovelRepository && !isLocalBook(novel.id)) {
      body = await repository.cache.readChapter(
        novel.id,
        novel.chapters[index].id,
      );
      if (body == null && network) {
        body = await repository.chapterContent(novel.id, novel.chapters[index]);
      }
    } else if (network || isLocalBook(novel.id)) {
      body = await repository.chapterContent(novel.id, novel.chapters[index]);
    }
    if (body == null) return const _LoadedChapter(null, missing: true);
    var content = await ReaderContent.parse(
      transform == null ? body : transform(body),
    );
    if (locale != null) content = await content.localizedAsync(locale);
    return _LoadedChapter(content.paragraphs);
  } catch (_) {
    return const _LoadedChapter(null, failed: true);
  }
}

/// 从 [from] 章往前逐章检索到 [to] 章（含），只返回读者已读到的位置之前的内容。
///
/// 章节由近及远处理，每批 [batch] 章并发，每批结束推一次累计结果。
/// [current] 返回 false 时立刻停止，不再发起新的请求。
Stream<RecallResult> recallEarlier({
  required Novel novel,
  required NovelRepository repository,
  required String query,
  required int from,
  int to = 0,
  int? boundaryChapter,
  int? boundaryParagraph,
  int? boundaryOffset,
  List<String>? boundaryParagraphs,
  int maxHits = 300,
  int batch = 4,
  bool network = false,
  String Function(String text)? transform,
  Locale? locale,
  required bool Function() current,
}) async* {
  final term = query.trim();
  if (term.isEmpty || term.length > 240 || novel.chapters.isEmpty) {
    yield const RecallResult([], 0, 0, 0, lowest: 0);
    return;
  }
  final pattern = RegExp(
    RegExp.escape(term),
    caseSensitive: false,
    unicode: true,
  );
  final floor = math.max(0, to);
  final hits = <RecallHit>[];
  var scanned = 0, missing = 0, failed = 0, truncated = false;
  var lowest = math.min(from, novel.chapters.length - 1);
  var next = lowest;
  // 章节候选索引（O8 MVP）：只用来跳过「确定不可能命中」的章节，
  // 命中判定仍是下面的逐段扫描，所以结果与不建索引时逐条一致。
  final candidates = await _recallCandidates(repository, novel.id, term);
  while (next >= floor) {
    if (!current()) return;
    final indexes = <int>[];
    var cursor = next;
    while (cursor >= floor && indexes.length < batch) {
      if (candidates == null ||
          !candidates.skippable(cursor) ||
          cursor == boundaryChapter) {
        indexes.add(cursor);
      }
      cursor--;
    }
    next = cursor;
    // 剩下已到头的章节都被索引判定为不可能命中，直接结束。
    if (indexes.isEmpty) break;
    final loaded = await Future.wait([
      for (final index in indexes)
        index == boundaryChapter && boundaryParagraphs != null
            ? Future.value(_LoadedChapter(boundaryParagraphs))
            : _loadChapter(
                novel,
                repository,
                index,
                network: network,
                transform: transform,
                locale: locale,
              ),
    ]);
    for (var i = 0; i < indexes.length; i++) {
      if (!current()) return;
      final index = indexes[i];
      final entry = loaded[i];
      lowest = index;
      if (entry.failed) {
        failed++;
        continue;
      }
      if (entry.missing || entry.paragraphs == null) {
        missing++;
        continue;
      }
      scanned++;
      hits.addAll(
        _scanParagraphs(
          entry.paragraphs!,
          pattern,
          index,
          boundaryParagraph: index == boundaryChapter ? boundaryParagraph : null,
          boundaryOffset: index == boundaryChapter ? boundaryOffset : null,
        ),
      );
      if (hits.length >= maxHits) {
        truncated = true;
        break;
      }
    }
    yield RecallResult(
      List.unmodifiable(hits),
      scanned,
      missing,
      failed,
      truncated: truncated,
      lowest: lowest,
    );
    if (truncated) return;
    await Future<void>.delayed(Duration.zero);
  }
}

/// 跨段选区无法在单段里命中，退回最长的那一行作为检索词。
String recallTerm(String raw) {
  var best = '';
  for (final line in raw.split('\n')) {
    final value = line.trim();
    if (value.length > best.length) best = value;
  }
  return best.length > 240 ? best.substring(0, 240) : best;
}

/// 长按选区会自动扩成整句，而整句在前面几乎不会原样重复。零命中时依次退回
/// 更短的片段重查：先按标点切成分句，由长到短；分句过长再取头尾各八个字。
List<String> recallFallbacks(String raw) {
  final term = raw.trim();
  if (term.length <= 8) return const [];
  final result = <String>[];
  void add(String value) {
    final candidate = value.trim();
    if (candidate.length >= 2 &&
        candidate != term &&
        !result.contains(candidate)) {
      result.add(candidate);
    }
  }

  final clauses =
      term
          .split(RegExp(r'[，、；：。！？!?…—\s「」『』“”‘’（）()《》<>]+'))
          .map((value) => value.trim())
          .where((value) => value.length >= 2)
          .toList()
        ..sort((a, b) => b.length.compareTo(a.length));
  // 四到十字的分句最理想：够具体能指向同一处原文，又足够短能在前面重现。
  for (final clause in clauses) {
    if (clause.length >= 4 && clause.length <= 10) add(clause);
    if (result.length >= 2) break;
  }
  // 句首通常就是主语或人名。
  if (term.length > 7) add(term.substring(0, 5));
  for (final clause in clauses) {
    if (clause.length > 10) {
      add(clause.substring(0, 8));
      add(clause.substring(clause.length - 8));
    }
    if (result.length >= 4) break;
  }
  // 两三字的虚词、连词放最后：能命中但几乎都是噪音。
  for (final clause in clauses) {
    if (clause.length >= 2 && clause.length <= 3) add(clause);
    if (result.length >= 5) break;
  }
  if (result.isEmpty) {
    add(term.substring(0, 8));
    add(term.substring(term.length - 8));
  }
  return result;
}

/// 只往前找：读到这里忘了前面说过什么时，用选中的文字把它在前面出现的位置
/// 找出来。命中全部落在读者已读到的位置之前，后文永远不参与检索。
class ReaderRecallSheet extends StatefulWidget {
  const ReaderRecallSheet({
    super.key,
    required this.novel,
    required this.repository,
    required this.query,
    required this.chapter,
    this.paragraph,
    this.offset,
    this.currentParagraphs,
    this.transform,
    this.locale,
    this.maxHits = 300,
    this.passChapters = 200,
  });

  final Novel novel;
  final NovelRepository repository;

  /// 读者选中的原文，跨段时取最长的一行。
  final String query;

  /// 当前阅读位置：章节索引，以及选区起点在本章的段落与段内偏移。
  final int chapter;
  final int? paragraph;
  final int? offset;

  /// 当前章节已加载的正文，命中它可以省掉一次请求。
  final List<String>? currentParagraphs;

  /// 与正文相同的显示变换（净化替换、简繁），保证命中位置与显示一致。
  final String Function(String text)? transform;
  final Locale? locale;
  final int maxHits;

  /// 一轮最多往前扫多少章，扫完由用户决定是否继续。
  final int passChapters;

  @override
  State<ReaderRecallSheet> createState() => _ReaderRecallSheetState();
}

class _ReaderRecallSheetState extends State<ReaderRecallSheet> {
  final _done = <RecallHit>[];
  final _keys = <String>{};
  var _pass = <RecallHit>[];
  int _scanned = 0, _missing = 0, _failed = 0;
  int _passScanned = 0, _passMissing = 0, _passFailed = 0;
  int _lowest = 0;
  int _passFrom = 0;
  int _generation = 0;
  bool _busy = true;
  bool _truncated = false;
  bool _network = false;

  /// 长按选区是整句，整句在前面几乎不会原样重复。零命中时改用句内片段重查。
  List<String> _alternates = const [];
  String _query = '';
  bool _usedAlternate = false;
  bool _autoNarrow = true;

  @override
  void initState() {
    super.initState();
    _lowest = widget.chapter;
    _query = widget.query;
    _alternates = recallFallbacks(widget.query);
    _run(widget.chapter, boundary: true, network: false);
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  /// 整句零命中才降级，避免短词造成的误命中淹没真正的原文。
  Future<void> _retryWithAlternates() async {
    if (_alternates.isEmpty) return;
    final next = _alternates.first;
    setState(() {
      _alternates = _alternates.sublist(1);
      _query = next;
      _usedAlternate = true;
      _done.clear();
      _keys.clear();
      _scanned = 0;
      _missing = 0;
      _failed = 0;
    });
    await _run(widget.chapter, boundary: true, network: false);
  }

  Future<void> _run(
    int from, {
    required bool boundary,
    required bool network,
  }) async {
    if (from < 0 || from >= widget.novel.chapters.length) return;
    final generation = ++_generation;
    final floor = math.max(0, from - widget.passChapters + 1);
    setState(() {
      _busy = true;
      _pass = const [];
      _passScanned = 0;
      _passMissing = 0;
      _passFailed = 0;
      _passFrom = from;
      _network = network;
    });
    await for (final result in recallEarlier(
      novel: widget.novel,
      repository: widget.repository,
      query: _query,
      from: from,
      to: floor,
      boundaryChapter: boundary ? widget.chapter : null,
      boundaryParagraph: boundary ? widget.paragraph : null,
      boundaryOffset: boundary ? widget.offset : null,
      boundaryParagraphs: boundary ? widget.currentParagraphs : null,
      maxHits: math.max(1, widget.maxHits - _done.length),
      network: network,
      transform: widget.transform,
      locale: widget.locale,
      current: () => mounted && generation == _generation,
    )) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _pass = result.hits;
        _passScanned = result.scanned;
        _passMissing = result.missing;
        _passFailed = result.failed;
        _lowest = result.lowest;
        _truncated = result.truncated;
      });
    }
    if (!mounted || generation != _generation) return;
    setState(() {
      for (final hit in _pass) {
        if (_keys.add(hit.key)) _done.add(hit);
      }
      _scanned += _passScanned;
      _missing += _passMissing;
      _failed += _passFailed;
      _pass = const [];
      _busy = false;
    });
    // 整句在前面几乎不会原样重复，自动降级到句内片段，免得用户白点一次。
    if (boundary && _done.isEmpty && _autoNarrow && _alternates.isNotEmpty) {
      _autoNarrow = false;
      await _retryWithAlternates();
    }
  }

  String get _status {
    final scanned = _scanned + _passScanned;
    final missing = _missing + _passMissing;
    final failed = _failed + _passFailed;
    return [
      if (_busy) '正在往前检索 · ',
      '${_done.length + _pass.length} 处',
      '已查 $scanned 章',
      if (missing > 0) '$missing 章没有正文',
      if (failed > 0) '$failed 章读取失败',
      if (_truncated) '只显示前 ${_done.length + _pass.length} 处',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final hits = [..._done, ..._pass];
    final missing = _missing + _passMissing;
    final exhausted = _lowest <= 0;
    final secondary = TextStyle(
      fontSize: 12,
      height: 1.6,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return SizedBox(
      height: math.min(580, MediaQuery.sizeOf(context).height * .7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 14, 8),
            child: Row(
              children: [
                const Expanded(
                  child: ArchiveSection(title: '前文回溯', code: 'READER / RECALL'),
                ),
                GlassIconButton(
                  icon: CupertinoIcons.xmark,
                  label: '关闭前文回溯',
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppText(
                  '「$_query」',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                AppText(
                  _usedAlternate
                      ? '整句在前面没有原样重复，已改用句内片段重查。'
                      : '只检索你读到的位置之前的内容，不会显示后文。',
                  style: secondary,
                ),
                const SizedBox(height: 6),
                AppText(_status, style: secondary),
              ],
            ),
          ),
          if (!_busy && !_truncated) ...[
            if (!exhausted)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: GlassTextButton(
                  onPressed: () => _run(_lowest - 1, boundary: false, network: _network),
                  child: const AppText('继续往前检索'),
                ),
              ),
            if (missing > 0 && !_network)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: GlassTextButton(
                  onPressed: () => _run(_passFrom, boundary: false, network: true),
                  child: AppText('联网检索未缓存的 $missing 章'),
                ),
              ),
          ],
          Expanded(
            child: hits.isEmpty
                ? (_busy
                      ? const SizedBox.shrink()
                      : ContentNotice(
                          icon: CupertinoIcons.arrow_counterclockwise,
                          title: '前面没有再出现过',
                          message: exhausted
                              ? '从这一处读到全书开头，都没有出现同样的文字。'
                              : '已经检索过的章节里没有同样的文字，可以继续往前检索。',
                          secondaryAction: _alternates.isEmpty
                              ? null
                              : Padding(
                                  padding: const EdgeInsets.only(top: 12),
                                  child: GlassTextButton(
                                    key: const ValueKey(
                                      'reader-recall-narrower',
                                    ),
                                    onPressed: _retryWithAlternates,
                                    child: const AppText('改用句内片段重查'),
                                  ),
                                ),
                        ))
                : ListView.builder(
                    key: const ValueKey('reader-recall-list'),
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
                    itemCount: hits.length,
                    itemBuilder: (context, index) {
                      final hit = hits[index];
                      return JellyTapSurface(
                        key: ValueKey('reader-recall-result-$index'),
                        onTap: () => Navigator.pop(context, hit.location),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              AppText(
                                '${widget.novel.chapters[hit.chapter].title} · 第 ${hit.paragraph + 1} 段',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text.rich(
                                TextSpan(
                                  children: [
                                    if (hit.lead.isNotEmpty)
                                      TextSpan(text: '…${hit.lead}'),
                                    TextSpan(
                                      text: hit.match,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    if (hit.trail.isNotEmpty)
                                      TextSpan(text: '${hit.trail}…'),
                                  ],
                                ),
                                maxLines: 4,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// 取该书的回溯章节候选；非离线仓库（例如纯网络演示仓库）时返回 null。
Future<RecallCandidates?> _recallCandidates(
  NovelRepository repository,
  int novelId,
  String term,
) async {
  if (repository is! OfflineNovelRepository) return null;
  return RecallIndex.forCache(repository.cache.directory).candidates(novelId, term);
}
