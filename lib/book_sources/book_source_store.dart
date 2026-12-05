import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'book_source.dart';
import 'book_source_search_scope.dart';

class BookSourceImportResult {
  const BookSourceImportResult({
    required this.added,
    required this.updated,
    required this.skipped,
  });

  final int added;
  final int updated;
  final int skipped;
  int get total => added + updated;
}

/// 单个书源的搜索效果统计（「书源热度表」的一行）。
///
/// 只统计**主搜索**：换源候选搜索是单书定向查找，命中率不代表通用搜索质量，
/// 所以不进这张表。
@immutable
class BookSourceSearchStat {
  const BookSourceSearchStat({
    this.searchHits = 0,
    this.searchRuns = 0,
    this.avgMillis = 0,
    this.lastHitAt = 0,
  });

  /// 没有任何样本时的取值（新导入的书源）。
  static const empty = BookSourceSearchStat();

  /// 历史上搜到过结果（`items` 非空）的次数。
  final int searchHits;

  /// 被调度参与主搜索的总次数。
  final int searchRuns;

  /// 平均耗时（毫秒，指数移动平均，新样本权重 1/8）。
  ///
  /// 0 表示还没有耗时样本：缓存命中的那一轮只记 runs/hits，不记耗时，
  /// 否则平均耗时会被拉成 0 ms，热度表直接失真。
  final int avgMillis;

  /// 最近一次搜到结果的时间戳（毫秒），0 表示从未命中。
  final int lastHitAt;

  double get hitRate => searchRuns <= 0 ? 0 : searchHits / searchRuns;

  bool get hasSample => searchRuns > 0;

  /// 追加一轮样本。[millis] 为空时只累加次数，不动平均耗时（缓存命中）。
  BookSourceSearchStat plus({
    required bool hit,
    int? millis,
    required int now,
  }) {
    final sample = millis;
    final nextAvg = sample == null || sample <= 0
        ? avgMillis
        : avgMillis <= 0
        ? sample
        : (avgMillis * 7 + sample) ~/ 8;
    return BookSourceSearchStat(
      searchHits: searchHits + (hit ? 1 : 0),
      searchRuns: searchRuns + 1,
      avgMillis: nextAvg.clamp(0, maxAverageMillis),
      lastHitAt: hit ? now : lastHitAt,
    );
  }

  /// 磁盘上是短键，10000 条书源也只是一两百 KB。
  Map<String, Object?> toJson() => {
    'h': searchHits,
    'r': searchRuns,
    'a': avgMillis,
    'l': lastHitAt,
  };

  /// 解析单条统计；返回 null 表示这条记录不可用（按无样本处理）。
  static BookSourceSearchStat? tryParse(Object? value) {
    if (value is! Map) return null;
    int read(String field) {
      final raw = value[field];
      if (raw is num) return raw.toInt();
      return int.tryParse('$raw') ?? 0;
    }

    final runs = read('r');
    if (runs <= 0) return null;
    final last = read('l');
    return BookSourceSearchStat(
      searchHits: read('h').clamp(0, runs),
      searchRuns: runs,
      avgMillis: read('a').clamp(0, maxAverageMillis),
      lastHitAt: last < 0 ? 0 : last,
    );
  }

  /// 与 `respondTime` 共用同一个上限（30 分钟），避免异常样本污染排期。
  static const maxAverageMillis = 1800000;
}

/// App-owned Legado source library. The original JSON object is retained so an
/// export can be imported back into Legado without losing unknown fields.
class BookSourceStore extends ChangeNotifier {
  BookSourceStore(this.directory);

  static const version = 1;
  static const maxSources = 10000;
  static const maxConfigBytes = 128 * 1024 * 1024;

  /// 连续搜索失败多少次后自动移除书源。
  static const defaultAutoPruneStrikes = 3;
  static const minAutoPruneStrikes = 2;
  static const maxAutoPruneStrikes = 9;
  final Directory directory;
  final Map<String, BookSource> _sources = {};

  /// 每个书源连续搜索失败的次数。成功的搜索会把它清零。
  final Map<String, int> _failureStrikes = {};

  /// 每个书源的搜索效果统计（热度表）。与健康计数同住 `source_health.json`，
  /// 共用同一个写入队列，一次搜索只落一次盘。
  final Map<String, BookSourceSearchStat> _searchStats = {};
  bool _autoPruneFailures = true;
  int _autoPruneStrikes = defaultAutoPruneStrikes;
  BookSourceSearchScope _searchScope = const BookSourceSearchScope.all();
  BookSourceSearchScope? _changeSourceScope;
  bool _changeSourceCheckAuthor = false;
  Future<void>? _loading;
  Future<void> _writes = Future.value();
  Future<void> _scopeWrites = Future.value();
  Future<void> _changeSourceWrites = Future.value();
  Future<void> _healthWrites = Future.value();
  bool _loaded = false;

  static Future<BookSourceStore> forApp() async {
    final support = await getApplicationSupportDirectory();
    return BookSourceStore(Directory('${support.path}/wenku8-book-sources-v1'));
  }

  List<BookSource> get sources => List.unmodifiable(_sources.values);
  List<BookSource> get enabled =>
      List.unmodifiable(_sources.values.where((source) => source.enabled));
  BookSourceSearchScope get searchScope => _searchScope;

  /// 换源搜索范围独立于主搜索范围：未单独设置前沿用主搜索范围。
  BookSourceSearchScope get changeSourceScope =>
      _changeSourceScope ?? _searchScope;
  bool get changeSourceCheckAuthor => _changeSourceCheckAuthor;
  int get length => _sources.length;
  BookSource? source(String key) => _sources[key];
  bool get loaded => _loaded;

  /// 自动清理连续失败的书源（对应阅读里「失效书源自动删除」的习惯用法）。
  bool get autoPruneFailures => _autoPruneFailures;

  /// 触发自动清理所需的连续失败次数。
  int get autoPruneStrikes => _autoPruneStrikes;

  /// 某个书源当前累计的连续失败次数；0 表示上一轮搜索成功。
  int strikesFor(String key) => _failureStrikes[key] ?? 0;

  /// 某个书源的搜索效果统计；从未参与过主搜索时返回 [BookSourceSearchStat.empty]。
  ///
  /// 分档调度靠它判断「这个源值不值得先跑」，书源管理页也可以用它展示
  /// 「哪些源好用」。
  BookSourceSearchStat statsFor(String key) =>
      _searchStats[key] ?? BookSourceSearchStat.empty;

  Future<void> load() {
    if (_loaded) return Future.value();
    if (_loading != null) return _loading!;
    final pending = _load();
    _loading = pending;
    // 成功与失败都要清掉单飞标志：成功靠 _loaded 短路，失败才能重试。
    return pending.whenComplete(() {
      _loading = null;
    });
  }

  Future<void> _load() async {
    final file = _file;
    if (!await file.exists()) {
      await _loadScope();
      await _loadChangeSource();
      await _loadHealth();
      _loaded = true;
      return;
    }
    if (await file.length() > maxConfigBytes) {
      throw const FormatException('书源配置超过 128 MB');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(await file.readAsString());
    } on FormatException {
      throw const FormatException('书源配置不是有效的 JSON');
    }
    if (decoded is! Map || decoded['version'] != version) {
      throw const FormatException('书源配置版本不受支持');
    }
    final values = decoded['sources'];
    if (values is! List) {
      throw const FormatException('书源配置缺少来源列表');
    }
    _sources
      ..clear()
      ..addEntries([
        for (final value in values)
          if (BookSource.tryParse(value) case final source?)
            MapEntry(source.key, source),
      ]);
    await _loadScope();
    await _loadChangeSource();
    await _loadHealth();
    _loaded = true;
    notifyListeners();
  }

  Future<BookSourceImportResult> importText(String text) async {
    final batch = decodeBookSources(text);
    await load();
    final additions = batch.sources
        .where((source) => !_sources.containsKey(source.key))
        .length;
    if (_sources.length + additions > maxSources) {
      throw FormatException('书源数量不能超过 $maxSources 个');
    }
    var added = 0;
    var updated = 0;
    for (final source in batch.sources) {
      if (_sources.containsKey(source.key)) {
        updated++;
        // Updating a source keeps its existing position, matching Legado's
        // customOrder retention instead of moving it to the end.
        _sources[source.key] = source;
      } else {
        added++;
        _sources[source.key] = source;
      }
    }
    await _save();
    notifyListeners();
    return BookSourceImportResult(
      added: added,
      updated: updated,
      skipped: batch.skipped,
    );
  }

  /// 写入随包分发的官网榜单来源。
  ///
  /// 标记文件记录版本和已写入的地址：用户删掉的来源不会回来，用户自己
  /// 维护的同址来源不会被覆盖，但版本递增时由我们写入的来源会更新规则。
  Future<void> seedBuiltinSources(String text, {required int version}) async {
    final marker = File('${directory.path}/builtin-sources.json');
    var seededVersion = 0;
    final seededKeys = <String>{};
    if (await marker.exists()) {
      try {
        final decoded = jsonDecode(await marker.readAsString());
        if (decoded is Map) {
          seededVersion = (decoded['version'] as num?)?.toInt() ?? 0;
          for (final key in decoded['keys'] as List? ?? const []) {
            if (key is String) seededKeys.add(key);
          }
        }
      } on Object {
        // 标记损坏时按首次写入处理
      }
    }
    if (seededVersion >= version) return;
    await load();
    final batch = decodeBookSources(text);
    var changed = false;
    for (final source in batch.sources) {
      final existing = _sources[source.key];
      if (existing != null && !seededKeys.contains(source.key)) continue;
      if (existing == null && _sources.length >= maxSources) continue;
      _sources[source.key] = source;
      seededKeys.add(source.key);
      changed = true;
    }
    // 官方榜单已改为发现页直接请求，不再随包写入书源；清理旧版本留下的
    // 内置来源，避免它们继续出现在书源管理里。
    final incomingKeys = batch.sources.map((source) => source.key).toSet();
    for (final key in seededKeys.toList()) {
      if (incomingKeys.contains(key)) continue;
      seededKeys.remove(key);
      if (_sources.remove(key) != null) changed = true;
    }
    if (changed) {
      await _save();
      notifyListeners();
    }
    await _atomicWrite(
      marker,
      jsonEncode({'version': version, 'keys': seededKeys.toList()}),
    );
  }

  Future<void> updateSource(BookSource source) async {
    await load();
    final current = _sources[source.key];
    if (current == null) {
      throw const FormatException('书源已不存在，请刷新后重试');
    }
    if (mapEquals(current.raw, source.raw)) return;
    _sources[source.key] = source;
    await _save();
    notifyListeners();
  }

  Future<void> setEnabled(String key, bool enabled) async {
    await setEnabledMany([key], enabled);
  }

  /// 把一次搜索的实测耗时写回书源（对应阅读的 `respondTime` 字段）。
  /// 下一轮搜索会按这个值把慢源排到后面，避免个别卡死的源拖住整轮搜索。
  Future<void> recordRespondTimes(Map<String, int> clocks) async {
    if (clocks.isEmpty) return;
    await load();
    if (!_applyRespondTimes(clocks)) return;
    await _save();
    notifyListeners();
  }

  /// 记录一轮**主搜索**的结果：实测耗时（`respondTime`）+ 热度统计。
  ///
  /// 这是 [recordRespondTimes] 的带命中统计版本，两者复用同一段 `respondTime`
  /// 写入逻辑和同一份 `source_health.json`，不是两条并行链路。
  ///
  /// - [clocks]：本轮实测耗时，只有真正发过请求的书源才有值（缓存命中没有）。
  /// - [scheduled]：本轮被调度过的书源，各累加一次 `searchRuns`。
  /// - [hits]：`items` 非空的那些书源，各累加一次 `searchHits`。
  /// - [now]：本轮结束时间戳（毫秒），命中时写入 `lastHitAt`。
  ///
  /// 中途取消的搜索不该记账（会把用户主动停止当成书源变差），调用方只在
  /// `completed == sources.length` 时传 `scheduled` / `hits`。
  Future<void> recordSearchOutcome({
    required Map<String, int> clocks,
    Iterable<String> scheduled = const <String>[],
    Iterable<String> hits = const <String>[],
    required int now,
  }) async {
    final scheduledKeys = scheduled.toSet();
    if (clocks.isEmpty && scheduledKeys.isEmpty) return;
    await load();
    final responded = _applyRespondTimes(clocks);
    var statsChanged = false;
    if (scheduledKeys.isNotEmpty) {
      final hitKeys = hits.toSet();
      for (final key in scheduledKeys) {
        // 书源可能在本轮跑完前被删掉，删了就不再留统计。
        if (!_sources.containsKey(key)) continue;
        _searchStats[key] = statsFor(key).plus(
          hit: hitKeys.contains(key),
          // 缓存命中的源没有耗时样本，传 null 保留旧平均值。
          millis: clocks[key],
          now: now,
        );
        statsChanged = true;
      }
    }
    if (responded) await _save();
    if (statsChanged) await _saveHealth();
    if (responded || statsChanged) notifyListeners();
  }

  /// 把实测耗时合并进 `respondTime`；返回是否真的改动了书源。
  /// 抖动小于 15% 时不写盘，减少无意义的 IO 与通知。
  bool _applyRespondTimes(Map<String, int> clocks) {
    var changed = false;
    clocks.forEach((key, elapsed) {
      if (elapsed <= 0) return;
      final current = _sources[key];
      if (current == null) return;
      final previous = current.raw['respondTime'];
      final previousValue = previous is int
          ? previous
          : int.tryParse('$previous') ?? 0;
      if (previousValue > 0 &&
          (elapsed - previousValue).abs() * 100 < previousValue * 15) {
        return;
      }
      _sources[key] = BookSource(
        Map<String, Object?>.from(current.raw)
          ..['respondTime'] = elapsed.clamp(1, 1800000),
      );
      changed = true;
    });
    return changed;
  }

  Future<void> setEnabledMany(Iterable<String> keys, bool enabled) async {
    await load();
    var changed = false;
    for (final key in keys.toSet()) {
      final current = _sources[key];
      if (current == null || current.enabled == enabled) continue;
      _sources[key] = current.withEnabled(enabled);
      changed = true;
    }
    if (!changed) return;
    await _save();
    notifyListeners();
  }

  Future<void> updateGroups(
    Iterable<String> keys, {
    String? addGroup,
    String? removeGroup,
  }) async {
    final add = addGroup?.trim() ?? '';
    final remove = removeGroup?.trim() ?? '';
    if (add.isEmpty && remove.isEmpty) return;
    await load();
    var changed = false;
    for (final key in keys.toSet()) {
      final current = _sources[key];
      if (current == null) continue;
      final groups = current.groups.toSet();
      // 同时传 addGroup 与 removeGroup 时两件事都要生效：原实现只做了其中
      // 一件（add 非空就忽略 remove），批量改分组时会静默丢掉删除动作。
      final added = add.isEmpty || groups.add(add);
      final removed = remove.isEmpty || groups.remove(remove);
      if (!added && !removed) continue;
      _sources[key] = current.withGroups(groups);
      changed = true;
    }
    if (!changed) return;
    await _save();
    notifyListeners();
  }

  /// 记录一轮搜索里每个书源的成败，并在连续失败次数达到阈值时移除书源。
  ///
  /// 返回本轮被自动移除的书源 key，调用方据此提示用户。只统计「本来会发车」
  /// 的书源：搜索被中途取消时不写入，避免把用户主动停止误判为书源失效。
  Future<List<String>> noteSearchHealth({
    required Iterable<String> succeeded,
    required Iterable<String> failed,
  }) async {
    await load();
    var healthChanged = false;
    for (final key in succeeded.toSet()) {
      if (_failureStrikes.remove(key) != null) healthChanged = true;
    }
    final pruned = <String>[];
    for (final key in failed.toSet()) {
      if (!_sources.containsKey(key)) continue;
      // 同一轮里既成功又失败的源按成功处理，避免误删。
      if (succeeded.contains(key)) continue;
      // 开关关闭时只清零、不累加：否则用户关掉开关攒的账，一开就会
      // 在下一次失败时立刻触发删除。
      if (!_autoPruneFailures) {
        if (_failureStrikes.remove(key) != null) healthChanged = true;
        continue;
      }
      final next = (_failureStrikes[key] ?? 0) + 1;
      _failureStrikes[key] = next;
      healthChanged = true;
      if (next < _autoPruneStrikes) continue;
      _sources.remove(key);
      _failureStrikes.remove(key);
      // 书源没了，热度也跟着清，避免统计表随清理无限增长。
      _searchStats.remove(key);
      pruned.add(key);
    }
    if (_sources.isEmpty && _failureStrikes.isNotEmpty) {
      _failureStrikes.clear();
      healthChanged = true;
    }
    // 先落书源本体再落健康计数：若在两次写之间被系统杀掉，最多留下
    // 一个过期的计数，书源不会「复活」。
    if (pruned.isNotEmpty) await _save();
    if (healthChanged) await _saveHealth();
    if (healthChanged || pruned.isNotEmpty) notifyListeners();
    return pruned;
  }

  Future<void> setAutoPruneFailures(bool value) async {
    if (_autoPruneFailures == value) return;
    _autoPruneFailures = value;
    // 重新开启时清空历史计数：关闭期间的失败不该在开启后立刻算账。
    if (value) _failureStrikes.clear();
    await _saveHealth();
    notifyListeners();
  }

  Future<void> setAutoPruneStrikes(int value) async {
    final next = value.clamp(minAutoPruneStrikes, maxAutoPruneStrikes);
    if (_autoPruneStrikes == next) return;
    _autoPruneStrikes = next;
    await _saveHealth();
    notifyListeners();
  }

  Future<void> setSearchScope(BookSourceSearchScope scope) async {
    if (_searchScope == scope) return;
    final previous = _searchScope;
    _searchScope = scope;
    try {
      await _saveScope();
    } on Object {
      _searchScope = previous;
      rethrow;
    }
    notifyListeners();
  }

  Future<void> setChangeSourceScope(BookSourceSearchScope scope) async {
    if (_changeSourceScope == scope) return;
    final previous = _changeSourceScope;
    _changeSourceScope = scope;
    try {
      await _saveChangeSource();
    } on Object {
      _changeSourceScope = previous;
      rethrow;
    }
    notifyListeners();
  }

  Future<void> setChangeSourceCheckAuthor(bool value) async {
    if (_changeSourceCheckAuthor == value) return;
    final previous = _changeSourceCheckAuthor;
    _changeSourceCheckAuthor = value;
    try {
      await _saveChangeSource();
    } on Object {
      _changeSourceCheckAuthor = previous;
      rethrow;
    }
    notifyListeners();
  }

  Future<void> remove(String key) async {
    await removeMany([key]);
  }

  Future<void> removeMany(Iterable<String> keys) async {
    await load();
    var changed = false;
    var healthChanged = false;
    for (final key in keys.toSet()) {
      if (_sources.remove(key) != null) changed = true;
      if (_failureStrikes.remove(key) != null) healthChanged = true;
      if (_searchStats.remove(key) != null) healthChanged = true;
    }
    if (changed) await _save();
    if (healthChanged) await _saveHealth();
    if (changed || healthChanged) notifyListeners();
  }

  String exportJson({Set<String>? keys}) {
    final values = [
      for (final source in _sources.values)
        if (keys == null || keys.contains(source.key)) source.toJson(),
    ];
    return const JsonEncoder.withIndent('  ').convert(values);
  }

  Future<void> _loadScope() async {
    final file = _scopeFile;
    if (!await file.exists()) return;
    try {
      if (await file.length() > 256 * 1024) return;
      final decoded = jsonDecode(await file.readAsString());
      _searchScope = BookSourceSearchScope.fromJson(decoded);
    } on Object {
      // A broken preference must not make the whole source library unusable.
      _searchScope = const BookSourceSearchScope.all();
    }
  }

  Future<void> _loadChangeSource() async {
    final file = _changeSourceFile;
    if (!await file.exists()) return;
    try {
      if (await file.length() > 256 * 1024) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return;
      _changeSourceScope = BookSourceSearchScope.fromJson(decoded['scope']);
      _changeSourceCheckAuthor = decoded['checkAuthor'] == true;
    } on Object {
      // 换源偏好损坏时退回主搜索范围，不影响书源库本身。
      _changeSourceScope = null;
      _changeSourceCheckAuthor = false;
    }
  }

  Future<void> _loadHealth() async {
    final file = _healthFile;
    if (!await file.exists()) return;
    try {
      // 这个文件现在同时装连续失败计数和热度表。10000 条书源的统计约
      // 400 KB，原来 512 KB 的上限会被顶穿。
      if (await file.length() > 4 * 1024 * 1024) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return;
      _autoPruneFailures = decoded['autoPrune'] != false;
      final strikes = decoded['strikes'];
      if (strikes is num) {
        _autoPruneStrikes = strikes.toInt().clamp(
          minAutoPruneStrikes,
          maxAutoPruneStrikes,
        );
      }
      final rows = decoded['failureStrikes'];
      if (rows is Map) {
        for (final entry in rows.entries) {
          final key = entry.key;
          final value = entry.value;
          if (key is! String || key.isEmpty) continue;
          final count = value is num ? value.toInt() : int.tryParse('$value');
          if (count == null || count <= 0) continue;
          // 只保留仍然存在的书源，避免状态文件无限增长。
          if (_sources.containsKey(key)) _failureStrikes[key] = count;
        }
      }
      final stats = decoded['searchStats'];
      if (stats is Map) {
        for (final entry in stats.entries) {
          final key = entry.key;
          if (key is! String || key.isEmpty) continue;
          // 同样只留现存书源：导出的书源再导回来时统计从零开始，
          // 不会把「上一份库」的热度带给同名新源。
          if (!_sources.containsKey(key)) continue;
          final stat = BookSourceSearchStat.tryParse(entry.value);
          if (stat != null) _searchStats[key] = stat;
        }
      }
    } on Object {
      // 健康状态损坏时按默认值继续，不影响书源库。
      _failureStrikes.clear();
      _searchStats.clear();
      _autoPruneFailures = true;
      _autoPruneStrikes = defaultAutoPruneStrikes;
    }
  }

  Future<void> _saveHealth() {
    final document = jsonEncode({
      'version': 1,
      'autoPrune': _autoPruneFailures,
      'strikes': _autoPruneStrikes,
      'failureStrikes': _failureStrikes,
      'searchStats': {
        for (final entry in _searchStats.entries) entry.key: entry.value.toJson(),
      },
    });
    final result = _healthWrites.then(
      (_) => _atomicWrite(_healthFile, document),
    );
    _healthWrites = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  Future<void> _saveScope() {
    final document = jsonEncode(_searchScope.toJson());
    final result = _scopeWrites.then((_) => _atomicWrite(_scopeFile, document));
    _scopeWrites = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  Future<void> _saveChangeSource() {
    final document = jsonEncode({
      'version': 1,
      'scope': changeSourceScope.toJson(),
      'checkAuthor': _changeSourceCheckAuthor,
    });
    final result = _changeSourceWrites.then(
      (_) => _atomicWrite(_changeSourceFile, document),
    );
    _changeSourceWrites = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  Future<void> _save() {
    final document = jsonEncode({
      'version': version,
      'sources': [for (final source in _sources.values) source.toJson()],
    });
    final result = _writes.then((_) => _atomicWrite(_file, document));
    _writes = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> _atomicWrite(File file, String document) async {
    await directory.create(recursive: true);
    final temporary = File('${file.path}.part');
    try {
      await temporary.writeAsString(document, flush: true);
      await temporary.rename(file.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }

  File get _file => File('${directory.path}/sources.json');
  File get _scopeFile => File('${directory.path}/search_scope.json');
  File get _changeSourceFile => File('${directory.path}/change_source.json');
  File get _healthFile => File('${directory.path}/source_health.json');

  @override
  void dispose() {
    _sources.clear();
    _failureStrikes.clear();
    _searchStats.clear();
    super.dispose();
  }
}
