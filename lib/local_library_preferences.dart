import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'catalog.dart';
import 'book_identity.dart';
import 'book_search.dart';
import 'book_text_encoding.dart';
import 'local_import_options.dart';
import 'local_text_rules.dart';
import 'book_grid_density.dart';
import 'book_collection_mode.dart';
import 'book_shelf_preferences.dart';
import 'book_shelf_content_preferences.dart';
import 'personal_covers.dart';

enum LocalLibraryView { shelf, list, grid, shelfGrid }

enum LocalLibrarySort { recentAdded, recentRead, title }

typedef _AssignmentState = ({String group, int at, bool available});

/// Device layout stays local; named groups and timestamped assignments can be
/// merged with the original books. Deletion tombstones prevent resurrection.
class LocalLibraryPreferences extends ChangeNotifier {
  LocalLibraryPreferences(this.preferences);
  static const key = 'localLibraryView.v1';
  static const all = '_all', unfiled = '_unfiled';
  static const finished = '_reading:finished',
      unread = '_reading:unread',
      reading = '_reading:reading',
      local = '_source:local';
  static const _authorPrefix = '_author:';

  /// 主书架支持的内置分类。
  static const builtinCategories = <String, String>{
    all: '全部书籍',
    finished: '已读完',
    unread: '未读',
    reading: '在读',
    unfiled: '未分类',
  };
  static bool isBuiltin(String id) => builtinCategories.containsKey(id);
  static bool isReadingFilter(String id) =>
      id == finished || id == unread || id == reading;

  /// 内置分类除「全部书籍」外可禁用，禁用后不再出现在分类与筛选下拉里。
  bool isBuiltinEnabled(String id) =>
      id == all || (isBuiltin(id) && !_disabledBuiltins.contains(id));
  bool isCategoryEnabled(String id) =>
      isBuiltin(id) ? isBuiltinEnabled(id) : isGroupVisible(id);

  /// 启用中的内置分类和未隐藏的自定义分组，供主书架使用。
  Map<String, String> get enabledCategories => {
    for (final id in orderedCategories)
      if (isCategoryEnabled(id)) id: nameOf(id),
  };

  /// 本地书库的分类筛选同样只列出已启用的内置阅读状态。
  Map<String, String> get localCategoryOptions => {
    for (final id in const [all, unread, reading, finished])
      if (isBuiltinEnabled(id)) id: builtinCategories[id]!,
  };

  Map<String, String> get mergedShelfCategories => {
    for (final entry in enabledCategories.entries)
      if (entry.key != local && entry.key != unfiled) entry.key: entry.value,
  };

  bool isLocalCategory(String id) => localCategoryOptions.containsKey(id);

  /// 分类选择器用的分类表：偏好开启时跳过 0 本的分类，当前选中项始终保留。
  Map<String, String> pickerCategories({Map<String, int>? counts}) => {
    for (final entry in enabledCategories.entries)
      if (!hideEmptyCategories ||
          entry.key == shelfSelected ||
          entry.key == _localSelected ||
          (counts?[entry.key] ?? 0) > 0)
        entry.key: entry.value,
  };

  Future<void> setHideEmptyCategories(bool value) {
    if (hideEmptyCategories == value) return Future.value();
    hideEmptyCategories = value;
    return _save();
  }

  static String? _legacyLocalReadingFilter(String category) =>
      switch (category) {
        unread => 'unread',
        reading => 'reading',
        finished => 'finished',
        _ => null,
      };
  static String authorName(String value) {
    final name = value.trim().replaceAll(RegExp(r'\s+'), ' ');
    return name.isEmpty || name == '本地书籍' ? '未知作者' : name;
  }

  static String authorCategory(String author) =>
      '$_authorPrefix${Uri.encodeComponent(authorName(author))}';
  static String? categoryAuthor(String category) {
    if (!category.startsWith(_authorPrefix)) return null;
    try {
      final name = Uri.decodeComponent(
        category.substring(_authorPrefix.length),
      );
      return name.isNotEmpty ? name : null;
    } on FormatException {
      return null;
    }
  }

  /// 动态「标签」分类：`_tag:<urlencoded 标签>`，只用于筛选，不写进分组记录。
  static const _tagPrefix = '_tag:';

  static String tagCategory(String tag) =>
      '$_tagPrefix${Uri.encodeComponent(tag.trim())}';

  static String? categoryTag(String category) {
    if (!category.startsWith(_tagPrefix)) return null;
    try {
      final name = Uri.decodeComponent(category.substring(_tagPrefix.length));
      return name.isNotEmpty ? name : null;
    } on FormatException {
      return null;
    }
  }

  bool matchesCategory(
    Novel book,
    String category, {
    bool Function(int id)? hasRead,
    bool Function(Novel book)? finishedReading,
    bool Function(int id)? isLocal,
  }) {
    if (categoryAuthor(category) case final author?) {
      return authorName(book.author) == author;
    }
    if (category == all) return true;
    if (category == local) {
      return isLocal?.call(book.id) ?? isLocalBook(book.id);
    }
    final assigned = groupOf(book.id);
    if (isReadingFilter(assigned)) return assigned == category;
    switch (category) {
      case unread:
        return !(hasRead?.call(book.id) ?? false);
      case reading:
        return (hasRead?.call(book.id) ?? false) &&
            !(finishedReading?.call(book) ?? false);
      case finished:
        return finishedReading?.call(book) ?? false;
    }
    return assigned == category;
  }

  final SharedPreferences preferences;
  LocalLibraryView view = LocalLibraryView.shelf;
  BookGridDensity gridDensity = const BookGridDensity.auto();
  BookShelfPreferences shelfPreferences = const BookShelfPreferences.defaults();
  BookShelfContentPreferences shelfContent =
      const BookShelfContentPreferences.defaults();
  LocalLibrarySort sort = LocalLibrarySort.recentAdded;
  String selected = all;
  String readingFilter = 'all';
  String shelfSelected = all;
  String _localSelected = all;
  String get localSelected => _localSelected;
  final Map<String, Map<String, dynamic>> _groups = {};
  List<String> _groupOrder = [];
  int _groupOrderAt = 0;
  final Set<String> _disabledBuiltins = <String>{};
  final Map<int, Map<String, dynamic>> _assignments = {};

  /// 分类选择器是否跳过 0 本的分类（管理页始终全量显示）。
  bool hideEmptyCategories = false;
  final _assignmentRevisions = <int, int>{};
  int _nextAssignmentRevision = 0;
  int _clock = 0;
  Future<void> _writes = Future.value();
  bool _disposed = false;

  /// 旧记录只有自定义分组顺序时，保持原来的内置分类在前布局。
  List<String> get orderedCategories {
    final saved = _groupOrder.where((id) => isBuiltin(id) || _hasGroup(id));
    final hasMixedOrder = saved.any(isBuiltin);
    return [
      ...{
        all,
        if (hasMixedOrder) ...saved else ...builtinCategories.keys,
        ...saved,
        ...builtinCategories.keys,
        ..._groups.keys.where(_hasGroup),
      },
    ];
  }

  List<String> get orderedGroups => orderedCategories.where(_hasGroup).toList();

  /// 分组选择器只列出未隐藏的分组。
  Map<String, String> get groups => {
    for (final id in orderedGroups)
      if (isGroupVisible(id)) id: _groups[id]!['name'] as String,
  };

  /// 管理页需要同时看到已隐藏的分组。
  Map<String, String> get allGroups => {
    for (final id in orderedGroups) id: _groups[id]!['name'] as String,
  };

  /// 书籍分类选择器列出全部可归档的分类，包括已停用和已隐藏的自定义分类。
  /// 「全部书籍」是整体视图，不作为归类目标，因此不在这里列出。
  Map<String, String> get allBookCategories => {
    for (final id in orderedCategories)
      if (id != all && (isBuiltin(id) || _hasGroup(id))) id: nameOf(id),
  };

  bool hasBookCategory(String id) => isBuiltin(id) || _hasGroup(id);

  bool isGroupVisible(String id) =>
      _hasGroup(id) && _groups[id]!['show'] != false;

  /// 自定义分类的封面（图片地址，可留空）。
  String? categoryCover(String id) {
    final value = _groups[id]?['cover'];
    return value is String && value.trim().isNotEmpty ? value.trim() : null;
  }

  /// 自定义分类的封面，可为本机图片（`wenku-cover:`）或图片地址。
  static bool _looksLikeCover(String value) {
    if (PersonalCovers.keyOf(value) case final key?) {
      return RegExp(r'^[a-f0-9]{64}$').hasMatch(key);
    }
    return value.startsWith('http://') || value.startsWith('https://');
  }

  /// 自定义分类的默认排序；为空表示跟随书架当前排序。
  BookShelfContentSort? categorySort(String id) {
    final value = _groups[id]?['sort'];
    if (value is! String) return null;
    for (final sort in BookShelfContentSort.values) {
      if (sort.name == value) return sort;
    }
    return null;
  }

  bool _hasGroup(String id) {
    final group = _groups[id];
    return group != null && group['deleted'] != true;
  }

  String groupOf(int id) {
    final value = _assignments[id]?['group'];
    return value is String && hasBookCategory(value) ? value : unfiled;
  }

  /// An in-memory guard for delayed edits, not a value to persist or synchronize.
  /// Explicit assignments advance it even when their visible group stays equal.
  int assignmentRevision(int id) => _assignmentRevisions[id] ?? 0;

  void _assignmentChanged(int id) {
    _assignmentRevisions[id] = ++_nextAssignmentRevision;
  }

  Map<int, _AssignmentState> _assignmentState() => {
    for (final entry in _assignments.entries)
      entry.key: (
        group: entry.value['group'] as String,
        at: entry.value['at'] as int,
        available: hasBookCategory(entry.value['group'] as String),
      ),
  };

  String nameOf(String id) =>
      builtinCategories[id] ??
      (categoryAuthor(id) != null
          ? '作者 · ${categoryAuthor(id)}'
          : categoryTag(id) != null
          ? '标签 · ${categoryTag(id)}'
          : _hasGroup(id)
          ? _groups[id]!['name'] as String
          : '全部书籍');
  BookCollectionMode get viewMode =>
      BookCollectionMode.parseOrDefault(view.name);
  void refresh() {
    load();
    if (!_disposed) notifyListeners();
  }

  String get encoding {
    final value = preferences.getString('localTxtEncoding');
    return localTextEncodingOptions.containsKey(value) ? value! : 'auto';
  }

  Future<void> setEncoding(String value) async {
    if (!localTextEncodingOptions.containsKey(value)) {
      throw const FormatException('不支持的文本编码');
    }
    if (!await preferences.setString('localTxtEncoding', value)) {
      throw const FormatException('编码设置保存失败');
    }
    if (!_disposed) notifyListeners();
  }

  bool get linkLocalBooks =>
      preferences.getBool('linkLocalBooks.v1') ??
      preferences.getBool('linkLocalTxt.v1') ??
      true;
  bool get linkLocalText => linkLocalBooks;
  Future<void> setLinkLocalText(bool value) => setLinkLocalBooks(value);
  Future<void> setLinkLocalBooks(bool value) async {
    if (!await preferences.setBool('linkLocalBooks.v1', value)) {
      throw const FormatException('保存方式设置未保存，请重试');
    }
    if (!_disposed) notifyListeners();
  }

  LocalImportOptions get importOptions => LocalImportOptions.decode(
    preferences.getString(LocalImportOptions.preferenceKey),
  );
  Future<void> setImportOptions(LocalImportOptions value) async {
    final checked = LocalImportOptions.fromJson(value.toJson());
    final validation = await LocalTextRuleMatcher.start(checked);
    await validation.close();
    if (!await preferences.setString(
      LocalImportOptions.preferenceKey,
      checked.encode(),
    )) {
      throw const FormatException('导入目录设置保存失败');
    }
    if (!_disposed) notifyListeners();
  }

  void load() {
    final text = preferences.getString(key);
    if (text == null) {
      _loadLocalRecord();
      return;
    }
    final raw = jsonDecode(text);
    if (raw is! Map || raw['version'] != 1) {
      throw const FormatException('本地分类记录格式有误');
    }
    view = LocalLibraryView.values.firstWhere(
      (v) => v.name == raw['view'],
      orElse: () => LocalLibraryView.shelf,
    );
    gridDensity = BookGridDensity.parseOrAuto(raw['gridDensity']);
    hideEmptyCategories = raw['hideEmptyCategories'] == true;
    shelfPreferences = BookShelfPreferences.parseOrDefault(
      raw['shelfPreferences'],
    );
    shelfContent = BookShelfContentPreferences.parseOrDefault(
      raw['shelfContent'],
    );
    final rawShelfCategory = shelfContent.category;
    sort = LocalLibrarySort.values.firstWhere(
      (v) => v.name == raw['sort'],
      orElse: () => LocalLibrarySort.recentAdded,
    );
    readingFilter =
        ['unread', 'reading', 'finished'].contains(raw['readingFilter'])
        ? raw['readingFilter'] as String
        : 'all';
    _accept(raw['organization']);
    _disabledBuiltins
      ..clear()
      ..addAll([
        for (final value in (raw['disabledBuiltins'] as List? ?? const []))
          if (value is String && isBuiltin(value) && value != all) value,
      ]);
    final hasIndependentLocalRecord =
        preferences.getString('localLibraryFilters.v1') != null;
    final previousLocalSelected = raw['localSelected'] is String
        ? raw['localSelected'] as String
        : hasIndependentLocalRecord
        ? all
        : raw['selected'] is String
        ? raw['selected'] as String
        : all;
    _localSelected = previousLocalSelected;
    // 旧版本地阅读状态分类迁移到隔离的本地书架分类偏好。
    final legacyReading = hasIndependentLocalRecord
        ? null
        : _legacyLocalReadingFilter(previousLocalSelected);
    if (legacyReading != null) {
      readingFilter = legacyReading;
      _localSelected = _localReadingCategory(legacyReading);
    }
    if (_legacyLocalReadingFilter(rawShelfCategory) case final legacy?) {
      shelfContent = shelfContent.copyWith(
        category: _localReadingCategory(legacy),
      );
    } else {
      shelfContent = _visibleShelfContent(shelfContent);
    }
    if (previousLocalSelected == local ||
        !isLocalCategory(_localSelected) ||
        !hasIndependentLocalRecord &&
            _groupOrder.isNotEmpty &&
            _hasGroup(previousLocalSelected)) {
      _localSelected = all;
    }
    selected = all;
    shelfSelected = all;
    final legacyShelfReading = _legacyLocalReadingFilter(rawShelfCategory);
    if (legacyShelfReading != null) {
      shelfContent = shelfContent.copyWith(
        category: _localReadingCategory(legacyShelfReading),
      );
    }
    _loadLocalRecord();
  }

  BookShelfContentPreferences _visibleShelfContent(
    BookShelfContentPreferences value,
  ) {
    final category = value.category;
    if (_legacyLocalReadingFilter(category) case final legacy?) {
      return value.copyWith(category: _localReadingCategory(legacy));
    }
    if (category == local) return value.copyWith(category: all);
    return isLocalCategory(category) ||
            category == unfiled ||
            categoryAuthor(category) != null
        ? value
        : value.copyWith(category: all);
  }

  static String _localReadingCategory(String reading) => switch (reading) {
    'unread' => unread,
    'reading' => reading,
    'finished' => finished,
    _ => all,
  };

  int _stamp() {
    final now = DateTime.now().millisecondsSinceEpoch;
    return _clock = now > _clock ? now : _clock + 1;
  }

  Map<String, Object> exportOrganization() => {
    'version': 1,
    'groups': {
      for (final e in _groups.entries)
        e.key: Map<String, dynamic>.from(e.value),
    },
    'groupOrder': [..._groupOrder],
    'groupOrderAt': _groupOrderAt,
    'assignments': {
      for (final e in _assignments.entries)
        '${e.key}': Map<String, dynamic>.from(e.value),
    },
  };

  String _localRecord() => jsonEncode({
    'selected': _localSelected,
    'readingFilter': readingFilter,
    'sort': sort.name,
  });

  void _loadLocalRecord() {
    final text = preferences.getString('localLibraryFilters.v1');
    if (text == null) return;
    final raw = jsonDecode(text);
    if (raw is! Map) return;
    final selected = raw['selected'];
    if (selected is String && isLocalCategory(selected)) {
      _localSelected = selected;
    }
    final filter = raw['readingFilter'];
    if (filter is String &&
        ['all', 'unread', 'reading', 'finished'].contains(filter)) {
      readingFilter = filter;
    }
    sort = LocalLibrarySort.values.firstWhere(
      (value) => value.name == raw['sort'],
      orElse: () => LocalLibrarySort.recentAdded,
    );
  }

  Future<void> _saveLocalRecord() async {
    if (!await preferences.setString(
      'localLibraryFilters.v1',
      _localRecord(),
    )) {
      throw const FormatException('本地筛选偏好保存失败');
    }
    if (!_disposed) notifyListeners();
  }

  static Map<String, dynamic> validateOrganization(Object? input) {
    if (input is! Map ||
        input['version'] != 1 ||
        input['groups'] is! Map ||
        input['assignments'] is! Map ||
        input['groups'].length > 1000 ||
        input['assignments'].length > 10000) {
      throw const FormatException('同步分类数据格式有误');
    }
    final result = <String, dynamic>{
      'version': 1,
      'groups': <String, dynamic>{},
      'assignments': <String, dynamic>{},
    };
    for (final e in (input['groups'] as Map).entries) {
      final v = e.value;
      if (e.key is! String ||
          e.key.length > 80 ||
          e.key.startsWith('_') ||
          v is! Map ||
          v['name'] is! String ||
          (v['name'] as String).trim().isEmpty ||
          v['name'].length > 30 ||
          v['at'] is! int ||
          v['at'] < 0 ||
          (v['deleted'] != null && v['deleted'] is! bool) ||
          (v['show'] != null && v['show'] is! bool) ||
          (v['cover'] != null &&
              (v['cover'] is! String ||
                  (v['cover'] as String).length > 2048)) ||
          (v['sort'] != null &&
              (v['sort'] is! String ||
                  !BookShelfContentSort.values.any(
                    (sort) => sort.name == v['sort'],
                  )))) {
        throw const FormatException('同步分类数据格式有误');
      }
      result['groups'][e.key] = {
        'name': v['name'].trim(),
        'at': v['at'],
        'deleted': v['deleted'] == true,
        'show': v['show'] != false,
        if (v['cover'] is String && (v['cover'] as String).trim().isNotEmpty)
          'cover': (v['cover'] as String).trim(),
        if (v['sort'] is String) 'sort': v['sort'],
      };
    }
    final rawOrder = input['groupOrder'];
    if (rawOrder != null && rawOrder is! List) {
      throw const FormatException('同步分类数据格式有误');
    }
    final rawOrderAt = input['groupOrderAt'];
    if (rawOrderAt != null && (rawOrderAt is! int || rawOrderAt < 0)) {
      throw const FormatException('同步分类数据格式有误');
    }
    final order = <String>[];
    for (final id in (rawOrder as List?) ?? const []) {
      if (id is! String || id.length > 80) {
        throw const FormatException('同步分类数据格式有误');
      }
      if (id != all &&
          (isBuiltin(id) || result['groups'].containsKey(id)) &&
          !order.contains(id)) {
        order.add(id);
      }
    }
    result['groupOrder'] = order;
    result['groupOrderAt'] = rawOrderAt is int ? rawOrderAt : 0;
    for (final e in (input['assignments'] as Map).entries) {
      final id = e.key is String ? int.tryParse(e.key) : null, v = e.value;
      if (id == null ||
          id > 0x7fffffff ||
          id <= 0 ||
          v is! Map ||
          v['group'] is! String ||
          v['group'].length > 80 ||
          v['at'] is! int ||
          v['at'] < 0) {
        throw const FormatException('同步书籍分类格式有误');
      }
      result['assignments']['$id'] = {'group': v['group'], 'at': v['at']};
    }
    return result;
  }

  void _accept(Object? raw, {bool replace = false}) {
    final valid = validateOrganization(raw);
    final before = _assignmentState();
    if (replace) {
      _groups.clear();
      _assignments.clear();
      _groupOrder = [];
      _groupOrderAt = 0;
    }
    void accept<K>(
      Map<K, Map<String, dynamic>> target,
      K key,
      Map<String, dynamic> incoming,
    ) {
      final previous = target[key];
      if (previous == null ||
          (incoming['at'] as int) > (previous['at'] as int) ||
          (incoming['at'] == previous['at'] &&
              jsonEncode(incoming).compareTo(jsonEncode(previous)) > 0)) {
        target[key] = incoming;
      }
      if (incoming['at'] > _clock) _clock = incoming['at'];
    }

    for (final e in (valid['groups'] as Map<String, dynamic>).entries) {
      accept(_groups, e.key, Map<String, dynamic>.from(e.value));
    }
    for (final e in (valid['assignments'] as Map<String, dynamic>).entries) {
      final id = int.tryParse(e.key);
      if (id == null) continue;
      accept(_assignments, id, Map<String, dynamic>.from(e.value));
    }
    final orderAt = valid['groupOrderAt'] as int? ?? 0;
    if (replace || orderAt > _groupOrderAt) {
      _groupOrder = [
        for (final id in valid['groupOrder'] as List? ?? const [])
          if (id is String) id,
      ];
      _groupOrderAt = orderAt;
    }
    if (orderAt > _clock) _clock = orderAt;
    final after = _assignmentState();
    for (final id in {...before.keys, ...after.keys}) {
      if (before[id] != after[id]) _assignmentChanged(id);
    }
  }

  Future<T> _organize<T>(Future<T> Function() action) {
    final work = _writes.catchError((Object _) {}).then((_) => action());
    _writes = work.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return work;
  }

  Future<void> _replaceOrganization(Map<String, dynamic> valid) async {
    final record = jsonDecode(_record()) as Map<String, dynamic>;
    record['organization'] = valid;
    record['selected'] = all;
    record['shelfSelected'] = all;
    final nextShelfContent = isLocalCategory(shelfContent.category)
        ? shelfContent
        : shelfContent.copyWith(category: all);
    record['shelfContent'] = nextShelfContent.toJson();
    await _saveCombinedLocalRecords(record);
    _accept(valid, replace: true);
    selected = all;
    shelfSelected = all;
    shelfContent = nextShelfContent;
    // The synchronized organization record only contains group assignments.
    if (!_disposed) notifyListeners();
  }

  Future<void> _saveCombinedLocalRecords(Map<String, dynamic> record) async {
    if (!await preferences.setString(key, jsonEncode(record)) ||
        !await preferences.setString(
          'localLibraryFilters.v1',
          _localRecord(),
        )) {
      throw const FormatException('本地分类保存失败');
    }
  }

  Future<void> mergeOrganization(Object? raw) {
    final incoming = validateOrganization(raw);
    return _organize(() async {
      final next = validateOrganization(exportOrganization());
      for (final collection in ['groups', 'assignments']) {
        for (final e in (incoming[collection] as Map).entries) {
          final previous = next[collection][e.key] as Map?;
          final value = e.value as Map;
          if (previous == null ||
              value['at'] > previous['at'] ||
              value['at'] == previous['at'] &&
                  jsonEncode(value).compareTo(jsonEncode(previous)) > 0) {
            next[collection][e.key] = value;
          }
        }
      }
      // 分组顺序是整表偏好：时间较新的整体覆盖，避免逐组合并出现交错顺序。
      if (incoming['groupOrderAt'] as int > (next['groupOrderAt'] as int)) {
        next['groupOrder'] = incoming['groupOrder'];
        next['groupOrderAt'] = incoming['groupOrderAt'];
      }
      await _replaceOrganization(next);
    });
  }

  Future<void> applySyncedOrganization(Object? raw, String expected) {
    final valid = validateOrganization(raw);
    return _organize(() async {
      if (jsonEncode(exportOrganization()) != expected) {
        throw const FormatException('本机分类已变化，将在下次同步合并');
      }
      await _replaceOrganization(valid);
    });
  }

  String _record({
    Map<int, Map<String, dynamic>>? assignments,
    BookShelfContentPreferences? content,
  }) => jsonEncode({
    'version': 1,
    'view': view.name,
    'gridDensity': gridDensity.value,
    'shelfPreferences': shelfPreferences.toJson(),
    'shelfContent': (content ?? shelfContent).toJson(),
    'sort': LocalLibrarySort.recentAdded.name,
    'readingFilter': 'all',
    'selected': all,
    'shelfSelected': all,
    'disabledBuiltins': [..._disabledBuiltins],
    'hideEmptyCategories': hideEmptyCategories,
    'organization': assignments == null
        ? exportOrganization()
        : {
            ...exportOrganization(),
            'assignments': {
              for (final e in assignments.entries) '${e.key}': e.value,
            },
          },
  });

  Future<void> _save() {
    final work = _writes.catchError((Object _) {}).then((_) async {
      await _saveLocalRecord();
      if (!await preferences.setString(key, _record())) {
        throw const FormatException('本地分类保存失败');
      }
      if (!_disposed) notifyListeners();
    });
    _writes = work;
    return work;
  }

  Future<void> setView(LocalLibraryView value) {
    view = value;
    return _save();
  }

  Future<void> setViewMode(BookCollectionMode value) => setView(switch (value) {
    BookCollectionMode.shelf => LocalLibraryView.shelf,
    BookCollectionMode.list => LocalLibraryView.list,
    BookCollectionMode.shelfList => LocalLibraryView.shelf,
    BookCollectionMode.shelfGrid => LocalLibraryView.shelfGrid,
    BookCollectionMode.grid => LocalLibraryView.grid,
  });

  Future<void> setGridDensity(BookGridDensity value) {
    gridDensity = value;
    return _save();
  }

  Future<void> setShelfPreferences(BookShelfPreferences value) {
    shelfPreferences = value;
    return _save();
  }

  /// The featured region is independent of the existing lower collection.
  Future<void> setShelfContent(BookShelfContentPreferences value) =>
      restoreShelfContent(
        value,
        commit: (record) async {
          if (!await preferences.setString(key, record)) {
            throw const FormatException('本地分类保存失败');
          }
        },
      );

  /// Keeps a backup transaction on the same queue as classification edits.
  /// The record is built at commit time, so delayed restores cannot replace
  /// newer categories or assignments with an earlier organization snapshot.
  Future<void> restoreShelfContent(
    BookShelfContentPreferences value, {
    required Future<void> Function(String record) commit,
  }) => _organize(() async {
    final next = _visibleShelfContent(value);
    final record = jsonDecode(_record(content: next)) as Map<String, dynamic>;
    record['selected'] = all;
    record['shelfSelected'] = all;
    await commit(jsonEncode(record));
    shelfContent = next;
    if (!_disposed) notifyListeners();
  });

  Future<void> setSort(LocalLibrarySort value) {
    sort = value;
    selected = all;
    return _saveLocalRecord();
  }

  Future<void> setReadingFilter(String value) {
    if (!['all', 'unread', 'reading', 'finished'].contains(value)) {
      throw const FormatException('阅读状态无效');
    }
    readingFilter = value;
    _localSelected = _localReadingCategory(value);
    selected = all;
    return _saveLocalRecord();
  }

  Future<void> select(String value, {bool shelf = false}) {
    final dynamicCategory =
        categoryAuthor(value) != null || categoryTag(value) != null;
    if (!isCategoryEnabled(value) && !dynamicCategory) {
      throw const FormatException('分类不存在');
    }
    if (shelf) {
      shelfSelected = value;
      // 书架切到某个分类时套用它的默认排序；未设置的分类保持当前排序。
      final sort = categorySort(value);
      if (sort != null && shelfContent.sort != sort) {
        shelfContent = shelfContent.copyWith(sort: sort);
      }
      return _save();
    } else {
      selected = value;
    }
    return _save();
  }

  Future<void> selectLocalCategory(String value) {
    if (!isLocalCategory(value)) {
      throw const FormatException('请选择有效分类');
    }
    _localSelected = value;
    selected = all;
    readingFilter = switch (value) {
      unread => 'unread',
      reading => 'reading',
      finished => 'finished',
      _ => 'all',
    };
    return _save();
  }

  Future<String> addGroup(String name) {
    name = name.trim();
    if (name.isEmpty || name.length > 30) {
      throw const FormatException('分类名称需要 1～30 个字');
    }
    return _organize(() async {
      if (allGroups.values.contains(name)) {
        throw const FormatException('已有同名分类');
      }
      if (allGroups.length >= 100 || _groups.length >= 1000) {
        throw const FormatException('分类记录已满，请合并现有分类');
      }
      final random = Random.secure();
      final at = _stamp(),
          id =
              'g${_clock.toRadixString(36)}-${random.nextInt(0x100000000).toRadixString(36)}${random.nextInt(0x100000000).toRadixString(36)}';
      final next = validateOrganization(exportOrganization());
      next['groups'][id] = {
        'name': name,
        'at': at,
        'deleted': false,
        'show': true,
      };
      next['groupOrder'] = [...(next['groupOrder'] as List), id];
      next['groupOrderAt'] = at;
      await _replaceOrganization(next);
      return id;
    });
  }

  Future<void> renameGroup(String id, String name) {
    name = name.trim();
    return _organize(() async {
      if (!allGroups.containsKey(id) || name.isEmpty || name.length > 30) {
        throw const FormatException('分类名称需要 1～30 个字');
      }
      if (allGroups.entries.any((e) => e.key != id && e.value == name)) {
        throw const FormatException('已有同名分类');
      }
      final next = validateOrganization(exportOrganization());
      next['groups'][id] = {
        ...(next['groups'][id] as Map<String, dynamic>),
        'name': name,
        'at': _stamp(),
        'deleted': false,
      };
      await _replaceOrganization(next);
    });
  }

  Future<void> removeGroup(String id) {
    return _organize(() async {
      if (!allGroups.containsKey(id)) return;
      final next = validateOrganization(exportOrganization());
      next['groups'][id] = {
        ..._groups[id]!,
        'at': _stamp(),
        'deleted': true,
        'show': isGroupVisible(id),
      };
      next['groupOrder'] = [
        for (final groupId in next['groupOrder'] as List)
          if (groupId != id) groupId,
      ];
      await _replaceOrganization(next);
    });
  }

  /// 兼容只调整自定义分组的调用，保留内置分类的相对位置。
  Future<void> setGroupOrder(Iterable<String> ids) => _organize(() async {
    final groups = {...ids.where(_hasGroup), ...orderedGroups}.iterator;
    await _saveCategoryOrder([
      for (final id in orderedCategories)
        if (_hasGroup(id) && groups.moveNext()) groups.current else id,
    ]);
  });

  Future<void> setCategoryOrder(Iterable<String> ids) =>
      _organize(() => _saveCategoryOrder(ids));

  Future<void> _saveCategoryOrder(Iterable<String> ids) async {
    final requested = {
      ...ids.where((id) => isBuiltin(id) || _hasGroup(id)),
      ...orderedCategories,
    }.where((id) => id != all).toList();
    if (listEquals(requested, _groupOrder)) return;
    final next = validateOrganization(exportOrganization());
    next['groupOrder'] = requested;
    next['groupOrderAt'] = _stamp();
    await _replaceOrganization(next);
  }

  /// 隐藏的分组不再出现在书架/本地页的分类选择器里，书籍本身不受影响。
  Future<void> setGroupVisible(String id, bool visible) => _organize(() async {
    if (!_hasGroup(id) || isGroupVisible(id) == visible) return;
    if (!visible) {
      if (selected == id) selected = all;
      if (shelfSelected == id) shelfSelected = all;
      if (shelfContent.category == id) {
        shelfContent = shelfContent.copyWith(category: all);
      }
    }
    final next = validateOrganization(exportOrganization());
    next['groups'][id] = {
      ...(next['groups'][id] as Map<String, dynamic>),
      'at': _stamp(),
      'show': visible,
    };
    await _replaceOrganization(next);
  });

  /// 设置自定义分类的封面；空值表示清除。接受 http(s) 地址与本机图片地址。
  Future<void> setCategoryCover(String id, String? cover) =>
      _organize(() async {
        if (!_hasGroup(id)) throw const FormatException('分类不存在');
        final value = cover?.trim() ?? '';
        if (value.length > 2048) throw const FormatException('封面地址过长');
        if (value.isNotEmpty && !_looksLikeCover(value)) {
          throw const FormatException('封面需要 http(s) 图片地址或本机图片');
        }
        if (value == (categoryCover(id) ?? '')) return;
        final next = validateOrganization(exportOrganization());
        next['groups'][id] = {
          ...(next['groups'][id] as Map<String, dynamic>),
          'at': _stamp(),
          'cover': value.isEmpty ? null : value,
        };
        await _replaceOrganization(next);
      });

  /// 设置自定义分类的默认排序；传 null 表示跟随书架当前排序。
  Future<void> setCategorySort(String id, BookShelfContentSort? sort) =>
      _organize(() async {
        if (!_hasGroup(id)) throw const FormatException('分类不存在');
        if (categorySort(id) == sort) return;
        final next = validateOrganization(exportOrganization());
        next['groups'][id] = {
          ...(next['groups'][id] as Map<String, dynamic>),
          'at': _stamp(),
          'sort': sort?.name,
        };
        await _replaceOrganization(next);
      });

  /// 内置分类可在管理页禁用；「全部书籍」始终保留，防止没有任何可选分类。
  Future<void> setBuiltinEnabled(String id, bool enabled) {
    if (!isBuiltin(id) || id == all) {
      throw const FormatException('请选择有效分类');
    }
    if (isBuiltinEnabled(id) == enabled) return Future.value();
    final previous = {..._disabledBuiltins};
    if (enabled) {
      _disabledBuiltins.remove(id);
    } else {
      _disabledBuiltins.add(id);
      if (selected == id) selected = all;
      if (shelfSelected == id) shelfSelected = all;
      if (_localSelected == id) {
        _localSelected = all;
        readingFilter = 'all';
      }
      if (shelfContent.category == id) {
        shelfContent = shelfContent.copyWith(category: all);
      }
    }
    return _save().catchError((Object error, StackTrace stack) {
      _disabledBuiltins
        ..clear()
        ..addAll(previous);
      Error.throwWithStackTrace(error, stack);
    });
  }

  Future<void> assign(int book, String group) => assignMany([book], group);

  /// One durable record and one notification, even for a large selection.
  /// Failed writes leave every book in its previous category.
  /// [expectedRevisions] protects delayed operations: only IDs whose revision
  /// still matches are assigned; skipped IDs cause no write or notification.
  /// Existing callers omit it and retain unconditional explicit assignment.
  Future<void> assignMany(
    Iterable<int> books,
    String group, {
    Map<int, int>? expectedRevisions,
  }) {
    final ids = books.toSet();
    final expected = expectedRevisions == null
        ? null
        : Map<int, int>.of(expectedRevisions);
    final work = _writes.catchError((Object _) {}).then((_) async {
      if (ids.any((id) => id <= 0 || id > 0x7fffffff) ||
          (expected == null && !hasBookCategory(group))) {
        throw const FormatException('请选择有效分类');
      }
      final targets = expected == null
          ? ids
          : ids.where((id) => expected[id] == assignmentRevision(id)).toSet();
      if (targets.isEmpty) return;
      if (!hasBookCategory(group)) {
        throw const FormatException('请选择有效分类');
      }
      final at = _stamp();
      final next = {
        ..._assignments,
        for (final id in targets)
          id: <String, dynamic>{'group': group, 'at': at},
      };
      if (!await preferences.setString(key, _record(assignments: next))) {
        throw const FormatException('本地分类保存失败');
      }
      _assignments.addAll({for (final id in targets) id: next[id]!});
      for (final id in targets) {
        _assignmentChanged(id);
      }
      if (!_disposed) notifyListeners();
    });
    _writes = work;
    return work;
  }

  List<Novel> filter(
    Iterable<Novel> books, {
    String? category,
    String query = '',
    int Function(int)? readAt,
    int Function(int)? addedAt,
    bool Function(int id)? hasRead,
    bool Function(Novel book)? finishedReading,
    bool Function(int id)? isLocal,
  }) {
    final activeCategory = category ?? selected;
    final pattern = BookSearch(query);
    final result = books.where((book) {
      // Looking up one assignment must not materialize every category.
      // With no query/filter, the book metadata needs no matching work.
      if (activeCategory == all && pattern.terms.isEmpty) return true;
      final group = groupOf(book.id);
      if (!matchesCategory(
        book,
        activeCategory,
        hasRead: hasRead,
        finishedReading: finishedReading,
        isLocal: isLocal,
      )) {
        return false;
      }
      return pattern.terms.isEmpty ||
          pattern.matches(
            title: book.title,
            author: book.author,
            tags: book.genre,
            id: '${book.id}',
            classification: nameOf(group),
          );
    }).toList();
    result.sort((a, b) {
      final order = switch (sort) {
        LocalLibrarySort.title => a.title.compareTo(b.title),
        LocalLibrarySort.recentRead => (readAt?.call(b.id) ?? 0).compareTo(
          readAt?.call(a.id) ?? 0,
        ),
        LocalLibrarySort.recentAdded => (addedAt?.call(b.id) ?? 0).compareTo(
          addedAt?.call(a.id) ?? 0,
        ),
      };
      return order != 0 ? order : a.title.compareTo(b.title);
    });
    return result;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
