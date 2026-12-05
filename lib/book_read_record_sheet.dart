import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'app_ui.dart';
import 'library_state.dart';
import 'reading_activity.dart';

/// 本书阅读记录：累计前台时长、活跃天数与最近会话时间线。
///
/// 只统计 [LibraryState.readingActivity] 里真实测量的区间；旧版本的每日总量
/// 没有按书拆分，因此不会在这里被摊派成单书时长。
class BookReadRecordSheet extends StatelessWidget {
  const BookReadRecordSheet({
    super.key,
    required this.state,
    required this.bookId,
    required this.title,
  });

  final LibraryState state;
  final int bookId;
  final String title;

  static const _sessionLimit = 40;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: state.readingActivity,
    builder: (context, _) => _contents(context),
  );

  Widget _contents(BuildContext context) {
    final activity = state.readingActivity;
    final days = activity.daysForBook(bookId);
    final sessions =
        activity.sessions.where((session) => session.bookId == bookId).toList()
          ..sort(
            (left, right) => right.startedAt.epochMilliseconds.compareTo(
              left.startedAt.epochMilliseconds,
            ),
          );
    final total = days.fold<int>(0, (sum, day) => sum + day.seconds);
    final shown = sessions.take(_sessionLimit).toList();
    return SizedBox(
      height: math.min(640, MediaQuery.sizeOf(context).height * .78),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        children: [
          ArchiveSection(
            title: '阅读记录',
            code: 'LIBRARY / READING LOG',
            subtitle: title,
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _metric(context, '累计时长', _durationText(total)),
              const SizedBox(width: 14),
              _metric(context, '活跃天数', '${days.length} 天'),
              const SizedBox(width: 14),
              _metric(
                context,
                '最近阅读',
                days.isEmpty ? '—' : _dayText(days.last.date),
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (shown.isEmpty)
            const ContentNotice(
              icon: CupertinoIcons.time,
              title: '还没有本书的阅读时长',
              message: '开始阅读后会自动记录前台阅读时间，按天累计。',
            )
          else ...[
            const ArchiveSection(
              title: '最近会话',
              code: 'LIBRARY / SESSIONS',
            ),
            const SizedBox(height: 12),
            for (final session in shown) ...[
              _sessionRow(context, session),
              const SizedBox(height: 10),
            ],
            if (sessions.length > shown.length)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: AppText(
                  '仅显示最近 ${shown.length} 次会话，共 ${sessions.length} 次。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _metric(BuildContext context, String label, String value) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppText(
          label,
          style: TextStyle(
            fontSize: 11,
            height: 1.3,
            letterSpacing: .3,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        AppText(
          value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 16,
            height: 1.3,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );

  Widget _sessionRow(
    BuildContext context,
    ReadingActivitySessionRecord session,
  ) {
    final colors = Theme.of(context).colorScheme;
    final started = session.startedAt;
    final ended = session.endedAt;
    final seconds = session.seconds;
    final crossDay = _dateKey(started.date) != _dateKey(ended.date);
    return ContentPanel(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppText(
                  '${_dayText(started.date)} ${_clockText(started)}'
                  '${crossDay ? ' → 次日 ${_clockText(ended)}' : '–${_clockText(ended)}'}',
                  style: const TextStyle(
                    fontSize: 14,
                    height: 1.45,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                AppText(
                  crossDay ? '跨天会话，时长按实际测量计' : '同一天内的一次连续阅读',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          AppText(
            _durationText(seconds),
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              fontWeight: FontWeight.w600,
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

String _durationText(int seconds) {
  if (seconds <= 0) return '0 分';
  if (seconds < 60) return '$seconds 秒';
  final minutes = seconds ~/ 60;
  if (minutes < 60) return '$minutes 分';
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return rest == 0 ? '$hours 小时' : '$hours 小时 $rest 分';
}

String _dayText(DateTime date) => '${date.month} 月 ${date.day} 日';

String _clockText(ReadingActivityInstant instant) {
  final local = instant.localDateTime;
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

String _dateKey(DateTime date) => '${date.year}-${date.month}-${date.day}';
