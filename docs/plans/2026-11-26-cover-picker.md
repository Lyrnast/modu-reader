# 更换封面交互优化实施计划

**Goal:** 打开即可挑选封面，减少图集管理对常用操作的干扰，并允许修改搜索词和放宽作者匹配。

**Architecture:** 复用 `ChangeCoverSheet`、`showJellySheet`、玻璃菜单与现有书源候选搜索。候选缓存和联网搜索增加可选关键词参数；默认参数保留换源等现有调用行为。图片继续通过原书源读取，以保留请求头和解码规则。

**Tech Stack:** Flutter / Dart、现有书源桥接、SharedPreferences。

## 实施步骤

1. 扩展 `lib/book_sources/book_source_library.dart` 与 `book_source_repository.dart`：封面允许关键词包含匹配、可选作者校验；原换源保持严格书名匹配。补充缓存与联网搜索回归。
2. 调整 `lib/change_cover_sheet.dart`：固定标题、相册入口和更多菜单；推荐封面 / 我的图片分区；候选优先显示，默认同作者优先，支持关键词搜索；低频操作收进菜单；长按复用现有图片查看器。
3. 合并下载后内容相同的候选图，保留各书源独立读取；复用预览、选用和大图所需的图片缓存，避免滚动或进度刷新反复下载。
4. 更新 `test/book_source_metadata/test/cover_library_test.dart`：覆盖离线、无书源、菜单操作、关键词与作者筛选、去重、渐进结果和取消时迟到回调。

## 验收与验证

- 首屏展示可选图片，点击直接应用，长按查看大图；相册入口始终可用。
- 空搜索、离线、无书源、搜索失败和图片损坏有明确提示；保留恢复原封面、文字封面、地址导入和图集删除确认。
- 不修改已有换源默认行为；不覆盖已有未提交改动，不提交或发布。
- 在 `test/book_source_metadata` 运行 `flutter test --no-pub test/cover_library_test.dart test/text_source_checks_test.dart test/source_workflow_test.dart`。
- 对相关 Dart 文件执行 `dart format`、`flutter analyze --no-pub`，按实际结果补充验证记录。
