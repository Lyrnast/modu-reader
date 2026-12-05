import 'package:flutter/material.dart';

import 'app_interactions.dart';
import 'app_ui.dart';
import 'feature_pages.dart';
import 'library_state.dart';
import 'performance_preferences.dart';
import 'eink_preferences.dart';

class LowPerformancePage extends StatefulWidget {
  const LowPerformancePage({super.key, required this.state});
  final LibraryState state;
  @override
  State<LowPerformancePage> createState() => _LowPerformancePageState();
}

class _LowPerformancePageState extends State<LowPerformancePage> {
  bool _saving = false;

  Future<void> _save(PerformancePreferences preferences) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.state.setPerformance(preferences);
    } catch (_) {
      if (mounted) showNovelFeedback(context, '性能设置保存失败，请重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.state.settingsChanges,
    builder: (context, _) {
      final preferences = widget.state.performance;
      return ArchiveFeaturePage(
        title: '低性能设备模式',
        code: 'SYSTEM / PERFORMANCE',
        child: ListView(
          key: const ValueKey('performance-options-scroll'),
          padding: featurePadding(context),
          children: [
            ContentPanel(
              child: _option(
                title: '低性能设备模式',
                description: preferences.enabled
                    ? '轻量预设已启用，可按需要保留下面的效果。'
                    : '一键减少图形开销；关闭后恢复原来的外观。',
                value: preferences.enabled,
                switchKey: 'low-performance-mode',
                onChanged: _saving
                    ? null
                    : (value) => _save(preferences.withEnabled(value)),
              ),
            ),
            const SizedBox(height: 24),
            const ArchiveSection(title: '显示与刷新', code: 'SYSTEM / DISPLAY'),
            const SizedBox(height: 8),
            AppText(
              '电子墨水屏只有灰阶、刷新较慢；开启后界面按灰度并提高对比度，动画统一关闭。阅读正文、书签与缓存数据不受影响。',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 12),
            ContentPanel(
              child: _option(
                title: '电子墨水模式',
                description: widget.state.eink.enabled
                    ? '界面按灰度渲染、动画已关闭。'
                    : '适合电子墨水屏或需要高对比显示的场景。',
                value: widget.state.eink.enabled,
                switchKey: EinkPreferences.preferenceKey,
                onChanged: _saving
                    ? null
                    : (value) async {
                        setState(() => _saving = true);
                        try {
                          await widget.state.setEink(value);
                        } catch (_) {
                          if (context.mounted) {
                            showNovelFeedback(context, '显示设置保存失败，请重试');
                          }
                        } finally {
                          if (mounted) setState(() => _saving = false);
                        }
                      },
              ),
            ),
            const SizedBox(height: 24),
            const ArchiveSection(title: '保留的效果', code: 'SYSTEM / EFFECTS'),
            const SizedBox(height: 8),
            AppText(
              '开启的效果越少，图形开销越低。正文、书签、缓存和听书功能保持不变。',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            for (final group in const [
              (
                '玻璃与模糊',
                [
                  PerformanceEffect.glass,
                  PerformanceEffect.blur,
                  PerformanceEffect.edgeBlur,
                ],
              ),
              (
                '交互动效',
                [PerformanceEffect.motion, PerformanceEffect.animatedIcons],
              ),
              ('书架呈现', [PerformanceEffect.shelf3d]),
            ]) ...[
              AppText(
                group.$1,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              ContentPanel(
                child: Column(
                  children: [
                    for (final effect in group.$2) ...[
                      if (effect != group.$2.first) const Divider(height: 28),
                      _option(
                        title: effect.label,
                        description: effect.description,
                        value: preferences.allows(effect),
                        switchKey: effect.preferenceKey,
                        onChanged: !preferences.enabled || _saving
                            ? null
                            : (value) =>
                                  _save(preferences.withEffect(effect, value)),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ],
            const SizedBox(height: 16),
            GlassTextButton(
              key: const ValueKey('performance-light-preset'),
              onPressed: _saving || !preferences.enabled
                  ? null
                  : () => _save(const PerformancePreferences(enabled: true)),
              child: const AppText('恢复轻量预设'),
            ),
          ],
        ),
      );
    },
  );

  Widget _option({
    required String title,
    required String description,
    required bool value,
    required String switchKey,
    required ValueChanged<bool>? onChanged,
  }) => ArchivePart(
    start: .18,
    end: .84,
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppText(
                title,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              AppText(
                description,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Semantics(
          label: title,
          child: AppControls.toggle(
            context,
            key: ValueKey(switchKey),
            value: value,
            onChanged: onChanged,
          ),
        ),
      ],
    ),
  );
}
