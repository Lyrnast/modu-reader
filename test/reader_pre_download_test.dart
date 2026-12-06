import 'package:flutter_test/flutter_test.dart';
import 'package:wenku8_flutter/reader_pre_download.dart';

/// 用例依据：`lib/reader_pre_download.dart` 的实现与注释
/// 「先向后 ahead 章，再向前 behind 章；跳过当前章与越界章；
/// 结果按离当前章由近到远排列」。
void main() {
  group('preDownloadTargets：正常路径', () {
    test('中间章：先向后再向前，各自由近到远', () {
      expect(
        preDownloadTargets(chapter: 5, chapterCount: 10, ahead: 2, behind: 2),
        <int>[6, 7, 4, 3],
      );
    });

    test('开头章：只能向后，向前的越界项被跳过', () {
      expect(
        preDownloadTargets(chapter: 0, chapterCount: 10, ahead: 2, behind: 2),
        <int>[1, 2],
      );
    });

    test('末尾章：只能向前，向后的越界项被跳过', () {
      expect(
        preDownloadTargets(chapter: 9, chapterCount: 10, ahead: 3, behind: 1),
        <int>[8],
      );
    });

    test('ahead / behind 超出全书范围时按边界截断', () {
      expect(
        preDownloadTargets(chapter: 2, chapterCount: 5, ahead: 10, behind: 10),
        <int>[3, 4, 1, 0],
      );
    });
  });

  group('preDownloadTargets：边界与异常输入', () {
    test('单章书（只有当前章）没有任何可预下载目标', () {
      expect(
        preDownloadTargets(chapter: 0, chapterCount: 1, ahead: 3, behind: 3),
        isEmpty,
      );
    });

    test('chapterCount 为 0 或负数时返回空列表', () {
      expect(
        preDownloadTargets(chapter: 0, chapterCount: 0, ahead: 3, behind: 3),
        isEmpty,
      );
      expect(
        preDownloadTargets(chapter: 0, chapterCount: -5, ahead: 3, behind: 3),
        isEmpty,
      );
    });

    test('ahead / behind 为负数时按 0 处理，不报错', () {
      expect(
        preDownloadTargets(chapter: 5, chapterCount: 10, ahead: -1, behind: -1),
        isEmpty,
      );
    });

    test('只开启向前预下载时，结果为纯向前序列', () {
      expect(
        preDownloadTargets(chapter: 5, chapterCount: 10, ahead: 0, behind: 3),
        <int>[4, 3, 2],
      );
    });

    test('只开启向后预下载时，结果为纯向后序列', () {
      expect(
        preDownloadTargets(chapter: 5, chapterCount: 10, ahead: 3, behind: 0),
        <int>[6, 7, 8],
      );
    });

    test('结果不包含当前章，也不重复', () {
      final targets = preDownloadTargets(
        chapter: 4,
        chapterCount: 9,
        ahead: 3,
        behind: 3,
      );
      expect(targets.contains(4), isFalse, reason: '不应包含当前章');
      expect(targets.toSet().length, targets.length, reason: '不应出现重复章号');
      expect(targets, <int>[5, 6, 7, 3, 2, 1]);
    });
  });
}
