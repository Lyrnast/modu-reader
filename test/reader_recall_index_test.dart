import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wenku8_flutter/reader_recall_index.dart';

/// 用例依据：`lib/reader_recall_index.dart` 的设计约束 ——
/// 「只跳过确定不可能命中的章节，不能有假阴性」。
void main() {
  group('recallTokens：词元抽取', () {
    test('CJK 只收二元组，单字查询得到空集（回退全扫）', () {
      expect(recallTokens('穿越者').isNotEmpty, isTrue);
      // 文档侧不存单字，单字查询必须为空，否则会与文档口径不一致导致漏结果
      expect(recallTokens('穿').isEmpty, isTrue);
    });

    test('空串与纯标点没有词元', () {
      expect(recallTokens('').isEmpty, isTrue);
      expect(recallTokens('，，。！？').isEmpty, isTrue);
    });

    test('拉丁词小写归一，单字母不成词', () {
      expect(recallTokens('Chapter').isNotEmpty, isTrue);
      expect(recallTokens('a').isEmpty, isTrue);
    });
  });

  group('Bloom 过滤器：不漏、只可能多', () {
    late Directory root;
    setUp(() => root = Directory.systemTemp.createTempSync('recall-index'));
    tearDown(() => root.deleteSync(recursive: true));

    test('包含查询词句的章节一定进候选（无假阴性）', () async {
      final index = RecallIndex(root);
      Directory('${root.path}/b1').createSync(recursive: true);
      const chapters = <String>[
        '他推开门，风雪扑面而来。',
        '穿越者站在城墙上，看着远山。',
        '没有人知道他来自哪里。',
      ];
      for (var i = 1; i <= chapters.length; i++) {
        await index.updateChapter(1, i, chapters[i - 1]);
      }

      // 逐个用章节里的真实片段查询：命中章必须在候选里。
      for (var i = 1; i <= chapters.length; i++) {
        final text = chapters[i - 1];
        final fragment = text.substring(2, 6);
        final candidates = await index.candidates(1, fragment);
        expect(candidates, isNotNull);
        expect(
          candidates!.matching.contains(i),
          isTrue,
          reason: '第 $i 章含「$fragment」，必须进候选',
        );
      }
    });

    test('不存在的词句不该命中任何已索引章节', () async {
      final index = RecallIndex(root);
      Directory('${root.path}/b1').createSync(recursive: true);
      await index.updateChapter(1, 1, '风雪扑面而来。');
      final candidates = await index.candidates(1, '量子纠缠');
      expect(candidates!.matching.isEmpty, isTrue);
    });

    test('没建过索引的章节不可跳过（存量缓存不能被误判）', () async {
      final index = RecallIndex(root);
      Directory('${root.path}/b1').createSync(recursive: true);
      await index.updateChapter(1, 2, '只有第二章建了索引。');
      final candidates = await index.candidates(1, '量子纠缠');
      expect(candidates!.indexed.contains(2), isTrue);
      expect(candidates.indexed.contains(5), isFalse);
      expect(candidates.skippable(5), isFalse, reason: '未索引的章节必须回退到扫描');
      expect(candidates.skippable(2), isTrue);
    });

    test('索引落盘后重新打开仍然可用', () async {
      final index = RecallIndex(root);
      Directory('${root.path}/b1').createSync(recursive: true);
      await index.updateChapter(1, 3, '穿越者站在城墙上。');
      final file = File('${root.path}/b1/recall.idx');
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync() > 0, isTrue);

      final reopened = RecallIndex(root);
      final candidates = await reopened.candidates(1, '城墙');
      expect(candidates!.matching.contains(3), isTrue);
    });

    test('同章重抓覆盖写，不重复堆积记录', () async {
      final index = RecallIndex(root);
      Directory('${root.path}/b1').createSync(recursive: true);
      await index.updateChapter(1, 1, '第一版正文：风雪扑面。');
      final before = File('${root.path}/b1/recall.idx').lengthSync();
      await index.updateChapter(1, 1, '第二版正文：风雪扑面。');
      final after = File('${root.path}/b1/recall.idx').lengthSync();
      expect(after, before, reason: '同章覆盖写长度不应增长');
      final candidates = await index.candidates(1, '风雪');
      expect(candidates!.matching.contains(1), isTrue);
    });

    test('对拍：随机子串凡在正文中出现过，该章必进候选（无假阴性）', () async {
      final index = RecallIndex(root);
      Directory('${root.path}/b1').createSync(recursive: true);
      const vocabulary = '风雪夜归人穿越者城墙远山灯火旧信书店长街雨声';
      final random = List<int>.generate(64, (i) => (i * 37 + 11) % vocabulary.length);
      final chapters = <String>[];
      for (var i = 0; i < 12; i++) {
        final buffer = StringBuffer();
        for (var j = 0; j < 120; j++) {
          buffer.write(vocabulary[random[(i * 13 + j * 7) % random.length]]);
        }
        chapters.add(buffer.toString());
        await index.updateChapter(1, i + 1, chapters[i]);
      }

      var checked = 0;
      for (var i = 0; i < chapters.length; i++) {
        final text = chapters[i];
        for (var offset = 0; offset + 2 <= text.length; offset += 5) {
          final length = 2 + (offset % 4);
          final fragment = text.substring(
            offset,
            (offset + length).clamp(0, text.length),
          );
          if (fragment.length < 2) continue;
          final candidates = await index.candidates(1, fragment);
          expect(candidates, isNotNull);
          expect(
            candidates!.matching.contains(i + 1),
            isTrue,
            reason: '第 ${i + 1} 章含「$fragment」，不得被判为不可能命中',
          );
          checked++;
        }
      }
      expect(checked, greaterThan(100), reason: '抽样太少就没有说服力');
    });

    test('没有索引文件时返回 null（调用方回退全扫）', () async {
      final index = RecallIndex(root);
      Directory('${root.path}/b1').createSync(recursive: true);
      expect(await index.candidates(1, '任意'), isNull);
    });
  });
}
