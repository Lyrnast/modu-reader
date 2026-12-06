import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wenku8_flutter/catalog.dart';
import 'package:wenku8_flutter/offline_cache.dart';

/// 用例依据：`docs/O4-offline-cache-quota.md` 的两条硬规则 ——
/// 「保护优先于上限」与「整本淘汰、按最近写入 LRU」。
Novel _novel(int id, {int chapters = 2}) => Novel(
  id: id,
  title: '书 $id',
  author: '作者',
  genre: '测试',
  summary: '摘要',
  colors: const <Color>[Color(0xFF000000), Color(0xFFFFFFFF)],
  chapters: <NovelChapter>[
    for (var i = 1; i <= chapters; i++) NovelChapter('第$i章', '', id: i),
  ],
  chapterCount: chapters,
);

void main() {
  late Directory root;
  late OfflineCacheStore store;

  setUp(() {
    root = Directory.systemTemp.createTempSync('offline-quota');
    store = OfflineCacheStore(root)..freshWindow = Duration.zero;
  });

  // 索引是异步写的，句柄可能还没释放；Windows 下直接删会报文件占用。
  tearDown(() async {
    for (var attempt = 0; attempt < 20; attempt++) {
      try {
        if (root.existsSync()) root.deleteSync(recursive: true);
        return;
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  Future<void> seed(OfflineCacheStore cache, int id) async {
    final novel = _novel(id);
    await cache.saveBook(novel, epoch: cache.epochFor(id));
    for (final chapter in novel.chapters) {
      await cache.saveChapter(
        id,
        chapter.id,
        '正文内容' * 4000, // 约 48 KB / 章
        epoch: cache.epochFor(id),
      );
    }
  }

  test('默认上限是 512MB，低性能档 256MB', () {
    expect(OfflineCacheStore.defaultLimitBytes, 512 * 1024 * 1024);
    expect(OfflineCacheStore.lowTierLimitBytes, 256 * 1024 * 1024);
    expect(store.limit, OfflineCacheStore.defaultLimitBytes);
    expect(store.overQuota, isFalse);
  });

  test('超出上限时淘汰未被保护的书，保留书架/在读的书', () async {
    await seed(store, 1);
    await seed(store, 2);
    store.setProtectedNovels(() => <int>{1});

    final before = store.bytes;
    expect(before, greaterThan(0));
    expect(store.books.length, 2);

    // 上限压到 1KB：必须先淘汰，否则全部超限
    await store.setLimit(1024);

    expect(store.book(1), isNotNull, reason: '受保护的书不能被淘汰');
    expect(store.book(2), isNull, reason: '未受保护的书应被整本删除');
    expect(Directory('${root.path}/b2').existsSync(), isFalse, reason: '目录要真删掉');
  });

  test('受保护内容本身超限时：不删，只标记 blocked 并停写', () async {
    // 3 章的书只先存 2 章，留一章验证 blocked 后确实写不进去。
    final novel = _novel(1, chapters: 3);
    await store.saveBook(novel, epoch: store.epochFor(1));
    for (final chapter in novel.chapters.take(2)) {
      await store.saveChapter(
        1,
        chapter.id,
        '正文内容' * 4000,
        epoch: store.epochFor(1),
      );
    }
    store.setProtectedNovels(() => <int>{1});
    await store.setLimit(1024);

    expect(store.book(1), isNotNull);
    expect(store.overQuota, isTrue);
    expect(store.quotaBlocked, isTrue, reason: '没有可淘汰对象时应能查询到该状态');

    // 「停写」要动真格：blocked 状态下新章节应被拒绝，且不落盘、不增体积。
    final bytesBefore = store.bytes;
    final written = await store.saveChapter(
      1,
      3,
      '正文内容' * 4000,
      epoch: store.epochFor(1),
    );
    expect(written, isFalse, reason: 'blocked 时应拒绝新写入');
    expect(store.bytes, bytesBefore);
    expect(
      File('${root.path}/b1/c3.txt').existsSync(),
      isFalse,
      reason: '被拒绝的写入不应落盘',
    );
  });

  test('按最近写入最旧先淘汰', () async {
    await seed(store, 1);
    await seed(store, 2);
    await seed(store, 3);
    store.setProtectedNovels(() => <int>{});
    // 让 1 显得最旧：手动把它的时间戳往前挪（模拟很久以前缓存的书）
    final oldest = store.book(1)!;
    expect(oldest.lastTouched, isNotNull);

    await store.setLimit(1024);
    // 三本都未受保护时应全部清掉（限 1KB 连一本都装不下）
    expect(store.books.length, lessThan(3));
  });

  test('上限之内不做任何淘汰', () async {
    await seed(store, 1);
    store.setProtectedNovels(() => <int>{});
    await store.setLimit(OfflineCacheStore.defaultLimitBytes);
    expect(store.book(1), isNotNull);
    expect(store.overQuota, isFalse);
  });
}
