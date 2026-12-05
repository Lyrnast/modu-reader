import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'app_ui.dart';
import 'glass_choices.dart';
import 'reader_header_footer.dart';
import 'reader_preferences.dart';
import 'reader_tip.dart';

/// 预览用的固定样本：与阅读页同一套 [formatReaderTip] 逻辑，内容只是示意。
const _sampleTipContext = ReaderTipContext(
  bookName: '夜色温柔',
  chapterTitle: '第 92 章 风起',
  chapterIndex: 91,
  chapterCount: 320,
  pageIndex: 6,
  pageCount: 18,
  readProgress: '32%',
  wholeBookPage: 812,
  wholeBookPageCount: 2418,
  time: '09:41',
  batteryPercent: 86,
  hasBattery: true,
);

/// 页眉 / 页脚的信息位与边距配置。
///
/// 上方一张纸面预览同时显示页眉、页脚的三槽结果，点按任一槽即可编辑该槽；
/// 下方每次只展示当前「区 + 槽」的可选项，避免六个槽各铺一遍选项。
class ReaderHeaderFooterConfig extends StatefulWidget {
  const ReaderHeaderFooterConfig({
    super.key,
    required this.preferences,
    required this.onChanged,
  });

  final ReaderPreferences preferences;

  /// 每次修改后回调最新偏好，由调用方持久化并刷新阅读页。
  final ValueChanged<ReaderPreferences> onChanged;

  @override
  State<ReaderHeaderFooterConfig> createState() =>
      _ReaderHeaderFooterConfigState();
}

class _ReaderHeaderFooterConfigState extends State<ReaderHeaderFooterConfig> {
  static const _zoneLabels = ['页眉', '页脚'];
  static const _slotLabels = ['左', '中', '右'];

  late ReaderPreferences _prefs = widget.preferences;

  /// 0 = 页眉，1 = 页脚；与 [_slot] 一起决定下方选项作用于哪个槽。
  int _zone = 0;
  int _slot = 0;

  /// 选项面板锚点：从预览点选槽位后把它滚进可视区。
  final _editorKey = GlobalKey();

  void _apply(ReaderPreferences next) {
    setState(() => _prefs = next);
    widget.onChanged(next);
  }

  /// 三槽固定长度：偏好从 JSON 读回时已补齐，这里再兜一层，避免手工构造的
  /// 偏好少给几项时面板越界。
  List<ReaderTip> _tips(int zone) {
    final tips = zone == 0 ? _prefs.headerTips : _prefs.footerTips;
    if (tips.length == 3) return tips;
    return [
      for (var index = 0; index < 3; index++)
        index < tips.length ? tips[index] : ReaderTip.none,
    ];
  }

  /// 滚动阅读没有分页，预览按阅读页的兜底显示进度文案。
  ReaderTipContext get _previewContext => _prefs.mode == ReaderMode.scroll
      ? _sampleTipContext.copyWith(pageCount: 0)
      : _sampleTipContext;

  bool _zoneCustom(int zone) =>
      _tips(zone).any((tip) => tip.value != ReaderTipValue.none);

  void _setTip(int zone, int index, ReaderTip tip) {
    final tips = [..._tips(zone)]..[index] = tip;
    _apply(
      zone == 0
          ? _prefs.copyWith(headerTips: tips)
          : _prefs.copyWith(footerTips: tips),
    );
  }

  void _select(int zone, int slot, {bool reveal = false}) {
    setState(() {
      _zone = zone;
      _slot = slot;
    });
    if (!reveal) return;
    final anchor = _editorKey.currentContext;
    if (anchor == null) return;
    Scrollable.ensureVisible(
      anchor,
      alignment: .06,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  void _resetZone(int zone) {
    const empty = [ReaderTip.none, ReaderTip.none, ReaderTip.none];
    _apply(
      zone == 0
          ? _prefs.copyWith(headerTips: empty)
          : _prefs.copyWith(footerTips: empty),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = _tips(_zone)[_slot];
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      children: [
        const ArchiveSection(
          title: '纸面预览',
          code: 'READER / TIP PREVIEW',
          subtitle: '点按任一信息位即可编辑该槽；示例书名与页码只用于预览。',
        ),
        const SizedBox(height: 10),
        _preview(),
        const SizedBox(height: 16),
        const ArchiveSection(title: '信息位', code: 'READER / TIP SLOTS'),
        const SizedBox(height: 8),
        const AppText(
          '每区三槽各选一种信息；本区三槽都选「不显示」时沿用阅读器原有布局。整书页码按已排版章节估算，滚动模式不显示。',
          style: TextStyle(fontSize: 12, height: 1.6),
        ),
        const SizedBox(height: 10),
        _targetPicker(),
        KeyedSubtree(
          key: _editorKey,
          child: GlassChoiceGroup<ReaderTipValue>(
            name: 'tip-value-${_zone == 0 ? 'header' : 'footer'}-$_slot',
            label: '${_zoneLabels[_zone]} · ${_slotLabels[_slot]}',
            value: current.value,
            options: {
              for (final value in ReaderTipValue.values) value: value.label,
            },
            optionName: (value) => value.name,
            labelSize: 13,
            optionSize: 12,
            columns: 2,
            onChanged: (value) => _setTip(
              _zone,
              _slot,
              ReaderTip(value: value, template: current.template),
            ),
          ),
        ),
        if (current.value == ReaderTipValue.custom)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: TextFormField(
              key: ValueKey('tip-template-$_zone-$_slot'),
              initialValue: current.template,
              style: const TextStyle(fontSize: 13),
              decoration: InputDecoration(
                isDense: true,
                labelText: '${_zoneLabels[_zone]} · ${_slotLabels[_slot]} 模板',
                hintText:
                    '{ChapterTitle} · {WholeBookPage}/{WholeBookPageSize}',
                border: const OutlineInputBorder(),
              ),
              onChanged: (text) => _setTip(
                _zone,
                _slot,
                ReaderTip(value: ReaderTipValue.custom, template: text),
              ),
            ),
          ),
        if (_zoneCustom(_zone))
          Align(
            alignment: Alignment.centerRight,
            child: GlassTextButton(
              key: ValueKey('tip-reset-${_zone == 0 ? 'header' : 'footer'}'),
              compact: true,
              onPressed: () => _resetZone(_zone),
              child: AppText('${_zoneLabels[_zone]}恢复默认'),
            ),
          ),
        const SizedBox(height: 12),
        const ArchiveSection(title: '信息位样式', code: 'READER / TIP STYLE'),
        const SizedBox(height: 4),
        GlassChoiceGroup<ReaderTextWeight>(
          name: 'tip-weight',
          label: '字重',
          value: _prefs.tipWeight,
          options: {
            for (final weight in ReaderTextWeight.values) weight: weight.label,
          },
          optionName: (weight) => weight.name,
          labelSize: 13,
          optionSize: 12,
          onChanged: (weight) => _apply(_prefs.copyWith(tipWeight: weight)),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const Expanded(child: AppText('斜体')),
            AppControls.toggle(
              context,
              value: _prefs.tipItalic,
              onChanged: (value) => _apply(_prefs.copyWith(tipItalic: value)),
            ),
          ],
        ),
        Row(
          children: [
            const Expanded(child: AppText('分隔线')),
            AppControls.toggle(
              context,
              value: _prefs.tipDivider,
              onChanged: (value) => _apply(_prefs.copyWith(tipDivider: value)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const ArchiveSection(title: '页边距', code: 'READER / PADDING'),
        const SizedBox(height: 8),
        const AppText(
          '下面调整页眉、页脚与正文四区的内边距，信息位由上面的设置决定。',
          style: TextStyle(fontSize: 12, height: 1.6),
        ),
        const SizedBox(height: 8),
        const ArchiveSection(title: '页眉内边距', code: 'READER / HEADER PADDING'),
        const SizedBox(height: 4),
        ..._headerPadFields(),
        const SizedBox(height: 8),
        const ArchiveSection(title: '页脚内边距', code: 'READER / FOOTER PADDING'),
        const SizedBox(height: 4),
        ..._footerPadFields(),
        const SizedBox(height: 8),
        const ArchiveSection(title: '正文边距', code: 'READER / BODY PADDING'),
        const SizedBox(height: 4),
        ..._bodyPadFields(),
      ],
    );
  }

  /// 区 / 槽选择：两行分段控件代替原先三遍重复的选项墙。
  Widget _targetPicker() {
    Widget segments<T extends Object>({
      required Key key,
      required T value,
      required Map<T, String> labels,
      required ValueChanged<T> onChanged,
    }) => AppControls.segments<T>(
      context,
      key: key,
      groupValue: value,
      haptics: false,
      children: {
        for (final entry in labels.entries)
          entry.key: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: AppText(entry.value),
          ),
      },
      onValueChanged: (next) {
        if (next != null && next != value) onChanged(next);
      },
    );

    return Row(
      children: [
        Expanded(
          child: segments<int>(
            key: const ValueKey('tip-zone-picker'),
            value: _zone,
            labels: {0: _zoneLabels[0], 1: _zoneLabels[1]},
            onChanged: (zone) => _select(zone, _slot),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: segments<int>(
            key: const ValueKey('tip-slot-picker'),
            value: _slot,
            labels: {
              for (var index = 0; index < _slotLabels.length; index++)
                index: _slotLabels[index],
            },
            onChanged: (slot) => _select(_zone, slot),
          ),
        ),
      ],
    );
  }

  /// 纸面预览：页眉 / 页脚三槽按真实排版渲染，正文用灰条示意。
  Widget _preview() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final paper = _prefs.background(dark);
    final ink = _prefs.chromeForeground(dark);
    final divider = _prefs.tipDivider
        ? Container(height: .8, color: ink.withValues(alpha: .22))
        : const SizedBox.shrink();
    return Container(
      decoration: BoxDecoration(
        color: paper,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ink.withValues(alpha: .10)),
      ),
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _previewRow(0, ink),
          if (_prefs.tipDivider) divider,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 14),
                _previewLine(ink, 1),
                const SizedBox(height: 8),
                _previewLine(ink, .94),
                const SizedBox(height: 8),
                _previewLine(ink, .58),
                const SizedBox(height: 14),
              ],
            ),
          ),
          if (_prefs.tipDivider) divider,
          _previewRow(1, ink),
        ],
      ),
    );
  }

  Widget _previewLine(Color ink, double widthFactor) => FractionallySizedBox(
    alignment: Alignment.centerLeft,
    widthFactor: widthFactor,
    child: Container(
      height: 7,
      decoration: BoxDecoration(
        color: ink.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(4),
      ),
    ),
  );

  /// 预览槽的左右留白：外边距 3 + 内边距 6，两侧各一份。
  static const _previewSlotChrome = 18.0;

  /// 空槽在预览里的固定宽度。
  ///
  /// 阅读页里空槽几乎不占地（页眉按比例、页脚被中间吃掉），照搬会让预览里
  /// 出现一个 1 px 的格子，加号互相叠在一起、点也点不到；预览是选槽的，所以
  /// 空槽一律给一个可点的窄格，非空槽再按阅读页的真实比例分剩下的宽度。
  static const _previewEmptyCell = 56.0;

  TextStyle _previewSlotStyle(Color ink) => _prefs.styleTip(
    TextStyle(fontSize: 11.5, height: 1.3, color: ink.withValues(alpha: .72)),
  );

  Widget _previewRow(int zone, Color ink) {
    final tips = _tips(zone);
    final style = _previewSlotStyle(ink);
    final scaler = MediaQuery.textScalerOf(context);
    // 与 ReaderInfoStrip 一样按「与 DefaultTextStyle 合并后的样式」量宽度。
    final effective = DefaultTextStyle.of(context).style.merge(style);
    return LayoutBuilder(
      builder: (context, constraints) {
        // 槽内的描边与留白会吃掉宽度：先按去掉三段留白的宽度算排版，再把留白加回
        // 固定宽，预览里的文字位置才与阅读页一致。
        final inner = constraints.maxWidth - _previewSlotChrome * 3;
        final empty = [
          for (final tip in tips) tip.value == ReaderTipValue.none,
        ];
        final emptyCount = empty.where((value) => value).length;
        final liveAvailable = inner - emptyCount * _previewEmptyCell;
        // 全空或窄到放不下窄格时退回三等分，保证每格都能点。
        final even = emptyCount == 3 || liveAvailable <= 0;
        final natural = [
          for (var index = 0; index < 3; index++)
            empty[index]
                ? 0.0
                : measureReaderTipWidth(
                    tips[index],
                    _previewContext,
                    effective,
                    scaler,
                  ),
        ];
        final layout = layoutReaderSlots(
          natural: natural,
          available: even ? inner : liveAvailable,
          centeredMiddle: zone == 1,
        );
        final flexTotal = [
          for (var index = 0; index < 3; index++)
            if (!empty[index]) layout.flex[index],
        ].fold(0, (sum, flex) => sum + flex);
        final widths = <double>[
          for (var index = 0; index < 3; index++)
            if (even)
              inner / 3
            else if (empty[index])
              _previewEmptyCell
            else
              layout.fixed[index] ??
                  liveAvailable * layout.flex[index] / flexTotal,
        ];
        // 浮点误差不该在 Row 里变成溢出条纹。
        final slack = inner - widths.fold(0.0, (sum, width) => sum + width);
        if (slack < -0.01) {
          final widest = widths.indexOf(widths.reduce(math.max));
          widths[widest] += slack;
        }
        return Row(
          children: [
            for (var index = 0; index < tips.length; index++)
              SizedBox(
                width: widths[index] + _previewSlotChrome,
                child: _previewCell(zone, index, tips[index], ink, style),
              ),
          ],
        );
      },
    );
  }

  Widget _previewCell(
    int zone,
    int index,
    ReaderTip tip,
    Color ink,
    TextStyle style,
  ) {
    return JellyTapSurface(
      tapKey: ValueKey('tip-preview-$zone-$index'),
      haptic: null,
      onTap: () => _select(zone, index, reveal: true),
      child: _previewSlot(zone, index, tip, ink, style),
    );
  }

  Widget _previewSlot(
    int zone,
    int index,
    ReaderTip tip,
    Color ink,
    TextStyle style,
  ) {
    final selected = zone == _zone && index == _slot;
    final accent = Theme.of(context).colorScheme.primary;
    final text = tip.format(_previewContext);
    final Widget value;
    if (tip.value == ReaderTipValue.none) {
      value = AppText(
        '＋',
        maxLines: 1,
        style: TextStyle(
          fontSize: 13,
          height: 1.2,
          color: ink.withValues(alpha: .32),
        ),
      );
    } else if (tip.value == ReaderTipValue.battery) {
      value = ReaderBatteryMeter(
        percent: _previewContext.batteryPercent,
        style: style,
      );
    } else if (text.isEmpty) {
      // 例如「整书页码」在样本里已估算不出、或滚动模式没有分页时的兜底。
      value = AppText(
        '—',
        maxLines: 1,
        style: TextStyle(
          fontSize: 11.5,
          height: 1.3,
          color: ink.withValues(alpha: .32),
        ),
      );
    } else {
      value = AppText(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: [TextAlign.start, TextAlign.center, TextAlign.end][index],
        style: style,
      );
    }
    return Semantics(
      button: true,
      selected: selected,
      label:
          '${_zoneLabels[zone]}${_slotLabels[index]}槽：'
          '${tip.value == ReaderTipValue.none ? '空' : tip.value.label}',
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 3),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        constraints: const BoxConstraints(minHeight: 28),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(9),
          color: selected ? accent.withValues(alpha: .07) : null,
          border: Border.all(
            color: selected
                ? accent.withValues(alpha: .75)
                : ink.withValues(alpha: .12),
            width: selected ? 1.2 : .8,
          ),
        ),
        child: Align(
          alignment: [
            Alignment.centerLeft,
            Alignment.center,
            Alignment.centerRight,
          ][index],
          child: value,
        ),
      ),
    );
  }

  List<Widget> _headerPadFields() {
    final p = _prefs.headerPadding;
    Widget f(String l, double v, EdgeInsets Function(double) m) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: _PadField(
        label: l,
        value: v,
        min: 0,
        max: 300,
        onChanged: (x) =>
            setState(() => _prefs = _prefs.copyWith(headerPadding: m(x))),
        onCommitted: (x) {
          final n = _prefs.copyWith(headerPadding: m(x));
          setState(() => _prefs = n);
          _apply(n);
        },
      ),
    );
    return [
      f('上', p.top, (x) => p.copyWith(top: x)),
      f('下', p.bottom, (x) => p.copyWith(bottom: x)),
      f('左', p.left, (x) => p.copyWith(left: x)),
      f('右', p.right, (x) => p.copyWith(right: x)),
    ];
  }

  List<Widget> _footerPadFields() {
    final p = _prefs.footerPadding;
    Widget f(String l, double v, EdgeInsets Function(double) m) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: _PadField(
        label: l,
        value: v,
        min: 0,
        max: 300,
        onChanged: (x) =>
            setState(() => _prefs = _prefs.copyWith(footerPadding: m(x))),
        onCommitted: (x) {
          final n = _prefs.copyWith(footerPadding: m(x));
          setState(() => _prefs = n);
          _apply(n);
        },
      ),
    );
    return [
      f('上', p.top, (x) => p.copyWith(top: x)),
      f('下', p.bottom, (x) => p.copyWith(bottom: x)),
      f('左', p.left, (x) => p.copyWith(left: x)),
      f('右', p.right, (x) => p.copyWith(right: x)),
    ];
  }

  List<Widget> _bodyPadFields() {
    Widget f(String l, double v, ReaderPreferences Function(double) m) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: _PadField(
            label: l,
            value: v,
            min: 0,
            max: 200,
            onChanged: (x) => setState(() => _prefs = m(x)),
            onCommitted: (x) {
              final n = m(x);
              setState(() => _prefs = n);
              _apply(n);
            },
          ),
        );
    return [
      f('上', _prefs.marginTop, (x) => _prefs.copyWith(marginTop: x)),
      f('下', _prefs.marginBottom, (x) => _prefs.copyWith(marginBottom: x)),
      f('左', _prefs.leftMargin, (x) => _prefs.copyWith(marginLeft: x)),
      f('右', _prefs.rightMargin, (x) => _prefs.copyWith(marginRight: x)),
    ];
  }
}

/// 带滑杆 + 手动输入（限制范围）的边距/内边距编辑行。
class _PadField extends StatelessWidget {
  const _PadField({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    required this.onCommitted,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onCommitted;

  double get _clamped => value.clamp(min, max).toDouble();

  void _step(double delta) {
    final next = (value + delta).clamp(min, max).toDouble();
    onChanged(next);
    onCommitted(next);
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 24,
          child: AppText(label, style: const TextStyle(fontSize: 13)),
        ),
        SizedBox(
          width: 30,
          height: 30,
          child: IconButton(
            padding: EdgeInsets.zero,
            visualDensity: VisualDensity.compact,
            iconSize: 18,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            onPressed: () => _step(-1),
            icon: const Icon(CupertinoIcons.minus),
          ),
        ),
        Expanded(
          child: AppControls.slider(
            context,
            value: _clamped,
            min: min,
            max: max,
            divisions: (max - min).round().clamp(1, 400),
            onChanged: (x) => onChanged(x.clamp(min, max).toDouble()),
            onChangeEnd: (x) => onCommitted(x.clamp(min, max).toDouble()),
          ),
        ),
        SizedBox(
          width: 30,
          height: 30,
          child: IconButton(
            padding: EdgeInsets.zero,
            visualDensity: VisualDensity.compact,
            iconSize: 18,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            onPressed: () => _step(1),
            icon: const Icon(CupertinoIcons.plus),
          ),
        ),
        SizedBox(
          width: 46,
          child: AppText(
            '${_clamped.round()} px',
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
