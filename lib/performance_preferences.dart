import 'package:flutter/widgets.dart';

/// 书源搜索并发上限的默认值：与原生 `newFixedThreadPool(24)` 对齐。
///
/// 这个值同时是「书架搜索首屏速度」的基准；改它之前先读
/// [PerformancePreferences.searchConcurrency] 里的说明。
const int defaultSearchConcurrency = 24;

/// 低性能档（省电 / 电子墨水）下的搜索并发上限，见
/// [PerformancePreferences.searchConcurrency] 里取 8 的理由。
const int lowTierSearchConcurrency = 8;

/// 当前生效性能档位的全局广播。
///
/// 由 `LibraryState` 在装载、恢复与切换档位时写入；数据层（如
/// `BookSourceRepository` 的搜索并发）订阅它，这样不必把整份 UI 状态传进
/// 书源层。默认值是默认档（24 并发），所以在任何写入之前行为与改动前一致。
final ValueNotifier<PerformancePreferences> performancePreferencesSignal =
    ValueNotifier<PerformancePreferences>(const PerformancePreferences());

enum PerformanceEffect {
  glass('performanceGlass', '液态玻璃折射', '关闭后使用奶白色轻量底板'),
  blur('performanceBlur', '背景模糊', '玻璃底板和封面背景的实时模糊'),
  edgeBlur('performanceEdgeBlur', '滚动边缘模糊', '页面顶部、底部和阅读器边缘的渐变模糊'),
  motion('performanceMotion', '过渡动效', '页面切换、菜单伸展和内容切入动效'),
  animatedIcons(
    'performanceAnimatedIcons',
    '动态图标',
    '图标入场、点按与状态变化的局部动作，可独立于过渡动效开启',
  ),
  shelf3d('performanceShelf3d', '立体书架', '关闭后改为平面封面轮播，保留书架浏览设置');

  const PerformanceEffect(this.preferenceKey, this.label, this.description);
  final String preferenceKey, label, description;
}

/// The lightweight preset is separate from the normal appearance preferences.
/// Switching it off restores those preferences without rewriting them.
@immutable
class PerformancePreferences {
  const PerformancePreferences({this.enabled = false, this.effects = const {}});
  static const modeKey = 'lowPerformanceMode';
  final bool enabled;
  final Set<PerformanceEffect> effects;

  factory PerformancePreferences.fromRecords(Map<String, Object?> records) =>
      PerformancePreferences(
        enabled: records[modeKey] == true,
        effects: Set.unmodifiable({
          for (final effect in PerformanceEffect.values)
            if (records[effect.preferenceKey] == true) effect,
        }),
      );

  bool allows(PerformanceEffect effect) => !enabled || effects.contains(effect);
  bool get glass => allows(PerformanceEffect.glass);
  bool get blur => allows(PerformanceEffect.blur);
  bool get edgeBlur => allows(PerformanceEffect.edgeBlur);
  bool get motion => allows(PerformanceEffect.motion);
  bool get animatedIcons => allows(PerformanceEffect.animatedIcons);
  bool get shelf3d => allows(PerformanceEffect.shelf3d);
  bool get needsRuntimeEffects => glass || edgeBlur;

  /// 书源搜索的并发上限，由性能档位派生。
  ///
  /// - 默认档 [defaultSearchConcurrency]（24）：与原生
  ///   `newFixedThreadPool(24)` 严格对齐，改动前就是这个值，行为完全一致。
  /// - 低性能档 [lowTierSearchConcurrency]（8）：同时在飞的网络请求降到 1/3，
  ///   明显降低发热与掉帧，代价是整轮搜索变慢。取 8 而不是 12，是因为
  ///   三档 worker 按 16:6:2 缩放后 8 正好是 5/2/1，三档都还有人干活；
  ///   取 12 会退化成 8/3/1，和默认档差别太小，省电收益不足以抵消改动风险。
  int get searchConcurrency =>
      enabled ? lowTierSearchConcurrency : defaultSearchConcurrency;

  PerformancePreferences withEnabled(bool value) =>
      PerformancePreferences(enabled: value, effects: effects);

  PerformancePreferences withEffect(PerformanceEffect effect, bool value) =>
      PerformancePreferences(
        enabled: enabled,
        effects: Set.unmodifiable({
          ...effects.where((item) => item != effect),
          if (value) effect,
        }),
      );

  Map<String, bool> toRecords() => {
    modeKey: enabled,
    for (final effect in PerformanceEffect.values)
      effect.preferenceKey: effects.contains(effect),
  };

  @override
  bool operator ==(Object other) =>
      other is PerformancePreferences &&
      other.enabled == enabled &&
      other.effects.length == effects.length &&
      other.effects.containsAll(effects);
  @override
  int get hashCode => Object.hash(enabled, Object.hashAllUnordered(effects));
}

class PerformanceScope extends InheritedWidget {
  const PerformanceScope({
    super.key,
    required this.preferences,
    this.explicitReduceMotion,
    required super.child,
  });
  final PerformancePreferences preferences;

  /// The app/system accessibility choice before a performance preset makes
  /// MediaQuery.disableAnimations true for page transitions. Null preserves
  /// the existing MediaQuery contract for isolated widgets and other hosts.
  final bool? explicitReduceMotion;

  static bool reduceMotionOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<PerformanceScope>()
          ?.explicitReduceMotion ??
      MediaQuery.disableAnimationsOf(context);
  static PerformancePreferences of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<PerformanceScope>()
          ?.preferences ??
      const PerformancePreferences();
  @override
  bool updateShouldNotify(PerformanceScope oldWidget) =>
      preferences != oldWidget.preferences ||
      explicitReduceMotion != oldWidget.explicitReduceMotion;
}
