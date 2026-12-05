import 'package:flutter/foundation.dart';

/// 书架「整理」态的选择集。
///
/// 选择只在**当前分类 + 当前筛选**的可见书目里成立，与 legado 的
/// `selectAllVisible` 语义一致：切分类、退出整理、清空搜索都会清掉选择。
/// 模型本身不持有可见集，页面用 [intersect] 取「已选且仍可见」的那部分，
/// 避免在 build 期间反向修改选择状态。
class ShelfSelection extends ChangeNotifier {
  bool _active = false;
  final Set<int> _ids = <int>{};

  /// 是否处于整理（多选）态。
  bool get active => _active;

  /// 全量选择集；展示与统计请优先用 [intersect]。
  Set<int> get ids => Set.unmodifiable(_ids);

  int get count => _ids.length;

  bool contains(int id) => _ids.contains(id);

  /// 长按书籍：进入整理态并选中这一本。
  void start(int id) {
    final changed = !_active || _ids.length != 1 || !_ids.contains(id);
    _active = true;
    _ids
      ..clear()
      ..add(id);
    if (changed) notifyListeners();
  }

  /// 顶栏入口：只进入整理态，不预选。
  void enter() {
    if (_active) return;
    _active = true;
    notifyListeners();
  }

  void toggle(int id) {
    if (!_active) {
      start(id);
      return;
    }
    if (!_ids.remove(id)) _ids.add(id);
    notifyListeners();
  }

  void selectAll(Iterable<int> visible) {
    final next = visible.where((id) => id > 0).toSet();
    _active = true;
    if (next.isEmpty && _ids.isEmpty) return;
    _ids
      ..clear()
      ..addAll(next);
    notifyListeners();
  }

  void invert(Iterable<int> visible) {
    final next = <int>{};
    for (final id in visible) {
      if (id > 0 && !_ids.contains(id)) next.add(id);
    }
    _active = true;
    _ids
      ..clear()
      ..addAll(next);
    notifyListeners();
  }

  void clear() {
    if (_ids.isEmpty) return;
    _ids.clear();
    notifyListeners();
  }

  /// 退出整理态并清空选择。
  void exit() {
    if (!_active && _ids.isEmpty) return;
    _active = false;
    _ids.clear();
    notifyListeners();
  }

  /// 已选且仍然可见的书籍；用于统计与所有批量动作。
  Set<int> intersect(Iterable<int> visible) => {
    for (final id in visible)
      if (_ids.contains(id)) id,
  };
}
