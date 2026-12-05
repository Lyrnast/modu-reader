import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../app_ui.dart';
import 'controller.dart';
import 'models.dart';

/// 阅读页上的迷你听书控制条。
///
/// 只在听书会话活跃且阅读页控件收起时出现：显示当前章节、正在朗读的段落与
/// 播放 / 暂停、关闭。它浮在正文上方，不改变阅读布局，也不占用控件栏。
class ListeningMiniBar extends StatelessWidget {
  const ListeningMiniBar({
    super.key,
    required this.controller,
    this.reduceMotion = false,
    this.onOpenPanel,
  });

  final ListeningController controller;
  final bool reduceMotion;

  /// 点整条时打开完整听书面板；为空时只保留播放控制。
  final VoidCallback? onOpenPanel;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ListeningSnapshot>(
    valueListenable: controller.snapshot,
    builder: (context, state, _) {
      if (!state.active) return const SizedBox.shrink();
      final theme = Theme.of(context);
      final muted = theme.colorScheme.onSurfaceVariant;
      final segment = state.current;
      final playing = state.requestingPlayback;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: ContentPanel(
          onTap: onOpenPanel,
          child: Row(
            children: [
              ArchiveIcon(
                playing ? CupertinoIcons.waveform : CupertinoIcons.headphones,
                size: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppText(
                      state.chapterTitle.isEmpty ? '正在听书' : state.chapterTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 3),
                    AppText(
                      _statusText(state, segment),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              GlassIconButton(
                key: const ValueKey('listening-mini-toggle'),
                icon: playing
                    ? CupertinoIcons.pause_fill
                    : CupertinoIcons.play_fill,
                label: playing ? '暂停听书' : '继续听书',
                onPressed: () {
                  AppHaptics.play(context, HapticCue.action);
                  if (playing) {
                    controller.pause();
                  } else {
                    controller.resume();
                  }
                },
              ),
              GlassIconButton(
                key: const ValueKey('listening-mini-stop'),
                icon: CupertinoIcons.xmark,
                label: '停止听书',
                onPressed: () {
                  AppHaptics.play(context, HapticCue.action);
                  controller.stop();
                },
              ),
            ],
          ),
        ),
      );
    },
  );

  String _statusText(ListeningSnapshot state, SpeechSegment? segment) {
    if (state.error != null) return state.error!;
    if (state.phase == ListeningPhase.preparing) return '正在准备语音…';
    if (state.phase == ListeningPhase.failed) return '朗读失败';
    if (state.sleepUntil != null) {
      final left = state.sleepUntil!.difference(DateTime.now());
      if (left.inSeconds > 0) {
        return '${left.inMinutes + 1} 分钟后停止';
      }
    }
    final text = segment?.text.trim();
    if (text == null || text.isEmpty) {
      return state.playing ? '正在朗读' : '已暂停';
    }
    return text;
  }
}
