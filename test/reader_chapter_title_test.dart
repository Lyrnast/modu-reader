import 'package:flutter_test/flutter_test.dart';
import 'package:wenku8_flutter/reader_chapter_title.dart';

/// 用例依据：`lib/reader_chapter_title.dart` 的实现与文件头注释
/// 「把各种来源的章节标题拆成 label 与 name，并剥掉盗版站常见的
/// 前缀/书名/作者/校对版等元信息」。
void main() {
  group('splitReaderChapterTitle：章号与章名拆分', () {
    test('标准「第N章 章名」拆成章号与章名', () {
      final parts = splitReaderChapterTitle('第1章 穿越者');
      expect(parts.label, '第1章');
      expect(parts.name, '穿越者');
      expect(parts.hasLabel, isTrue);
      expect(parts.hasName, isTrue);
    });

    test('没有章号的标题：label 为空，整句即章名', () {
      final parts = splitReaderChapterTitle('穿越者');
      expect(parts.label, '');
      expect(parts.name, '穿越者');
      expect(parts.hasLabel, isFalse);
    });

    test('空输入与纯空白：两项都为空，且不抛异常', () {
      for (final raw in <String>['', '   ', '\u3000\u3000', '\ufeff']) {
        final parts = splitReaderChapterTitle(raw);
        expect(parts.label, '', reason: '输入 "$raw" 的 label 应为空');
        expect(parts.name, '', reason: '输入 "$raw" 的 name 应为空');
      }
    });

    test('中文数字与「回」这类单位也能识别', () {
      final parts = splitReaderChapterTitle('第十二回 夜袭');
      expect(parts.label, '第十二回');
      expect(parts.name, '夜袭');
    });

    test('全角数字与全角空格：归一化后仍能拆分', () {
      final parts = splitReaderChapterTitle('第２０话\u3000再会');
      expect(parts.label, '第２０话');
      expect(parts.name, '再会');
    });

    test('英文 Chapter 前缀识别为章号（大小写不敏感）', () {
      final upper = splitReaderChapterTitle('Chapter 3 The Road');
      expect(upper.label, 'Chapter 3');
      expect(upper.name, 'The Road');

      final lower = splitReaderChapterTitle('chapter 12 back home');
      expect(lower.label, 'chapter 12');
      expect(lower.name, 'back home');
    });

    test('剥掉括号内的校对版备注', () {
      final parts = splitReaderChapterTitle('第3章 雪夜（校对版全本）');
      expect(parts.label, '第3章');
      expect(parts.name, '雪夜');
    });

    test('剥掉「作者：xxx」尾巴', () {
      final parts = splitReaderChapterTitle('第2章 对决 作者：某某');
      expect(parts.label, '第2章');
      expect(parts.name, '对决');
    });

    test('剥掉书名号，保留后面的章节名', () {
      final parts = splitReaderChapterTitle('《雪中悍刀行》番外 归途');
      expect(parts.label, '');
      expect(parts.name, '番外 归途');
    });

    test('超长标题不会崩，且不去掉正文首字', () {
      final long = '第999章 ${'很长的章名' * 200}';
      final parts = splitReaderChapterTitle(long);
      expect(parts.label, '第999章');
      expect(parts.name.startsWith('很长的章名'), isTrue);
    });

    test('重复标题：解析是纯函数，同一标题多次解析结果一致', () {
      // 盗版站常见「第5章 重逢」这种同名章节，模块不做去重也不缓存状态，
      // 所以同一个标题解析多次必须给出完全相同的结果。
      const title = '第5章 重逢';
      final first = splitReaderChapterTitle(title);
      final second = splitReaderChapterTitle(title);
      expect(second.label, first.label);
      expect(second.name, first.name);
      expect(first.label, '第5章');
      expect(first.name, '重逢');
    });

    test('章名相同、章号不同的两个标题不会被互相影响', () {
      final a = splitReaderChapterTitle('第5章 重逢');
      final b = splitReaderChapterTitle('第6章 重逢');
      expect(a.label, '第5章');
      expect(b.label, '第6章');
      expect(a.name, b.name, reason: '章名相同属正常现象，不应被改写');
    });
  });

  group('回退函数', () {
    test('有章名时用章名，没有章名时回退', () {
      expect(readerChapterDisplayName('第1章 穿越者', '未命名'), '穿越者');
      expect(readerChapterDisplayName('第1章', '未命名'), '未命名');
    });

    test('有章号时用章号，没有章号时回退', () {
      expect(readerChapterLabel('第1章 穿越者', '正文'), '第1章');
      expect(readerChapterLabel('穿越者', '正文'), '正文');
    });

    test('页眉文本：章号+章名 / 只有章名 / 只有章号', () {
      expect(readerChapterHeadingText('第1章 穿越者'), '第1章 穿越者');
      expect(readerChapterHeadingText('穿越者'), '穿越者');
      expect(readerChapterHeadingText('第1章'), '第1章');
      expect(readerChapterHeadingText('   '), '');
    });
  });

  group('readerIsSectionTitle：无编号章节判定', () {
    test('前言/序章/番外等判为无编号章节', () {
      for (final raw in <String>['前言', '序章 起风了', '楔子', '番外 归途', '后记']) {
        expect(readerIsSectionTitle(raw), isTrue, reason: '「$raw」应判为无编号章节');
      }
    });

    test('正常章节不判为无编号章节', () {
      for (final raw in <String>['第1章 穿越者', '第十二回 夜袭', 'Chapter 3']) {
        expect(readerIsSectionTitle(raw), isFalse, reason: '「$raw」不应判为无编号章节');
      }
    });
  });

  group('readerBookDisplayName：页脚书名纯化', () {
    test('书名号优先取其中内容', () {
      expect(readerBookDisplayName('《雪中悍刀行》'), '雪中悍刀行');
    });

    test('没有书名号时剥掉括号备注与「校对版全本」', () {
      expect(readerBookDisplayName('雪中悍刀行（校对版全本）'), '雪中悍刀行');
      expect(readerBookDisplayName('凡人修仙传 作者：忘语'), '凡人修仙传');
    });

    test('空输入原样返回', () {
      expect(readerBookDisplayName('   '), '');
    });
  });
}
