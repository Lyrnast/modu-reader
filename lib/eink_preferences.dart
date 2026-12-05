import 'package:flutter/widgets.dart';

/// 电子墨水 / 低刷新屏优化。
///
/// 电子墨水屏刷新慢、只有灰阶，彩色和动效都会拖慢翻页并留下残影。开启后：
/// 整个界面按灰度渲染并提高对比度，动画统一关闭，玻璃与模糊按低性能预设处理。
/// 阅读正文、书签、缓存等数据保持原样。
@immutable
class EinkPreferences {
  const EinkPreferences({this.enabled = false});

  static const preferenceKey = 'einkMode.v1';

  final bool enabled;

  EinkPreferences copyWith({bool? enabled}) =>
      EinkPreferences(enabled: enabled ?? this.enabled);

  Map<String, bool> toRecords() => {preferenceKey: enabled};

  static EinkPreferences fromRecords(Map<String, Object?> records) =>
      EinkPreferences(enabled: records[preferenceKey] == true);

  /// 灰度 + 对比增强的合成矩阵。
  ///
  /// 每行先按 Rec.601 亮度权重取灰度，再乘 [contrast]、减去中点偏移，让黑更
  /// 黑、白更白；Alpha 通道原样透传。
  static const contrast = 1.25;

  static const ColorFilter filter = ColorFilter.matrix([
    // 0.2126 等亮度权重 × 1.25
    0.26575, 0.894, 0.09025, 0, -31.875,
    0.26575, 0.894, 0.09025, 0, -31.875,
    0.26575, 0.894, 0.09025, 0, -31.875,
    0, 0, 0, 1, 0,
  ]);

  /// 需要包一层 [ColorFiltered] 时返回该组件，否则原样返回 [child]。
  Widget wrap(Widget child) =>
      enabled ? ColorFiltered(colorFilter: filter, child: child) : child;

  @override
  bool operator ==(Object other) =>
      other is EinkPreferences && other.enabled == enabled;

  @override
  int get hashCode => enabled.hashCode;
}

/// 把电子墨水偏好传给整棵树，阅读器与书架都从这里取值。
class EinkScope extends InheritedWidget {
  const EinkScope({super.key, required this.preferences, required super.child});

  final EinkPreferences preferences;

  static EinkPreferences of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EinkScope>()?.preferences ??
      const EinkPreferences();

  static bool isEnabled(BuildContext context) => of(context).enabled;

  @override
  bool updateShouldNotify(EinkScope oldWidget) =>
      oldWidget.preferences != preferences;
}
