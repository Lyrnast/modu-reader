import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'app_ui.dart';
import 'local_platform.dart';
import 'reader_status.dart';
import 'reader_tip.dart';

/// 三槽的宽度结果：每槽要么固定宽度（[fixed] 非空），要么按 [flex] 分剩余宽度。
///
/// 由 [layoutReaderSlots] 纯计算得出，阅读页与设置面板预览共用同一套规则。
class ReaderSlotLayout {
  const ReaderSlotLayout({required this.fixed, required this.flex});

  /// 非空表示该槽按这个宽度排版；`null` 表示按 [flex] 分剩余宽度。
  final List<double?> fixed;

  /// 弹性槽的比例，固定宽槽填 0。
  final List<int> flex;
}

/// 单槽在「不换行、不压缩」时的自然宽度：电池按图形尺寸，其余按文字实测。
double measureReaderTipWidth(
  ReaderTip tip,
  ReaderTipContext tipContext,
  TextStyle style,
  TextScaler textScaler,
) {
  if (tip.value == ReaderTipValue.none) return 0;
  if (tip.value == ReaderTipValue.battery) {
    if (!tipContext.hasBattery) return 0;
    return ReaderBatteryMeter.metricsFor(style, textScaler).width;
  }
  final text = tip.format(tipContext);
  if (text.isEmpty) return 0;
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width.isFinite ? width.clamp(4.0, 4000.0) : 4;
}

/// 三槽宽度规则。
///
/// - [centeredMiddle] 为真（页脚）：左右两槽取「两侧自然宽的较大者」、最多各占
///   1/3，中间槽吃掉剩余宽度。书名的框因此始终以页面中线对称，又不会像三等分
///   那样不管左右写了什么，一进来就先被压掉三分之二。
/// - 页眉：按自然宽比例分配；总宽放不下时把左 / 右里**较短的那一侧**钉在自然宽
///   （时间、页码、进度这类信息压掉半个字符就读不出来），亏空全部由长槽承担，
///   避免页眉右槽显示成「09:…」。
ReaderSlotLayout layoutReaderSlots({
  required List<double> natural,
  required double available,
  required bool centeredMiddle,
}) {
  assert(natural.length == 3);
  final total = natural[0] + natural[1] + natural[2];
  if (centeredMiddle) {
    final sides = math.max(natural[0], natural[2]);
    final cap = available.isFinite && available > 0 ? available / 3 : sides;
    final side = math.min(sides, cap);
    return ReaderSlotLayout(fixed: [side, null, side], flex: const [0, 1, 0]);
  }
  final crowded = available.isFinite && total > available;
  // 只保护「不更长的那一侧」：时间、页码这类信息被压掉半个字符就读不出来，而
  // 章节名、书名被压只是尾部省略。旧实现用 `min(72, 0.22·W)` 当阈值，窄页宽
  // （W < 300）时「09:41」也会越过阈值，结果两槽一起被压、时间变成「09:…」。
  bool sidePinnable(int index) {
    final slot = natural[index];
    if (slot <= 0) return false;
    final other = index == 0 ? natural[2] : natural[0];
    if (slot > other) return false;
    if (slot > available * .55) return false;
    // 两侧一样短时只钉右槽，避免把宽度全让给两侧、中间饿成 0。
    return !(slot == other && index == 0);
  }

  // 两侧都装得下（含中间至少留 20%）时一起钉住，中间仍按比例拿剩余。
  final pinBothSides =
      natural[0] > 0 &&
      natural[2] > 0 &&
      natural[0] + natural[2] <= available * .8;
  bool pinned(int index) {
    if (!crowded || index == 1) return false;
    return pinBothSides ? natural[index] > 0 : sidePinnable(index);
  }

  var pinnedCount = 0;
  var flexibleTotal = 0.0;
  for (var i = 0; i < 3; i++) {
    if (pinned(i)) {
      pinnedCount++;
    } else {
      flexibleTotal += natural[i];
    }
  }
  final flex = <int>[
    for (var i = 0; i < 3; i++) math.max(1, natural[i].round()),
  ];
  if (pinnedCount > 0 && flexibleTotal > 0) {
    return ReaderSlotLayout(
      fixed: [for (var i = 0; i < 3; i++) pinned(i) ? natural[i] : null],
      flex: [for (var i = 0; i < 3; i++) pinned(i) ? 0 : flex[i]],
    );
  }
  return ReaderSlotLayout(fixed: const [null, null, null], flex: flex);
}

/// 页眉 / 页脚的三槽信息条（左 / 中 / 右）。
///
/// 每槽一个 [ReaderTip]，空槽（[ReaderTipValue.none]）不显示文字；文本单行、
/// 超出省略。宽度规则见 [layoutReaderSlots]。
///
/// 这是渲染原语：由阅读页在 `hasCustomHeaderTips` / `hasCustomFooterTips`
/// 为真时插入，为假时保持原有状态行，各区互不影响。
class ReaderInfoStrip extends StatelessWidget {
  const ReaderInfoStrip({
    super.key,
    required this.tips,
    required this.tipContext,
    required this.style,
    this.slotKeys,
    this.centeredMiddle = false,
  }) : assert(tips.length == 3);

  /// 左 / 中 / 右三个槽位，长度固定为 3。
  final List<ReaderTip> tips;

  /// 格式化所需的数据快照（书名、章节、页码、进度、时间、电量等）。
  final ReaderTipContext tipContext;

  /// 文字样式；颜色由调用方按纸张配色传入。
  final TextStyle style;

  /// 可选：每槽用于测试/无障碍定位的 Key。
  final List<Key?>? slotKeys;

  /// 页脚布局：中槽精确居中（书名居中），左右两槽按内容收窄；
  /// 为假时按内容宽度加权（页眉）。见 [layoutReaderSlots]。
  final bool centeredMiddle;

  /// 三个槽位是否全部为空。
  static bool isEmpty(List<ReaderTip> tips) =>
      tips.every((t) => t.value == ReaderTipValue.none);

  static const _aligns = [TextAlign.start, TextAlign.center, TextAlign.end];

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    // AppText 会与最近的 DefaultTextStyle 合并（字距等），测量用同一份合成样式，
    // 否则量出的宽度比实际排版窄，钉住的槽会平白多出一个省略号。
    final effective = DefaultTextStyle.of(context).style.merge(style);
    return LayoutBuilder(
      builder: (context, constraints) {
        final natural = <double>[
          for (var i = 0; i < 3; i++)
            measureReaderTipWidth(tips[i], tipContext, effective, scaler),
        ];
        final available = constraints.maxWidth;
        if (!available.isFinite) {
          // 外层没有宽度约束（例如直接塞进 Column）时无法按比例分配，
          // 各槽按自然宽度排开，避免 Expanded 在无界宽度下报错。
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 3; i++) _slot(i, tips[i], _aligns[i]),
            ],
          );
        }
        final layout = layoutReaderSlots(
          natural: natural,
          available: available,
          centeredMiddle: centeredMiddle,
        );
        return Row(children: [for (var i = 0; i < 3; i++) _cell(i, layout)]);
      },
    );
  }

  Widget _cell(int index, ReaderSlotLayout layout) {
    final slot = _slot(index, tips[index], _aligns[index]);
    final width = layout.fixed[index];
    if (width == null) {
      return Expanded(flex: layout.flex[index], child: slot);
    }
    // 文字实测宽是浮点值，固定槽若按原值收口，亚像素差就会把整行判成溢出、
    // 末尾多出一个省略号；两侧各让 1 px，页脚对称关系不变。
    return SizedBox(width: width + 1, child: slot);
  }

  Widget _slot(int index, ReaderTip tip, TextAlign align) {
    if (tip.value == ReaderTipValue.battery) {
      if (!tipContext.hasBattery) return const SizedBox.shrink();
      return KeyedSubtree(
        key: slotKeys?[index],
        child: Align(
          alignment: _aligns[index] == TextAlign.start
              ? Alignment.centerLeft
              : _aligns[index] == TextAlign.center
              ? Alignment.center
              : Alignment.centerRight,
          // 宽度跟随电池本身：短槽不参与压缩时它按自然宽排版，不会撑满整行。
          widthFactor: 1,
          child: ReaderBatteryMeter(
            percent: tipContext.batteryPercent,
            style: style,
          ),
        ),
      );
    }
    final text = tip.format(tipContext);
    if (text.isEmpty) {
      // 空槽仍占位，保持左右槽位置不因中间增删而跳动。
      return const SizedBox.shrink();
    }
    return AppText(
      text,
      key: slotKeys?[index],
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: align,
      style: style,
    );
  }
}

/// 页脚电量：百分比数字内嵌在电池轮廓中。
///
/// 公开用于页眉页脚设置面板的纸面预览，保证预览与阅读页画法一致。
class ReaderBatteryMeter extends StatelessWidget {
  const ReaderBatteryMeter({
    super.key,
    required this.percent,
    required this.style,
  });

  final int percent;
  final TextStyle style;

  /// 电池外框与内嵌数字的尺寸。
  ///
  /// 绘制与 [measureReaderTipWidth] 共用同一份公式，信息条按内容排版时不会把
  /// 电池算成比实际更宽的一个槽。
  static ({double width, double height, double numberSize}) metricsFor(
    TextStyle style,
    TextScaler scaler,
  ) {
    final numberSize = scaler
        .scale((style.fontSize ?? 12) * .72)
        .clamp(8.0, 13.0);
    final height = (numberSize + 6).clamp(15.0, 21.0);
    return (width: height * 1.9, height: height, numberSize: numberSize);
  }

  @override
  Widget build(BuildContext context) {
    final value = percent.clamp(0, 100);
    final ink = style.color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    final scaler = MediaQuery.textScalerOf(context);
    final metrics = metricsFor(style, scaler);
    final numberSize = metrics.numberSize;
    final height = metrics.height;
    final width = metrics.width;
    return Semantics(
      label: '电量 $value%',
      excludeSemantics: true,
      child: SizedBox(
        key: const ValueKey('reader-tip-battery'),
        width: width,
        height: height,
        child: CustomPaint(
          painter: _ReaderBatteryPainter(ink),
          child: Padding(
            padding: EdgeInsets.only(right: height * .16),
            child: Center(
              child: Text(
                '$value',
                maxLines: 1,
                style: TextStyle(
                  color: ink,
                  fontFamily: style.fontFamily,
                  fontFamilyFallback: style.fontFamilyFallback,
                  fontSize: numberSize,
                  height: 1,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.2,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ReaderBatteryPainter extends CustomPainter {
  const _ReaderBatteryPainter(this.ink);

  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final capWidth = math.max(1.8, size.height * .13);
    final bodyWidth = size.width - capWidth;
    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(.7, 1, bodyWidth - 1.4, size.height - 2),
      Radius.circular(size.height * .3),
    );
    final cap = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        bodyWidth - 1,
        size.height * .31,
        capWidth + 1,
        size.height * .38,
      ),
      Radius.circular(capWidth * .38),
    );
    canvas.drawRRect(cap, Paint()..color = ink.withValues(alpha: .34));

    canvas.drawRRect(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15
        ..color = ink.withValues(alpha: .5),
    );
  }

  @override
  bool shouldRepaint(_ReaderBatteryPainter oldDelegate) =>
      oldDelegate.ink != ink;
}

/// 带时钟的页眉 / 页脚信息条：在基础上下文（书名 / 章节 / 页码 / 进度）上补齐
/// 时间与电量，复用 [ReaderStatusFooter] 的原生状态事件流并随其更新重建。
class ReaderTipStrip extends StatefulWidget {
  const ReaderTipStrip({
    super.key,
    required this.tips,
    required this.baseContext,
    required this.style,
    this.slotKeys,
    this.centeredMiddle = false,
    this.divider = false,
    this.dividerOnTop = false,
  });

  final List<ReaderTip> tips;
  final ReaderTipContext baseContext;
  final TextStyle style;
  final List<Key?>? slotKeys;

  /// 页脚布局：中槽精确居中、左右按内容收窄；为假时按内容加权（页眉）。
  final bool centeredMiddle;

  /// 信息条边缘是否画一条细线：页眉画在下方，页脚画在上方。
  final bool divider;
  final bool dividerOnTop;

  @override
  State<ReaderTipStrip> createState() => _ReaderTipStripState();
}

class _ReaderTipStripState extends State<ReaderTipStrip>
    with WidgetsBindingObserver {
  /// 跨实例保留最近一次有效电量：翻页时信息条会换 State，避免电量闪没。
  static int? _lastBattery;
  StreamSubscription<dynamic>? _subscription;
  DateTime _time = DateTime.now();
  int? _battery;

  @override
  void initState() {
    super.initState();
    _battery = _lastBattery;
    final cached = ReaderStatusFooter.lastStatus;
    if (cached != null) _read(cached);
    WidgetsBinding.instance.addObserver(this);
    _listen();
  }

  void _listen() {
    if (!LocalPlatform.readerAppearance || _subscription != null) return;
    _subscription = ReaderStatusFooter.updates.listen((value) {
      if (!mounted || value is! Map) return;
      setState(() => _read(value));
    }, onError: (Object _) {});
  }

  void _read(Map value) {
    final status = ReaderStatusFooter.decodeStatus(value);
    _time = status.time;
    // 分/秒级状态事件可能只带时间不带电量；不要用缺失值覆盖上一次电量，
    // 否则页脚右侧会在「14:51 96%」和「14:51」之间闪。
    final battery = status.battery;
    if (battery != null) {
      _lastBattery = battery.clamp(0, 100);
      _battery = _lastBattery;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _listen();
    } else {
      _subscription?.cancel();
      _subscription = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final time =
        '${_time.hour.toString().padLeft(2, '0')}:${_time.minute.toString().padLeft(2, '0')}';
    final tipContext = widget.baseContext.copyWith(
      time: time,
      batteryPercent: _battery ?? 0,
      hasBattery: _battery != null,
    );
    final content = ReaderInfoStrip(
      tips: widget.tips,
      tipContext: tipContext,
      style: widget.style,
      slotKeys: widget.slotKeys,
      centeredMiddle: widget.centeredMiddle,
    );
    if (!widget.divider) return content;
    final line = widget.style.color?.withValues(alpha: .22);
    return Container(
      padding: EdgeInsets.only(
        top: widget.dividerOnTop ? 3 : 0,
        bottom: widget.dividerOnTop ? 0 : 3,
      ),
      decoration: BoxDecoration(
        border: Border(
          top: widget.dividerOnTop
              ? BorderSide(color: line ?? const Color(0x22000000))
              : BorderSide.none,
          bottom: widget.dividerOnTop
              ? BorderSide.none
              : BorderSide(color: line ?? const Color(0x22000000)),
        ),
      ),
      child: content,
    );
  }
}
