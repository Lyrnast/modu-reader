# 阅读器出厂排版实施计划

**目标：** 以手机在 2026-11-26 的实际阅读设置为出厂排版，新装与恢复排版采用同一组数值，已有偏好继续优先。

**设计：** 复用 `ReaderPreferences`，集中管理字号和行距常量，正文与标题的默认值直接定义在构造器。首次初始化使用现有「米纸」主题；恢复排版复用模型方法，保留用户选定的主题、阅读方式、字体和共享操作设置。

**技术栈：** Flutter、Dart、SharedPreferences、flutter_test。

## 实测参数

- 字号 17 pt，行距 1.72，字间距 0.1 px，常规字重，正文斜体关闭。
- 首行缩进 2 字，两端对齐开启，跨页孤行控制关闭，段距沿用原书。
- 正文左右 16 px、上下 0 px；页眉和页脚均为左右 24 px、上下 8 px。
- 标题居中，加粗、1.2 倍字号，上方留白 95 px、下方 28 px，翻页正文标题开启。
- 阅读方式为横排翻页，主题为内置「米纸」，阅读字体跟随 App，系统自动补字。

## 实施与验收

1. 修改 `lib/reader_preferences.dart`：统一默认数值、缺省字段解析和恢复排版方法。旧记录中的显式值优先，兼容旧 `indent` 键。
2. 修改 `lib/library_state.dart`：字号和行距初始化使用统一常量，缺失记录时使用米纸主题。
3. 修改 `lib/pages.dart`：恢复按钮复用默认数值和恢复方法，保留既有阅读位置恢复流程。
4. 新增 `test/book_source_metadata/test/reader_defaults_test.dart`：覆盖首次初始化、序列化、旧设置、重启、新书继承和恢复按钮。
5. 更新 `docs/READER.md` 的阅读排版说明。
6. 在回归测试子包运行 `flutter test test/reader_defaults_test.dart test/reader_typography_test.dart test/reader_themes_test.dart test/reader_chapter_title_test.dart test/reader_opening_test.dart`，并检查相关 Dart 文件的静态分析和 Git 差异。

## 验证结果

- 在回归子包运行 `flutter test test/reader_defaults_test.dart test/reader_typography_test.dart test/reader_themes_test.dart test/reader_chapter_title_test.dart test/reader_opening_test.dart test/reader_input_test.dart test/reader_menu_layout_test.dart --concurrency=1 --reporter expanded`，54 项全部通过。
- `dart analyze lib/reader_preferences.dart lib/library_state.dart lib/pages.dart test/book_source_metadata/test/reader_defaults_test.dart test/book_source_metadata/test/reader_typography_test.dart test/book_source_metadata/test/reader_opening_test.dart` 通过。
- 相关文件 `git diff --check` 通过。
- 单书恢复按钮测试复现字号与边距的并发写入冲突，恢复入口改为依次保存；通用和单书恢复均通过重启验证。
- 测试位于仓库既有忽略的本地回归目录，继续遵循私有开发树约定。
